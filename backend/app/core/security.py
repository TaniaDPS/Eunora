import base64
import binascii
import hashlib
import re
import secrets

from app.core.config import settings


def generate_session_token() -> str:
    return f"bd_{secrets.token_urlsafe(settings.anonymous_token_bytes)}"


def hash_session_token(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def validate_session_token(token: str) -> str:
    """Validate the canonical format of a client-generated session token."""
    match = re.fullmatch(r"bd_([A-Za-z0-9_-]+)", token)

    if match is None:
        raise ValueError("Invalid session token format")

    encoded = match.group(1)
    padded = encoded + "=" * (-len(encoded) % 4)

    try:
        decoded = base64.b64decode(
            padded,
            altchars=b"-_",
            validate=True,
        )
    except (binascii.Error, ValueError) as exc:
        raise ValueError("Invalid session token encoding") from exc

    if not 32 <= len(decoded) <= 64:
        raise ValueError("Invalid session token length")

    canonical = base64.urlsafe_b64encode(decoded).decode("ascii").rstrip("=")

    if canonical != encoded:
        raise ValueError("Non-canonical session token")

    return token
