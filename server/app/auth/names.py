"""Display name normalization and blocklist (shared with arena / preset labels)."""

from __future__ import annotations

from app.auth.text_policy import assert_label_allowed, normalize_label


def normalize_display_name(name: str) -> str:
    # NFC so composed accents match; tokens must stay in sync with iOS DisplayNameRules.
    return normalize_label(name)


def assert_display_name_allowed(name: str) -> None:
    assert_label_allowed(name, field="Display name")