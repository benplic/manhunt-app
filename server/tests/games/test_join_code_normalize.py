"""Join code normalization matches iOS and web clients."""

from app.games.join_code import is_valid, normalize


def test_normalize_strips_internal_whitespace() -> None:
    assert normalize("merc 42") == "MERC42"
    assert normalize("  park42  ") == "PARK42"
    assert is_valid("merc 42")


def test_normalize_rejects_ambiguous_after_strip() -> None:
    assert normalize("park4o") == "PARK4O"
    assert not is_valid("park4o")