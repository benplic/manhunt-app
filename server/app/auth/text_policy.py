"""Shared rules for user-visible labels (names, titles). Display names use names.py."""

from __future__ import annotations

import re
import unicodedata

from app.errors import ApiError, ErrorCode

# Tokens after normalization. Keep in sync with iOS DisplayNameRules and web userLabelRules.
_BLOCKED_TOKENS = frozenset(
    {
        "nigger",
        "nigga",
        "faggot",
        "fag",
        "retard",
        "retarded",
        "kike",
        "chink",
        "spic",
        "tranny",
        "whore",
        "slut",
        "rape",
        "rapist",
        "nazi",
        "hitler",
        "kkk",
    }
)

_MAX_LABEL_LEN = 40
_SPACE = re.compile(r"\s+")
_OBFUSCATION = re.compile(r"[^a-z0-9]+")
# Common leetspeak so "r3tard" and "n1gger" match the blocked tokens.
_LEET = str.maketrans(
    {
        "0": "o",
        "1": "i",
        "3": "e",
        "4": "a",
        "5": "s",
        "7": "t",
        "@": "a",
        "$": "s",
    }
)


def normalize_label(text: str) -> str:
    return _SPACE.sub(" ", unicodedata.normalize("NFC", text).strip())


def _fold_leet(text: str) -> str:
    return text.lower().translate(_LEET)


def tokenize_label(text: str) -> set[str]:
    folded = _fold_leet(normalize_label(text))
    collapsed = _OBFUSCATION.sub("", folded)
    tokens: set[str] = set()
    if collapsed:
        tokens.add(collapsed)
    for part in re.split(r"[^a-z0-9]+", folded):
        if len(part) >= 3:
            tokens.add(part)
    return tokens


def assert_label_allowed(name: str, *, field: str = "Name") -> str:
    """Return normalized label or raise NAME_BLOCKED / VALIDATION_FAILED."""
    cleaned = normalize_label(name)
    if not cleaned or len(cleaned) > _MAX_LABEL_LEN:
        raise ApiError(
            ErrorCode.VALIDATION_FAILED,
            f"{field} must be 1 to {_MAX_LABEL_LEN} characters.",
            status_code=422,
        )
    if tokenize_label(cleaned) & _BLOCKED_TOKENS:
        raise ApiError(
            ErrorCode.NAME_BLOCKED,
            "That name is not allowed.",
            status_code=422,
        )
    return cleaned


def clip_label(name: str) -> str:
    return normalize_label(name)[:_MAX_LABEL_LEN]
