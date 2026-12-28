from datetime import UTC, datetime, timedelta
from uuid import UUID

import jwt

from app.errors import ApiError, ErrorCode


def issue_token(user_id: UUID, key: str, hours: int = 24) -> tuple[str, datetime]:
    now = datetime.now(UTC)
    expires = now + timedelta(hours=hours)
    token = jwt.encode(
        {"sub": str(user_id), "exp": expires, "iat": now},
        key,
        algorithm="HS256",
    )
    return token, expires


def parse_token(token: str, key: str) -> UUID:
    payload = decode_token_payload(token, key)
    return UUID(str(payload["sub"]))


def decode_token_payload(token: str, key: str) -> dict:
    try:
        return jwt.decode(token, key, algorithms=["HS256"])
    except jwt.ExpiredSignatureError as exc:
        raise ApiError(ErrorCode.TOKEN_EXPIRED, "Session expired.", status_code=401) from exc
    except (jwt.InvalidTokenError, ValueError, KeyError) as exc:
        raise ApiError(ErrorCode.TOKEN_INVALID, "Invalid session.", status_code=401) from exc