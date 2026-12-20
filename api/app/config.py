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
    rl_refresh_ip: int = 60
    rl_refresh_ip_window_s: int = 60
    # One-time legacy -> app2 swap at the first launch of v1.9.0: a family behind one
    # NAT is a handful of phones, so these are generous for people, tight for scripts.
    rl_upgrade_ip: int = 20
    rl_upgrade_user: int = 5
    rl_upgrade_window_s: int = 60 * 60
    rl_verify_request_ip: int = 10
    rl_verify_request_email: int = 5
    rl_verify_request_window_s: int = 60 * 60
    rl_verify_confirm_ip: int = 20
    rl_verify_confirm_window_s: int = 10 * 60
    rl_reset_request_ip: int = 5
    rl_reset_request_email: int = 3
    rl_reset_request_window_s: int = 60 * 60
    rl_reset_confirm_ip: int = 10
    rl_reset_confirm_window_s: int = 60 * 60
    # Password / email change, per account: a stolen access token alone must not
    # become an unlimited oracle for the current password.
    rl_account_user: int = 10
    rl_account_user_window_s: int = 60 * 60
    # PATCH /auth/me (app language), per account, same window. Own bucket so
    # flipping the language never eats the password/email-change budget.
    rl_lang_user: int = 30
    rl_page_ip: int = 60
    rl_page_ip_window_s: int = 60
    rl_admin_otp_fail: int = 5
    rl_admin_otp_fail_window_s: int = 5 * 60

    # ---- identity (DESIGN §18.3) ------------------------------------------------
    # Public origin used in mailed links. Never derived from the Host header (that
    # is how reset links get poisoned).
    public_base_url: str = ""
    # Keys every stored token/code HMAC. Empty = derived from JWT_SECRET.
    token_hash_key: str = ""
    # Mail: console (logs a redacted line, keeps an in-memory outbox) or resend.
    mail_backend: str = "console"
    resend_api_key: str = ""
    mail_from: str = ""
    # Off by default so nobody is locked out at deploy; existing users are verified
    # by the migration anyway.
    require_email_verification: bool = False
    verify_code_ttl_minutes: int = 10
    verify_code_max_attempts: int = 5
    hibp_enabled: bool = True
    hibp_timeout_s: float = 2.0
    # Opt-in clients ("client": "app2" / X-Client: app2) get short access tokens
    # plus a rotating refresh token. Old clients keep JWT_EXPIRE_MINUTES.
    access_token_minutes: int = 15
    refresh_token_days: int = 90
    reset_token_minutes: int = 60
    # App Links: /.well-known/assetlinks.json (empty fingerprint list -> 404).
    android_package: str = "com.jkpadarthi.sravanam"
    android_cert_sha256: str = ""  # comma-separated "AA:BB:..." fingerprints
    # Cloudflare Turnstile on register / reset request; unset = not checked.
    turnstile_secret: str = ""
    # Admin hardening.
    admin_tunnel_block: bool = False
    admin_require_2fa: bool = False
    admin_stepup_minutes: int = 10
    # Swagger / ReDoc / openapi.json.
    enable_docs: bool = False

    @field_validator("mail_backend")
    @classmethod
    def _known_backend(cls, v: str) -> str:
        if v not in ("console", "resend"):
            raise ValueError("MAIL_BACKEND must be console or resend")
        return v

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
