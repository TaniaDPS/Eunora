"""Send authentication messages using the dedicated Gmail OAuth client over HTTPS."""

import base64
import json
from email.headerregistry import Address
from email.message import EmailMessage
from urllib.error import URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

from app.core.config import settings
from app.core.errors import AppError


def send_code(email: str, code: str, purpose: str) -> None:
    verification = purpose == "verify_email"
    message = EmailMessage()
    message["From"] = Address(display_name="Eunora", addr_spec=settings.gmail_sender_email)
    message["To"] = Address(addr_spec=email)
    message["Subject"] = (
        "Eunora - Verifica tu correo" if verification else "Eunora - Recupera tu contraseña"
    )
    action = "verificar tu correo" if verification else "restablecer tu contraseña"
    message.set_content(
        f"Hola:\n\nUtiliza este código para {action} en Eunora:\n\n{code}\n\n"
        "El código vence en 10 minutos. No lo compartas con nadie.\n"
        "Si no solicitaste este mensaje, puedes ignorarlo.\n\nEquipo Eunora"
    )
    try:
        token_request = Request(
            "https://oauth2.googleapis.com/token",
            data=urlencode(
                {
                    "client_id": settings.gmail_client_id,
                    "client_secret": settings.gmail_client_secret.get_secret_value(),
                    "refresh_token": settings.gmail_refresh_token.get_secret_value(),
                    "grant_type": "refresh_token",
                }
            ).encode(),
            headers={"Content-Type": "application/x-www-form-urlencoded"},
            method="POST",
        )
        with urlopen(token_request, timeout=10) as response:
            token = json.loads(response.read())["access_token"]
        if not isinstance(token, str) or not token:
            raise ValueError("Missing access token")
        send_request = Request(
            "https://gmail.googleapis.com/gmail/v1/users/me/messages/send",
            data=json.dumps(
                {"raw": base64.urlsafe_b64encode(message.as_bytes()).decode("ascii")}
            ).encode(),
            headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
            method="POST",
        )
        with urlopen(send_request, timeout=10):
            pass
    except (URLError, OSError, ValueError, KeyError, TypeError):
        # Never log provider bodies, tokens, addresses or message contents.
        raise AppError(
            503, "email_unavailable", "No pudimos enviar el correo. Inténtalo más tarde."
        ) from None
