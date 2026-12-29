import hashlib
import hmac
import secrets
from uuid import UUID

from fastapi import APIRouter, Depends, Header, Request
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.auth.apple import verify_apple_token
from app.auth.delete import delete_account
from app.auth.names import assert_display_name_allowed, normalize_display_name
from app.auth.refresh import mint_refresh, rotate_refresh, store_refresh
from app.auth.tokens import issue_token
from app.db.models import DeviceToken, User
from app.errors import ApiError, ErrorCode


class DevAuthIn(BaseModel):
    display_name: str = Field(min_length=1, max_length=40)
    # Stable per-install id so two phones can share a display name before Apple auth.
    installation_id: str = Field(min_length=8, max_length=80)
    age: int = Field(ge=0, le=120)
    # Server-issued on the first Play tap. Later taps must present it.
    device_secret: str | None = Field(default=None, min_length=16, max_length=128)


class AppleAuthIn(BaseModel):
    identity_token: str
    display_name: str | None = None
    nonce: str = Field(min_length=8, max_length=128)
    age: int | None = Field(default=None, ge=0, le=120)


class RefreshIn(BaseModel):
    refresh_token: str


class LogoutIn(BaseModel):
    refresh_token: str | None = None


class BlockPlayerIn(BaseModel):
    player_id: UUID


class UserOut(BaseModel):
    id: str
    display_name: str
    avatar_url: str | None = None


class AuthOut(BaseModel):
    access_token: str
    expires_at: str
    user: UserOut
    refresh_token: str | None = None
    device_secret: str | None = None


def _install_handle(installation_id: str) -> str:
    cleaned = "".join(ch.lower() if ch.isalnum() else "-" for ch in installation_id).strip("-")
    return f"install-{(cleaned or 'device')[:64]}"


def _user_out(user: User) -> UserOut:
    # avatar_url is wired for clients; upload is intentionally not implemented yet.
    return UserOut(id=str(user.id), display_name=user.display_name, avatar_url=None)


async def _issue(
    session: AsyncSession, user: User, settings, *, device_secret: str | None = None
) -> AuthOut:
    token, expires = issue_token(user.id, settings.manhunt_session_signing_key)
    refresh = mint_refresh()
    await store_refresh(session, user.id, refresh)
    await session.commit()
    return AuthOut(
        access_token=token,
        expires_at=expires.isoformat(),
        user=_user_out(user),
        refresh_token=refresh,
        device_secret=device_secret,
    )


def _dev_secret_ok(presented: str, expected: str) -> bool:
    if not expected:
        return False
    # Hash first so compare_digest always sees equal-length values. A raw
    # length check leaked the party-secret length.
    left = hashlib.sha256(presented.encode()).digest()
    right = hashlib.sha256(expected.encode()).digest()
    return hmac.compare_digest(left, right)


def _hash_device_secret(raw: str) -> str:
    return hashlib.sha256(raw.encode()).hexdigest()


def _device_secret_ok(presented: str | None, stored_hash: str | None) -> bool:
    if not presented or not stored_hash:
        return False
    return hmac.compare_digest(_hash_device_secret(presented), stored_hash)


def bind_auth_routes(get_session, get_settings, current_user):
    from app.games.join_limit import DevAuthRateLimiter, RefreshRateLimiter, request_client_ip

    dev_limiter = DevAuthRateLimiter()
    refresh_limiter = RefreshRateLimiter()
    router = APIRouter(prefix="/v1/auth", tags=["auth"])

    @router.post("/dev", response_model=AuthOut)
    async def dev_auth(
        body: DevAuthIn,
        request: Request,
        session: AsyncSession = Depends(get_session),
        dev_secret: str | None = Header(default=None, alias="X-Manhunt-Dev-Secret"),
    ) -> AuthOut:
        settings = get_settings()
        if not settings.manhunt_dev_auth:
            raise ApiError(ErrorCode.FORBIDDEN, "Dev sign-in is disabled.", status_code=403)
        dev_limiter.hit(
            request_client_ip(request, trust_cf_header=settings.manhunt_env == "home")
        )
        # Home publishes this route through the tunnel. The party secret is
        # what stops a stranger who only has the URL from minting accounts.
        if settings.manhunt_env == "home" or settings.manhunt_dev_auth_secret:
            if not _dev_secret_ok(dev_secret or "", settings.manhunt_dev_auth_secret):
                raise ApiError(ErrorCode.FORBIDDEN, "Dev sign-in is disabled.", status_code=403)
        if body.age < 13:
            raise ApiError(
                ErrorCode.TOO_YOUNG,
                "TagSprint is not available for people under 13.",
                status_code=403,
            )
        assert_display_name_allowed(body.display_name)
        name = normalize_display_name(body.display_name)
        # Display name is public on the roster. Account identity is the install
        # plus a server-issued device secret, even if an old env still sets
        # MANHUNT_NAME_SIGN_IN.
        _ = settings.manhunt_name_sign_in
        handle = _install_handle(body.installation_id)
        user = await session.scalar(select(User).where(User.dev_handle == handle))
        issued_secret: str | None = None
        if user is None:
            issued_secret = secrets.token_urlsafe(32)
            user = User(
                dev_handle=handle,
                display_name=name,
                dev_secret_hash=_hash_device_secret(issued_secret),
            )
            session.add(user)
        elif user.dev_secret_hash is None:
            if settings.manhunt_env in {"home", "azure", "prod"}:
                raise ApiError(
                    ErrorCode.FORBIDDEN,
                    "This install must present its device secret.",
                    status_code=403,
                )
            # test/local only: one-time bind for rows created before device secrets.
            issued_secret = secrets.token_urlsafe(32)
            user.dev_secret_hash = _hash_device_secret(issued_secret)
            user.display_name = name
        elif not _device_secret_ok(body.device_secret, user.dev_secret_hash):
            raise ApiError(
                ErrorCode.FORBIDDEN,
                "This install must present its device secret.",
                status_code=403,
            )
        else:
            # Same install can rename between Play taps; identity stays the install id.
            user.display_name = name
        await session.commit()
        await session.refresh(user)
        return await _issue(session, user, settings, device_secret=issued_secret)

    @router.post("/apple", response_model=AuthOut)
    async def apple_auth(
        body: AppleAuthIn, session: AsyncSession = Depends(get_session)
    ) -> AuthOut:
        settings = get_settings()
        # The browser's Services ID must be grouped under the iOS App ID at Apple,
        # so both audiences carry the same `sub` and reach the same account.
        configured = (settings.manhunt_apple_audience, settings.manhunt_apple_web_audience)
        audiences = [aud.strip() for aud in configured if aud.strip()]
        sub = await verify_apple_token(body.identity_token, audiences, nonce=body.nonce)
        if body.age is not None and body.age < 13:
            raise ApiError(
                ErrorCode.TOO_YOUNG,
                "TagSprint is not available for people under 13.",
                status_code=403,
            )
        user = await session.scalar(select(User).where(User.apple_sub == sub))
        if user is None:
            if body.age is None:
                raise ApiError(
                    ErrorCode.TOO_YOUNG,
                    "TagSprint is not available for people under 13.",
                    status_code=403,
                )
            name = normalize_display_name((body.display_name or "Player").strip() or "Player")
            assert_display_name_allowed(name)
            user = User(apple_sub=sub, display_name=name)
            session.add(user)
            await session.commit()
            await session.refresh(user)
        return await _issue(session, user, settings)

    @router.post("/refresh", response_model=AuthOut)
    async def refresh(
        body: RefreshIn,
        request: Request,
        session: AsyncSession = Depends(get_session),
    ) -> AuthOut:
        settings = get_settings()
        refresh_limiter.hit(
            request_client_ip(
                request,
                trust_cf_header=settings.manhunt_env == "home",
                trust_azure_ingress=settings.manhunt_env == "azure",
            )
        )
        access, new_refresh, expires = await rotate_refresh(
            session, body.refresh_token, settings.manhunt_session_signing_key
        )
        # rotate_refresh already committed; load the user from the new access token.
        from app.auth.tokens import parse_token

        user_id = parse_token(access, settings.manhunt_session_signing_key)
        user = await session.get(User, user_id)
        if user is None:
            raise ApiError(ErrorCode.UNAUTHORIZED, "Unknown user.", status_code=401)
        return AuthOut(
            access_token=access,
            expires_at=expires.isoformat(),
            user=_user_out(user),
            refresh_token=new_refresh,
        )

    @router.post("/logout")
    async def logout(
        body: LogoutIn | None = None,
        session: AsyncSession = Depends(get_session),
        user=Depends(current_user),
    ) -> dict:
        from datetime import UTC, datetime

        from app.auth.refresh import revoke_refresh

        raw = body.refresh_token if body is not None else None
        user.session_invalid_before = datetime.now(UTC)
        await revoke_refresh(session, raw, user.id)
        return {"ok": True}

    return router


class DeviceTokenIn(BaseModel):
    token: str = Field(min_length=8, max_length=256, pattern=r"^[A-Za-z0-9_-]+$")


def bind_me_routes(get_session, current_user):
    me_router = APIRouter(prefix="/v1", tags=["auth"])

    @me_router.get("/me")
    async def me(user=Depends(current_user)) -> dict:
        return {"id": str(user.id), "display_name": user.display_name, "avatar_url": None}

    @me_router.put("/me/device-token")
    async def save_device_token(
        body: DeviceTokenIn,
        session: AsyncSession = Depends(get_session),
        user=Depends(current_user),
    ) -> dict:
        row = await session.get(DeviceToken, user.id)
        if row is None:
            session.add(DeviceToken(user_id=user.id, token=body.token))
        else:
            row.token = body.token
        await session.commit()
        return {"ok": True}

    @me_router.post("/me/blocks")
    async def block_player(
        body: BlockPlayerIn,
        session: AsyncSession = Depends(get_session),
        user=Depends(current_user),
    ) -> dict:
        from app.social.blocks import upsert_block

        await upsert_block(session, user.id, body.player_id)
        await session.commit()
        return {"ok": True}

    @me_router.delete("/me/blocks/{player_id}")
    async def unblock_player(
        player_id: UUID,
        session: AsyncSession = Depends(get_session),
        user=Depends(current_user),
    ) -> dict:
        from app.social.blocks import remove_block

        await remove_block(session, user.id, player_id)
        await session.commit()
        return {"ok": True}

    @me_router.delete("/me")
    async def delete_me(
        request: Request,
        session: AsyncSession = Depends(get_session),
        user=Depends(current_user),
    ) -> dict:
        manager = request.app.state.manager
        await delete_account(session, user, manager=manager)
        await session.commit()
        return {"ok": True}

    return me_router
