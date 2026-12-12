from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, EmailStr, Field

RequestStatus = Literal["open", "accepted", "added", "declined"]


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: int
    name: str
    email: str
    is_admin: bool
    created_at: datetime


class RegisterIn(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    email: EmailStr
    password: str = Field(min_length=8, max_length=256)


class LoginIn(BaseModel):
    email: EmailStr
    # No minimum here: accounts created before the length rule must still sign in.
    password: str = Field(max_length=256)


class AuthResponse(BaseModel):
    access_token: str
    user: UserOut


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
