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
