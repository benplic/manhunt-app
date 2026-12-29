"""Fail a deploy early, with a readable reason, before Azure spends minutes on it.

Standard library only, because the Deploy workflow runs it on the runner's python.
Output names the offending secret and never prints its value.
"""

from __future__ import annotations

import base64
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from collections.abc import Callable, Mapping

# The published placeholders in app/config.py that are long enough to pass the
# length check. A test keeps the two lists in step.
KNOWN_DEFAULTS = frozenset(
    {
        "dev-session-signing-key-change-me",
        "ci-session-signing-key-change-me",
        "test-session-signing-key-change-me",
        "replace-with-a-long-random-string",
        "replace-with-a-different-long-random-string",
        "ab" * 32,
    }
)

REQUIRED = (
    "MANHUNT_SESSION_SIGNING_KEY",
    "MANHUNT_QR_SIGNING_KEY",
    "MANHUNT_TRAIL_KEY",
    "MANHUNT_POSTGRES_ADMIN_PASSWORD",
)

_MANIFEST_TYPES = ", ".join(
    (
        "application/vnd.oci.image.manifest.v1+json",
        "application/vnd.oci.image.index.v1+json",
        "application/vnd.docker.distribution.manifest.v2+json",
        "application/vnd.docker.distribution.manifest.list.v2+json",
    )
)


class PreflightError(RuntimeError):
    """The deploy cannot succeed with this configuration."""


def _trail_key_ok(value: str) -> bool:
    """Mirror app.crypto.load_trail_key. The server boots on a bad key, then 500s."""
    text = value.strip()
    if len(text) == 64:
        try:
            bytes.fromhex(text)
        except ValueError:
            return False
        return True
    return len(text.encode("utf-8")) == 32


def _password_problem(value: str) -> str | None:
    """Azure Database for PostgreSQL admin password rules."""
    if value == "replace-in-pipeline":
        return "is still the placeholder"
    if not 8 <= len(value) <= 128:
        return "must be 8 to 128 characters"
    classes = sum(bool(re.search(p, value)) for p in ("[A-Z]", "[a-z]", "[0-9]", "[^A-Za-z0-9]"))
    if classes < 3:
        return "needs three of: uppercase, lowercase, digits, symbols"
    return None


def check_secrets(env: Mapping[str, str]) -> list[str]:
    problems: list[str] = []
    for name in REQUIRED:
        value = env.get(name, "")
        if not value:
            problems.append(f"{name} is not set in this GitHub environment")
        elif name == "MANHUNT_POSTGRES_ADMIN_PASSWORD":
            if problem := _password_problem(value):
                problems.append(f"{name} {problem}")
        elif len(value) < 32:
            problems.append(f"{name} must be at least 32 characters (openssl rand -hex 32)")
        elif value in KNOWN_DEFAULTS:
            problems.append(f"{name} is a published placeholder")
        elif name == "MANHUNT_TRAIL_KEY" and not _trail_key_ok(value):
            problems.append(f"{name} must be 64 hex characters (openssl rand -hex 32)")
    return problems


def can_pull(repo: str, tag: str, secret: str) -> bool:
    """Ask GHCR for the manifest the way a client would. False means refused.

    Network trouble and 5xx raise, so an outage is not mistaken for a bad token.
    """
    query = urllib.parse.urlencode({"service": "ghcr.io", "scope": f"repository:{repo}:pull"})
    token_request = urllib.request.Request(f"https://ghcr.io/token?{query}")
    if secret:
        owner = repo.split("/", 1)[0]
        basic = base64.b64encode(f"{owner}:{secret}".encode()).decode()
        token_request.add_header("Authorization", f"Basic {basic}")
    try:
        with urllib.request.urlopen(token_request, timeout=20) as response:
            bearer = json.load(response)["token"]
        manifest_request = urllib.request.Request(
            f"https://ghcr.io/v2/{repo}/manifests/{tag}",
            headers={"Authorization": f"Bearer {bearer}", "Accept": _MANIFEST_TYPES},
        )
        with urllib.request.urlopen(manifest_request, timeout=20):
            return True
    except urllib.error.HTTPError as exc:
        if exc.code in {401, 403, 404}:
            return False
        raise


def choose_pull_mode(
    repo: str, tag: str, secret: str, probe: Callable[[str, str, str], bool] = can_pull
) -> str:
    """Use the token while it works. An expired token must not block a public image."""
    if secret and probe(repo, tag, secret):
        return "token"
    if probe(repo, tag, ""):
        if secret:
            print(
                "::warning::GHCR rejected GHCR_PULL_TOKEN. The image is public, "
                "so the app will pull it without credentials.",
                file=sys.stderr,
            )
        return "anonymous"
    if secret:
        raise PreflightError(
            "GHCR rejected GHCR_PULL_TOKEN. Use a classic PAT with the read:packages scope."
        )
    raise PreflightError("The image is private and GHCR_PULL_TOKEN is not set.")


def main(argv: list[str]) -> int:
    if argv[1:2] == ["secrets"]:
        problems = check_secrets(os.environ)
        for problem in problems:
            print(f"::error::{problem}")
        if problems:
            return 1
        print("Required secrets are present and well formed.")
        return 0
    if argv[1:2] == ["pull-mode"] and len(argv) == 4:
        secret = os.environ.get("GHCR_PULL_TOKEN", "")
        try:
            mode = choose_pull_mode(argv[2], argv[3], secret)
        except PreflightError as exc:
            print(f"::error::{exc}", file=sys.stderr)
            return 1
        except (OSError, ValueError, KeyError) as exc:
            # This check is advisory when the registry misbehaves: keep going as configured.
            print(f"::warning::Could not check image pull ({type(exc).__name__}).", file=sys.stderr)
            mode = "token" if secret else "anonymous"
        print(mode)
        return 0
    print("usage: deploy_preflight.py secrets | pull-mode <repo> <tag>", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
