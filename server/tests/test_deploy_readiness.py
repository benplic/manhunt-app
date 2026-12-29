"""Guards for the Azure deploy path: image contents, preflight checks, and run-time behavior."""

from __future__ import annotations

import importlib.util
import sys
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from app.config import KNOWN_INSECURE_SECRETS, Settings
from app.games.join_limit import request_client_ip
from app.main import create_app
from app.realtime.manager import SessionManager
from tests.engine.helpers import make_session
from tests.sim.test_tick_loop import FakeTime, _SlowSocket

SERVER_ROOT = Path(__file__).resolve().parents[1]
REPO_ROOT = SERVER_ROOT.parent
IDLE_S = 600.0


def _preflight():
    path = SERVER_ROOT / "scripts" / "deploy_preflight.py"
    spec = importlib.util.spec_from_file_location("deploy_preflight", path)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def _good_env(**overrides: str) -> dict[str, str]:
    env = {
        "MANHUNT_SESSION_SIGNING_KEY": "1" * 64,
        "MANHUNT_QR_SIGNING_KEY": "2" * 64,
        "MANHUNT_TRAIL_KEY": "3" * 64,
        "MANHUNT_POSTGRES_ADMIN_PASSWORD": "Abc123defGhi/jkl+Mno",
    }
    env.update(overrides)
    return env


# --- image and template -------------------------------------------------------------


def test_image_ships_the_static_assets_the_app_serves() -> None:
    dockerfile = (SERVER_ROOT / "Dockerfile").read_text()
    assert (SERVER_ROOT / "assets" / "demo" / "hide42_l1.png").is_file()
    assert "COPY assets /app/assets" in dockerfile


@pytest.mark.skipif(not (REPO_ROOT / "infra").is_dir(), reason="repo root not mounted")
def test_key_vault_access_is_granted_before_the_app_exists() -> None:
    template = (REPO_ROOT / "infra" / "main.bicep").read_text()
    app_block = template.split("resource app ", 1)[1]
    assert "type: 'SystemAssigned'" not in template
    assert "identity: 'system'" not in template
    assert "principalId: appIdentity.properties.principalId" in template
    assert "kvAccess" in app_block.split("dependsOn:", 1)[1]


# --- preflight ----------------------------------------------------------------------


def test_preflight_accepts_well_formed_secrets() -> None:
    assert _preflight().check_secrets(_good_env()) == []


def test_preflight_names_every_missing_secret() -> None:
    problems = _preflight().check_secrets({})
    assert len(problems) == 4
    assert all("is not set" in problem for problem in problems)


@pytest.mark.parametrize(
    ("name", "value"),
    [
        ("MANHUNT_SESSION_SIGNING_KEY", "too-short-value"),
        ("MANHUNT_QR_SIGNING_KEY", "dev-qr-signing-key-change-me"),
        ("MANHUNT_TRAIL_KEY", "z" * 64),
        ("MANHUNT_TRAIL_KEY", "q" * 43),
        ("MANHUNT_POSTGRES_ADMIN_PASSWORD", "Ab1"),
        ("MANHUNT_POSTGRES_ADMIN_PASSWORD", "A1b" * 50),
        ("MANHUNT_POSTGRES_ADMIN_PASSWORD", "onlylowercaseletters"),
        ("MANHUNT_POSTGRES_ADMIN_PASSWORD", "replace-in-pipeline"),
    ],
)
def test_preflight_rejects_bad_values_without_printing_them(name: str, value: str) -> None:
    problems = _preflight().check_secrets(_good_env(**{name: value}))
    assert len(problems) == 1
    assert name in problems[0]
    assert value not in problems[0]


def test_preflight_known_defaults_match_the_server() -> None:
    script = _preflight()
    # Placeholders shorter than 32 characters are already refused on length.
    long_defaults = {value for value in KNOWN_INSECURE_SECRETS if len(value) >= 32}
    assert long_defaults <= script.KNOWN_DEFAULTS


@pytest.mark.parametrize(
    ("token", "anonymous_ok", "token_ok", "expected"),
    [
        ("ghp_x", True, True, "token"),
        ("ghp_x", False, True, "token"),
        ("ghp_x", True, False, "anonymous"),
        ("", True, False, "anonymous"),
    ],
)
def test_pull_mode(token: str, anonymous_ok: bool, token_ok: bool, expected: str) -> None:
    def can_pull(_repo: str, _tag: str, secret: str) -> bool:
        return token_ok if secret else anonymous_ok

    assert _preflight().choose_pull_mode("o/r/i", "abc", token, can_pull) == expected


@pytest.mark.parametrize("token", ["", "ghp_expired"])
def test_pull_mode_fails_when_a_private_image_cannot_be_pulled(token: str) -> None:
    script = _preflight()
    with pytest.raises(script.PreflightError, match="GHCR_PULL_TOKEN"):
        script.choose_pull_mode("o/r/i", "abc", token, lambda *_: False)


# --- deploy gate --------------------------------------------------------------------


def _lobby_manager(idle: float = IDLE_S):
    fake = FakeTime()
    manager = SessionManager(idle_freeze_s=idle, monotonic=fake.monotonic)
    lobby, _ = make_session(join_code="ABC234")
    manager.sessions[lobby.state.game_id] = lobby
    manager.note_activity(lobby.state.game_id)
    return manager, lobby, fake


def test_abandoned_lobby_stops_blocking_deploys_but_stays_open() -> None:
    manager, lobby, fake = _lobby_manager()
    fake.now += IDLE_S - 1
    assert manager.active_game_count() == 1
    fake.now += 1
    assert manager.active_game_count() == 0
    assert manager.has_live_games() is False
    assert lobby.idle_frozen is False
    assert lobby.state.phase == "lobby"

    manager.note_activity(lobby.state.game_id)
    assert manager.active_game_count() == 1


def test_lobby_with_a_connected_phone_keeps_blocking_deploys() -> None:
    manager, lobby, fake = _lobby_manager()
    manager.attach(lobby.state.game_id, uuid4(), _SlowSocket())
    fake.now += IDLE_S * 5
    manager.tick_all()
    assert manager.active_game_count() == 1


def test_lobby_counts_forever_when_idle_freeze_is_off() -> None:
    manager, _lobby, fake = _lobby_manager(idle=0)
    fake.now += 100_000
    assert manager.active_game_count() == 1


def test_readyz_drops_an_abandoned_lobby(client: TestClient) -> None:
    manager: SessionManager = client.app.state.manager
    fake = FakeTime()
    manager._monotonic = fake.monotonic
    manager.idle_freeze_s = IDLE_S
    lobby, _ = make_session(join_code="ABC234")
    manager.sessions[lobby.state.game_id] = lobby
    assert client.get("/v1/readyz").json()["active_games"] == 1
    fake.now += IDLE_S
    assert client.get("/v1/readyz").json()["active_games"] == 0
    del manager.sessions[lobby.state.game_id]


# --- client address behind Container Apps -------------------------------------------


def _request(**headers: str):
    return SimpleNamespace(headers=headers, client=SimpleNamespace(host="10.20.0.9"))


def test_azure_uses_the_address_ingress_appended() -> None:
    request = _request(**{"X-Forwarded-For": "1.1.1.1, 203.0.113.7"})
    assert (
        request_client_ip(request, trust_cf_header=False, trust_azure_ingress=True)
        == "203.0.113.7"
    )


@pytest.mark.parametrize("value", ["", "not-an-ip", "203.0.113.7,"])
def test_azure_falls_back_to_the_socket_address(value: str) -> None:
    request = _request(**{"X-Forwarded-For": value})
    assert (
        request_client_ip(request, trust_cf_header=False, trust_azure_ingress=True) == "10.20.0.9"
    )


def test_forwarded_header_is_ignored_off_azure() -> None:
    request = _request(**{"X-Forwarded-For": "203.0.113.7"})
    assert request_client_ip(request, trust_cf_header=True) == "10.20.0.9"


def test_azure_players_do_not_share_one_refresh_limit(tmp_path: Path) -> None:
    settings = Settings(
        manhunt_env="azure",
        manhunt_dev_auth=False,
        manhunt_tick_loop=False,
        manhunt_session_signing_key="1" * 64,
        manhunt_qr_signing_key="2" * 64,
        manhunt_trail_key="3" * 64,
        manhunt_database_url=f"sqlite+aiosqlite:///{tmp_path / 'azure.db'}",
    )
    with TestClient(create_app(settings)) as client:

        def refresh(ip: str) -> int:
            return client.post(
                "/v1/auth/refresh",
                json={"refresh_token": "nope"},
                headers={"X-Forwarded-For": ip},
            ).status_code

        assert [refresh("203.0.113.1") for _ in range(11)][-1] == 429
        assert refresh("203.0.113.2") == 401
