"""Dev sign-in must not treat a public install id as a password."""

from __future__ import annotations

from pathlib import Path
from uuid import uuid4

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app


def _client(tmp_path: Path) -> TestClient:
    settings = Settings(
        manhunt_env="test",
        manhunt_dev_auth=True,
        manhunt_tick_loop=False,
        manhunt_session_signing_key="x" * 32,
        manhunt_qr_signing_key="y" * 32,
        manhunt_database_url=f"sqlite+aiosqlite:///{tmp_path / 'device.db'}",
        manhunt_playtest_log_dir="",
        manhunt_name_sign_in=True,
    )
    return TestClient(create_app(settings))


def _signin(
    client: TestClient,
    name: str,
    install: str,
    device_secret: str | None = None,
):
    body: dict = {"display_name": name, "installation_id": install, "age": 18}
    if device_secret is not None:
        body["device_secret"] = device_secret
    return client.post("/v1/auth/dev", json=body)


def test_first_dev_sign_in_returns_a_device_secret(tmp_path: Path) -> None:
    with _client(tmp_path) as client:
        response = _signin(client, "Casey", "install-aaaa-1111")
    assert response.status_code == 200, response.text
    secret = response.json().get("device_secret")
    assert isinstance(secret, str)
    assert len(secret) >= 32


def test_same_install_without_device_secret_cannot_take_the_account(tmp_path: Path) -> None:
    with _client(tmp_path) as client:
        first = _signin(client, "Casey", "install-aaaa-1111")
        assert first.status_code == 200, first.text
        stolen = _signin(client, "Casey", "install-aaaa-1111")
    assert stolen.status_code == 403
    assert stolen.json()["error"]["code"] == "FORBIDDEN"


def test_same_install_with_device_secret_keeps_the_account(tmp_path: Path) -> None:
    with _client(tmp_path) as client:
        first = _signin(client, "Casey", "install-aaaa-1111").json()
        again = _signin(
            client, "Casey Lee", "install-aaaa-1111", device_secret=first["device_secret"]
        )
    assert again.status_code == 200, again.text
    assert again.json()["user"]["id"] == first["user"]["id"]
    assert again.json()["user"]["display_name"] == "Casey Lee"


def test_name_sign_in_flag_does_not_merge_two_installs(tmp_path: Path) -> None:
    with _client(tmp_path) as client:
        phone = _signin(client, "Benny", "install-phone-aaaa").json()
        laptop = _signin(client, "Benny", "install-laptop-bbbb").json()
    assert phone["user"]["id"] != laptop["user"]["id"]


def test_wrong_device_secret_is_rejected(tmp_path: Path) -> None:
    install = str(uuid4())
    with _client(tmp_path) as client:
        first = _signin(client, "Casey", install)
        assert first.status_code == 200, first.text
        denied = _signin(client, "Casey", install, device_secret="not-the-device-secret-value")
    assert denied.status_code == 403
    assert denied.json()["error"]["code"] == "FORBIDDEN"
