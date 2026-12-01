"""Verify Google identity tokens against the configured OAuth audience."""

import re
from dataclasses import dataclass
from functools import partial

from app.core.config import settings
from app.core.errors import AppError


@dataclass(frozen=True, slots=True)
class GoogleIdentity:
    sub: str
    email: str
    display_name: str | None = None


def verify_google_id_token(token: str) -> GoogleIdentity:
    audience = settings.google_client_id.strip()
    if not audience:
        raise AppError(503, "google_unavailable", "El acceso con Google no está configurado.")

    from google.auth.exceptions import GoogleAuthError, TransportError
    from google.auth.transport.requests import Request
    from google.oauth2 import id_token

    try:
        claims = id_token.verify_oauth2_token(  # type: ignore[no-untyped-call]
            token, partial(Request(), timeout=10), audience=audience
        )
    except TransportError:
        raise AppError(
            503, "google_unavailable", "No pudimos contactar a Google. Reintenta."
        ) from None
    except (ValueError, GoogleAuthError):
        raise AppError(
            401, "invalid_google_token", "No pudimos verificar tu cuenta de Google."
        ) from None

    sub = claims.get("sub")
    email = claims.get("email")
    if (
        not isinstance(sub, str)
        or not sub.strip()
        or len(sub) > 255
        or not isinstance(email, str)
        or len(email) > 254
        or not email.isascii()
        or not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", email)
        or claims.get("email_verified") is not True
    ):
        raise AppError(401, "invalid_google_token", "No pudimos verificar tu cuenta de Google.")
    name = claims.get("given_name")
    display_name = " ".join(name.split())[:40].strip() if isinstance(name, str) else None
    return GoogleIdentity(sub=sub, email=email.lower(), display_name=display_name or None)
