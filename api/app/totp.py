"""Admin TOTP (RFC 6238, 30 s steps, 6 digits). The seed is sealed at rest."""

import pyotp

from app.config import settings
from app.security import seal, unseal


def new_sealed_secret() -> tuple[str, str]:
    raw = pyotp.random_base32()
    return raw, seal(raw)


def uri(raw_secret: str, account: str) -> str:
    return pyotp.TOTP(raw_secret).provisioning_uri(name=account, issuer_name=settings.app_name)


def verify(sealed: str | None, code: str | None) -> bool:
    if not sealed or not code or not code.strip().isdigit():
        return False
    try:
        raw = unseal(sealed)
    except Exception:
        return False
    # ±1 step tolerates a phone clock that is a few seconds off.
    return pyotp.TOTP(raw).verify(code.strip(), valid_window=1)
