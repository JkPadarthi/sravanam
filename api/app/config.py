from pydantic import field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    app_name: str = "Sravanam"
    database_url: str = "postgresql+psycopg://sravanam:CHANGE@db:5432/sravanam"
    jwt_secret: str = ""
    jwt_algorithm: str = "HS256"
    jwt_expire_minutes: int = 60 * 24 * 7
    # Signed media URLs (used by <audio>, which cannot send an Authorization header).
    media_url_ttl_minutes: int = 60 * 6
    media_root: str = "/media"
    web_root: str = "web"
    # The published Android APK and its apk.json (read-only host mount).
    apk_dir: str = "/data/apk"
    # Resized cover art is cached here (the media mount is read-only).
    cache_dir: str = "/tmp/sravanam-cache"
    cover_px: int = 800
    # The web client is served from the same origin, so no CORS is needed by default.
    # Set e.g. CORS_ORIGINS='["https://example.org"]' only for a separately hosted client.
    cors_origins: list[str] = []

    # The reverse proxy in front of the API (cloudflared on the host, reaching the
    # container through the docker bridge). Only a request whose *socket peer* is in
    # one of these networks may tell us the client IP (CF-Connecting-IP) or the
    # scheme (X-Forwarded-Proto); anyone else is taken at their socket address.
    # JSON list in the env, e.g. TRUSTED_PROXIES='["172.18.0.1/32"]'.
    trusted_proxies: list[str] = ["127.0.0.1/32", "::1/128", "172.16.0.0/12"]
    # Sent only on responses that went out over TLS (directly or via a trusted proxy).
    hsts_max_age: int = 60 * 60 * 24 * 365

    # Rate limits: fixed windows counted in Postgres, so both uvicorn workers share
    # them. `attempts / window seconds`.
    rate_limit_enabled: bool = True
    rl_login_ip_email: int = 5
    rl_login_ip_email_window_s: int = 60
    rl_login_ip: int = 20
    rl_login_ip_window_s: int = 60
    rl_register_ip: int = 3
    rl_register_ip_window_s: int = 60 * 60

    @field_validator("jwt_algorithm")
    @classmethod
    def _hmac_alg_only(cls, v: str) -> str:
        # The secret is a shared HMAC key; "none" or an asymmetric alg here would be
        # a misconfiguration, never a feature.
        if v not in ("HS256", "HS384", "HS512"):
            raise ValueError("JWT_ALGORITHM must be one of HS256, HS384, HS512")
        return v

    @field_validator("jwt_secret")
    @classmethod
    def _secret_must_be_real(cls, v: str) -> str:
        if not v or v.startswith("CHANGE_ME") or len(v) < 16:
            raise ValueError(
                "JWT_SECRET is missing or a placeholder — set a real secret in .env "
                "(e.g. `openssl rand -hex 48`)"
            )
        return v


settings = Settings()
