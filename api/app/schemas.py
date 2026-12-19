from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, EmailStr, Field

RequestStatus = Literal["open", "accepted", "added", "declined"]
# The app's language; mails go out in it. Anything else is a 422.
AppLang = Literal["te", "en"]


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: int
    name: str
    email: str
    is_admin: bool
    created_at: datetime


class AccountOut(UserOut):
    """/auth/me: UserOut plus identity state (additive keys; old clients ignore them)."""

    email_verified: bool
    approved: bool
    admin_2fa: bool
    lang: AppLang | None = None  # null = never reported: mails are bilingual


# Opt-in marker for clients that understand refresh tokens. Anything else (or
# nothing — the installed v1.8.9 app) gets today's 7-day token and nothing more.
def _client():
    return Field(default=None, max_length=20)


def _device():
    return Field(default=None, max_length=100)


def _turnstile():
    return Field(default=None, alias="cf-turnstile-response", max_length=2048)


class RegisterIn(BaseModel):
    model_config = ConfigDict(populate_by_name=True)
    name: str = Field(min_length=1, max_length=120)
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    client: str | None = _client()
    device_name: str | None = _device()
    turnstile: str | None = _turnstile()
    lang: AppLang | None = None


class LoginIn(BaseModel):
    email: EmailStr
    # No minimum here: accounts created before the length rule must still sign in.
    password: str = Field(max_length=256)
    client: str | None = _client()
    device_name: str | None = _device()
    # Optional everywhere: old clients never send it. Sent = stored (self-heals).
    lang: AppLang | None = None


class AuthResponse(BaseModel):
    access_token: str
    user: UserOut
    # Only for app2 clients; routes drop None fields so old clients see no new keys.
    refresh_token: str | None = None
    expires_in: int | None = None


class UpgradeIn(BaseModel):
    device_name: str | None = _device()
    lang: AppLang | None = None


class LangIn(BaseModel):
    lang: AppLang


class RefreshIn(BaseModel):
    refresh_token: str = Field(min_length=10, max_length=200)


class TokenPair(BaseModel):
    access_token: str
    refresh_token: str
    expires_in: int
    token_type: str = "bearer"


class EmailIn(BaseModel):
    email: EmailStr


class VerifyConfirmIn(BaseModel):
    email: EmailStr
    code: str = Field(min_length=1, max_length=12)


class ResetRequestIn(BaseModel):
    model_config = ConfigDict(populate_by_name=True)
    email: EmailStr
    turnstile: str | None = _turnstile()


class ResetConfirmIn(BaseModel):
    token: str = Field(min_length=10, max_length=200)
    # Length is checked by app.passwords so the error is a readable sentence.
    new_password: str = Field(max_length=256)


class PasswordChangeIn(BaseModel):
    current: str = Field(max_length=256)
    new: str = Field(max_length=256)


class EmailChangeIn(BaseModel):
    password: str = Field(max_length=256)
    new_email: EmailStr


class SessionOut(BaseModel):
    id: str
    device_name: str
    created_at: datetime
    last_used_at: datetime
    current: bool


SignupMode = Literal["open", "approval", "closed"]


class SignupSettingIn(BaseModel):
    mode: SignupMode


class OtpIn(BaseModel):
    code: str = Field(min_length=6, max_length=8)


class BookOut(BaseModel):
    """A kanda / parva inside a series."""

    id: int
    series_id: int
    title: str
    sort_order: int
    item_count: int = 0
    duration_s: float = 0.0
    cover_url: str | None = None


class SeriesOut(BaseModel):
    id: int
    title: str
    speaker: str
    category: str
    description: str | None = None
    sort_order: int
    item_count: int
    duration_s: float = 0.0
    cover_url: str | None = None
    book_count: int = 0


class SeriesDetail(BaseModel):
    series: SeriesOut
    # Books, in recitation order. `items` stays — flattened across every book — so
    # clients that predate books keep rendering the whole epic.
    books: list[BookOut] = []
    items: list["ItemOut"]


class BookDetail(BaseModel):
    book: BookOut
    items: list["ItemOut"]


class ItemOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: int
    series_id: int
    title: str
    index_no: int
    duration_s: float
    size_bytes: int
    book_id: int | None = None
    book_title: str | None = None


class ProgressIn(BaseModel):
    position_s: float = Field(ge=0)
    # The client may assert completion; the server also derives it from the
    # position, so a client that never sends this still records finished chapters.
    finished: bool = False
    # Set only for a deliberate seek backwards. Without it, a writer holding a
    # stale position (an old browser tab, a second device, a restored queue)
    # cannot overwrite real listening with an older number.
    rewind: bool = False


class ProgressOut(BaseModel):
    item_id: int
    position_s: float
    finished: bool = False
    updated_at: datetime
    item: ItemOut
    series_title: str
    # True when this row is not a resume point but the chapter *after* the one
    # just finished — "Bala Kanda 6 · Up next", playing from the start.
    up_next: bool = False


class RequestIn(BaseModel):
    title: str = Field(min_length=1, max_length=300)
    notes: str | None = Field(default=None, max_length=4000)


class RequestStatusIn(BaseModel):
    status: RequestStatus
    resolved_item_id: int | None = None


class RequestOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: int
    title: str
    notes: str
    status: str
    resolved_item_id: int | None = None
    created_at: datetime


SeriesDetail.model_rebuild()
