"""Browser Sign in with Apple issues tokens for a Services ID, not the bundle id."""

import hashlib
import json
import plistlib
import time
from pathlib import Path
from types import SimpleNamespace

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi.testclient import TestClient

import app.auth.apple as apple_auth
from tests.conftest import make_test_app

REPO_ROOT = Path(__file__).resolve().parents[3]
NONCE = "nonce-value-web-1"
# One key for the module; RSA generation is the slow part.
PRIVATE_KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)


class _FakeJWKS:
    def __init__(self, _url: str) -> None:
        pass

    def get_signing_key_from_jwt(self, _token: str) -> SimpleNamespace:
        return SimpleNamespace(key=PRIVATE_KEY.public_key())


@pytest.fixture(autouse=True)
def fake_jwks(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(apple_auth, "JWKSClientFactory", _FakeJWKS)
    monkeypatch.setenv("MANHUNT_APPLE_AUDIENCE", "app.tagup.ios")
    monkeypatch.delenv("MANHUNT_APPLE_WEB_AUDIENCE", raising=False)


def _sign_in(client: TestClient, audience: str):
    token = jwt.encode(
        {
            "iss": apple_auth.APPLE_ISS,
            "aud": audience,
            "sub": "apple-sub-shared",
            "exp": int(time.time()) + 600,
            "nonce": hashlib.sha256(NONCE.encode()).hexdigest(),
        },
        PRIVATE_KEY,
        algorithm="RS256",
    )
    return client.post(
        "/v1/auth/apple",
        json={"identity_token": token, "display_name": "Casey", "age": 20, "nonce": NONCE},
    )


def test_web_audience_is_off_by_default(client: TestClient) -> None:
    assert _sign_in(client, "app.tagup.ios").status_code == 200
    assert _sign_in(client, "app.tagup.web").status_code == 401
    assert _sign_in(client, "").status_code == 401


def test_web_audience_signs_in_to_the_same_account(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    # Settings are read once when the app is created.
    monkeypatch.setenv("MANHUNT_APPLE_WEB_AUDIENCE", " app.tagup.web ")
    with TestClient(make_test_app(tmp_path)) as client:
        ios = _sign_in(client, "app.tagup.ios")
        web = _sign_in(client, "app.tagup.web")
        assert ios.status_code == 200, ios.text
        assert web.status_code == 200, web.text
        assert ios.json()["user"]["id"] == web.json()["user"]["id"]
        assert _sign_in(client, "com.example.other").status_code == 401


def test_web_host_serves_the_same_association_the_app_claims(client: TestClient) -> None:
    # Apple fetches this from the invite host, which is Cloudflare Pages, not the API.
    public = REPO_ROOT / "web" / "public"
    served = json.loads((public / ".well-known" / "apple-app-site-association").read_text())
    assert served == client.get("/.well-known/apple-app-site-association").json()
    headers = (public / "_headers").read_text()
    assert "/.well-known/apple-app-site-association\n  Content-Type: application/json" in headers
    entitlements = plistlib.loads((REPO_ROOT / "ios/Manhunt/Manhunt.entitlements").read_bytes())
    domains = entitlements["com.apple.developer.associated-domains"]
    assert domains == ["applinks:manhunt-app.pages.dev"]
