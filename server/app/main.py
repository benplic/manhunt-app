"""FastAPI entrypoint. Keep this module the composition root."""

from __future__ import annotations

import asyncio
import contextlib
import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from pathlib import Path

import httpx
from fastapi import Depends, FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from starlette.staticfiles import StaticFiles

from app.arenas.routes import bind_arena_routes
from app.auth.deps import bind_current_user
from app.auth.routes import bind_auth_routes, bind_me_routes
from app.config import Settings, get_settings
from app.db.models import GameRow
from app.db.session import create_schema, lifespan_resources
from app.demo.routes import bind_demo_routes
from app.engine.session import GameSession
from app.errors import ApiError, ErrorCode, GameRuleError
from app.games.join_code import is_reserved_sample
from app.games.routes import bind_game_routes
from app.games.service import GameService
from app.jobs.purge import purge_trails
from app.logging_setup import configure_logging
from app.playtest_log import configure_playtest_log, get_playtest_log
from app.presets.routes import router as presets_router
from app.realtime.manager import SessionManager
from app.realtime.ws import bind_ws
from app.schemas.routes import bind_preset_save
from app.schemas.routes import router as modules_router

log = logging.getLogger("manhunt.main")


def _error_json(
    status_code: int, *, code: str, message: str, details: dict
) -> JSONResponse:
    return JSONResponse(
        status_code=status_code,
        content={"error": {"code": code, "message": message, "details": details}},
    )


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or get_settings()
    settings.validate_startup()
    configure_logging(settings.manhunt_env)
    configure_playtest_log(settings.playtest_log_dir)

    engine, factory = lifespan_resources(settings)
    manager = SessionManager(
        qr_key=settings.manhunt_qr_signing_key,
        demo_controls_enabled=settings.demo_controls_enabled,
        idle_freeze_s=settings.manhunt_idle_freeze_s,
    )
    service = GameService(manager)

    async def get_session() -> AsyncIterator[AsyncSession]:
        async with factory() as session:
            yield session

    def settings_dep() -> Settings:
        return settings

    current_user = bind_current_user(get_session, settings_dep)

    async def persist_one(game: GameSession) -> None:
        # The tick loop runs this detached, one at a time per game, so a slow
        # database cannot stretch game time. One session/commit per game so a
        # single failure cannot dirty the rest. Errors propagate on purpose: the
        # session context rolls back, and the manager logs the failure and retries
        # (it only marks an ended game as saved after this returns cleanly).
        async with factory() as session:
            await service.persist_game(session, game, commit=True)

    async def keep_alive() -> None:
        # Loopback HTTP so ACA request concurrency stays above zero.
        # A down ping must not abort the tick loop during a live hunt.
        try:
            async with httpx.AsyncClient() as client:
                await client.get(settings.manhunt_self_ping_url, timeout=5.0)
        except httpx.HTTPError:
            log.warning("keep_alive_ping_failed url=%s", settings.manhunt_self_ping_url)

    @asynccontextmanager
    async def lifespan(_app: FastAPI):
        # Yield before Postgres recovery so /v1/healthz can answer while a cold
        # Azure replica is still replaying games. Other routes wait on startup_done.
        startup_done = asyncio.Event()
        _app.state.startup_done = startup_done
        tick_task: asyncio.Task[None] | None = None
        purge_task: asyncio.Task[None] | None = None

        async def startup() -> None:
            nonlocal tick_task, purge_task
            try:
                await create_schema(engine)
                async with factory() as session:
                    from app.crypto import TrailKeyError, load_trail_key, open_inputs
                    from app.engine.arena import arena_from_dict
                    from app.engine.recovery import rebuild_session

                    try:
                        trail_key = load_trail_key(settings.manhunt_trail_key)
                    except TrailKeyError:
                        trail_key = None

                    rows = (
                        await session.execute(
                            select(GameRow).where(
                                GameRow.status.in_(["head_start", "active", "paused", "lobby"])
                            )
                        )
                    ).scalars()
                    restored = 0
                    for row in rows:
                        if is_reserved_sample(row.join_code):
                            # TODO: persist demo snapshot if sample lobbies ever need crash
                            # recovery across restarts.
                            row.status = "abandoned"
                            continue
                        if row.inputs:
                            try:
                                logged = open_inputs(trail_key, row.inputs)
                                game = rebuild_session(
                                    game_id=row.id,
                                    arena=arena_from_dict(row.arena_snapshot),
                                    preset=row.preset_snapshot,
                                    seed=row.seed,
                                    join_code=row.join_code,
                                    inputs=logged,
                                    qr_key=settings.manhunt_qr_signing_key,
                                )
                            except Exception:
                                # A single broken trail (e.g. move_safe to a missing zone)
                                # must not keep the home server from booting. Abandoning it
                                # also stops it from failing again on every later restart.
                                log.exception(
                                    "game_rebuild_failed game_id=%s join_code=%s previous_status=%s "
                                    "action=marked_abandoned",
                                    row.id,
                                    row.join_code,
                                    row.status,
                                )
                                get_playtest_log().emit(
                                    "game_rebuild_failed",
                                    game_id=row.id,
                                    join_code=row.join_code,
                                    previous_status=row.status,
                                    action="marked_abandoned",
                                )
                                row.status = "abandoned"
                                continue
                            manager.sessions[row.id] = game
                            restored += 1
                        elif row.status in {"head_start", "active", "paused"}:
                            # No inputs to replay; mark abandoned so we never silently invent state.
                            row.status = "abandoned"
                    await session.commit()
                    _ = restored
                async with factory() as session:
                    try:
                        await purge_trails(session, settings.manhunt_trail_retention_days)
                    except Exception:
                        log.exception("trail_purge_failed")

                if settings.manhunt_tick_loop:
                    tick_task = asyncio.create_task(
                        manager.tick_loop(True, keep_alive=keep_alive, persist=persist_one)
                    )

                    async def daily_purge() -> None:
                        while True:
                            await asyncio.sleep(24 * 3600)
                            try:
                                async with factory() as session:
                                    await purge_trails(
                                        session, settings.manhunt_trail_retention_days
                                    )
                            except Exception:
                                log.exception("trail_purge_failed")

                    purge_task = asyncio.create_task(daily_purge())
            except Exception:
                log.exception("startup_failed")
                raise
            finally:
                startup_done.set()

        startup_task: asyncio.Task[None] | None = None
        if settings.manhunt_env == "test":
            # Unit tests use TestClient; they expect schema + recovery before the first API call.
            await startup()
        else:
            startup_task = asyncio.create_task(startup())
        try:
            yield
        finally:
            if startup_task is not None:
                startup_task.cancel()
                with contextlib.suppress(asyncio.CancelledError):
                    await startup_task
            for background in (tick_task, purge_task):
                if background:
                    background.cancel()
            for background in (tick_task, purge_task):
                if background:
                    with contextlib.suppress(asyncio.CancelledError):
                        await background
            await manager.drain_io()
            await manager.flush_all(persist_one)
            await engine.dispose()

    # The public Azure ingress should not serve the interactive schema.
    public_docs = None if settings.manhunt_env in {"azure", "prod"} else "/docs"
    app = FastAPI(
        title="TagSprint",
        version="0.1.0",
        lifespan=lifespan,
        docs_url=public_docs,
        redoc_url=None if public_docs is None else "/redoc",
        openapi_url=None if public_docs is None else "/openapi.json",
    )
    app.state.settings = settings
    app.state.manager = manager
    app.state.game_service = service
    app.state.session_factory = factory

    # Static web client (Vite / Cloudflare Pages) talks to this API cross-origin.
    # Add the Pages hostname via MANHUNT_CORS_ORIGINS when the site is published.
    if settings.cors_origins:
        app.add_middleware(
            CORSMiddleware,
            allow_origins=settings.cors_origins,
            allow_credentials=False,
            allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
            allow_headers=["Authorization", "Content-Type", "X-Manhunt-Dev-Secret"],
        )

    @app.middleware("http")
    async def wait_for_startup(request: Request, call_next):
        path = request.url.path
        if path not in {"/healthz", "/v1/healthz", "/readyz", "/v1/readyz"}:
            event: asyncio.Event | None = getattr(request.app.state, "startup_done", None)
            if event is not None and not event.is_set():
                try:
                    await asyncio.wait_for(event.wait(), timeout=55.0)
                except TimeoutError:
                    return _error_json(
                        503,
                        code=ErrorCode.INTERNAL.value,
                        message="Server is still starting. Try again shortly.",
                        details={},
                    )
        return await call_next(request)

    @app.middleware("http")
    async def security_headers(request: Request, call_next):
        response = await call_next(request)
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Referrer-Policy"] = "no-referrer"
        response.headers["X-Frame-Options"] = "DENY"
        return response

    @app.exception_handler(ApiError)
    async def api_error_handler(request: Request, exc: ApiError) -> JSONResponse:
        # 4xx noise stays out of the playtest error file except rate limits
        # and conflict codes that usually mean a real playtest snag.
        if exc.status_code >= 500 or exc.code in {
            ErrorCode.RATE_LIMITED,
            ErrorCode.GAME_FULL,
            ErrorCode.WRONG_PHASE,
            ErrorCode.INTERNAL,
        }:
            get_playtest_log().emit(
                "api_error",
                path=str(request.url.path),
                code=exc.code.value,
                status=exc.status_code,
                message=exc.message,
            )
        return _error_json(
            exc.status_code,
            code=exc.code.value,
            message=exc.message,
            details=exc.details,
        )

    @app.exception_handler(GameRuleError)
    async def rule_error_handler(request: Request, exc: GameRuleError) -> JSONResponse:
        get_playtest_log().emit(
            "api_error",
            path=str(request.url.path),
            code=exc.code.value,
            status=409,
            message=exc.message,
        )
        return _error_json(409, code=exc.code.value, message=exc.message, details={})

    @app.get("/.well-known/apple-app-site-association")
    @app.get("/apple-app-site-association")
    async def apple_app_site_association() -> JSONResponse:
        """Universal-link association for TagSprint invite links on the web client.

        The invite host must serve this file with no redirect. The app id is the
        Xcode team's id plus the bundle id the project signs.
        """
        return JSONResponse(
            {
                "applinks": {
                    "details": [
                        {
                            "appIDs": ["4WD39F62FH.app.tagup.ios"],
                            "components": [
                                {"/": "/join/*", "comment": "Invite link and invite QR"}
                            ],
                        }
                    ]
                }
            }
        )

    assets_root = Path(__file__).resolve().parent.parent / "assets"
    if assets_root.is_dir():
        app.mount("/static", StaticFiles(directory=assets_root), name="static")

    @app.get("/healthz")
    @app.get("/v1/healthz")
    async def healthz() -> dict[str, str]:
        return {"status": "ok"}

    @app.get("/readyz")
    @app.get("/v1/readyz")
    async def readyz(request: Request) -> dict[str, str | int]:
        event: asyncio.Event = request.app.state.startup_done
        if not event.is_set():
            return {"status": "starting", "active_games": manager.active_game_count()}
        return {"status": "ok", "active_games": manager.active_game_count()}

    app.include_router(bind_auth_routes(get_session, settings_dep, current_user))
    app.include_router(bind_me_routes(get_session, current_user))
    app.include_router(bind_arena_routes(get_session, current_user))
    app.include_router(presets_router)
    app.include_router(modules_router)
    app.include_router(bind_preset_save(get_session, current_user))

    app.include_router(bind_game_routes(get_session, current_user, service))
    app.include_router(bind_demo_routes(get_session, current_user, service, settings_dep))
    app.include_router(bind_ws(manager, settings_dep))
    # APPLICATIONINSIGHTS_CONNECTION_STRING is injected by Container Apps when
    # the Bicep Insights resource exists. Portal metrics use it; we do not
    # pull the OpenTelemetry SDK into this process.
    _ = Depends, select, ErrorCode
    return app


app = create_app()
