import pytest

from app.auth.text_policy import assert_label_allowed
from app.errors import ApiError, ErrorCode


def test_blocked_slur() -> None:
    with pytest.raises(ApiError) as exc:
        assert_label_allowed("hello retard world", field="Zone name")
    assert exc.value.code == ErrorCode.NAME_BLOCKED


def test_part_token_slur() -> None:
    with pytest.raises(ApiError):
        assert_label_allowed("zone retard north", field="Name")


def test_leetspeak_variant() -> None:
    with pytest.raises(ApiError):
        assert_label_allowed("r3tard", field="Name")


def test_over_length() -> None:
    with pytest.raises(ApiError) as exc:
        assert_label_allowed("a" * 41, field="Name")
    assert exc.value.code == ErrorCode.VALIDATION_FAILED


def test_trim_and_allow() -> None:
    assert assert_label_allowed("  North lot  ", field="Name") == "North lot"