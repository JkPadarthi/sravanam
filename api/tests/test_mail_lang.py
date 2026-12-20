"""Mails in the app's language: "te" Telugu only, "en" English only, unknown
(None: old app versions, web sign-ups) the bilingual mail, unchanged."""

import re
from html import escape

import pytest

from app import mail_templates as mt
from app import mailer, models
from conftest import PASSWORD, bearer

TELUGU = re.compile(r"[ఀ-౿]")
# Three Latin words in a row in what a reader sees = an English sentence.
ENGLISH_RUN = re.compile(r"[A-Za-z']{2,}[ ,.:]+[A-Za-z']{2,}[ ,.:]+[A-Za-z']{2,}")

URL = "https://sravanam.test/reset#token=abc&x=<1>"
BUILDERS = {
    "verify_code": lambda lang: mt.verify_code("Asha <b>", "123456", 15, lang),
    "reset_link": lambda lang: mt.reset_link("Asha <b>", URL, 30, lang),
    "new_device": lambda lang: mt.new_device("Asha <b>", 'Pixel "7" <x>', lang),
    "email_changed": lambda lang: mt.email_changed("Asha <b>", "a***@example.org", lang),
}


def _visible(html: str) -> str:
    """What a reader sees: no tags, no attribute values, no entities."""
    return re.sub(r"&[a-z#0-9]+;", " ", re.sub(r"<[^>]+>", " ", html))


@pytest.mark.parametrize("name", BUILDERS)
def test_telugu_mail_is_telugu_only(name):
    subject, text, html = BUILDERS[name]("te")
    assert '<html lang="te">' in html
    for part in (subject, text, _visible(html)):
        assert TELUGU.search(part)
        assert not ENGLISH_RUN.search(part), ENGLISH_RUN.search(part).group(0)
    assert "English" not in html and "English" not in text
    assert "శ్రవణం బృందం" in html and "The Sravanam team" not in html
    assert escape(mt._AUTO_TE) in html and escape(mt._AUTO_EN) not in html


@pytest.mark.parametrize("name", BUILDERS)
def test_english_mail_has_no_telugu_letters(name):
    subject, text, html = BUILDERS[name]("en")
    assert '<html lang="en">' in html
    for part in (subject, text, html):
        assert not TELUGU.search(part), TELUGU.search(part)
    assert "Hello Asha" in text and "The Sravanam team" in html
    assert escape(mt._AUTO_EN) in html and "----- English -----" not in text


@pytest.mark.parametrize("name", BUILDERS)
@pytest.mark.parametrize("lang", [None, "xx", ""])
def test_unknown_language_is_bilingual(name, lang):
    subject, text, html = BUILDERS[name](lang)
    assert " · " in subject
    for part in (subject, text, html):
        assert TELUGU.search(part) and re.search(r"[A-Za-z]{4,} [A-Za-z]{3,}", part)
    assert "----- English -----" in text and ">English</td>" in html
    assert escape(mt._AUTO_TE) in html and escape(mt._AUTO_EN) in html


@pytest.mark.parametrize("name", BUILDERS)
@pytest.mark.parametrize("lang", ["te", "en", None])
def test_every_language_escapes_and_keeps_secrets_out_of_subjects(name, lang):
    subject, text, html = BUILDERS[name](lang)
    assert "<b>" not in html and "&lt;b&gt;" in html
    assert "<x>" not in html and "<1>" not in html
    assert "123456" not in subject and "http" not in subject and "token" not in subject
    if name == "verify_code":
        assert "123456" in html and "123456" in text
    if name == "reset_link":
        assert "&amp;x=&lt;1&gt;" in html and URL in text
        # A button per language half, plus one copy-paste fallback link.
        assert html.count('href="https://sravanam.test/reset') == (3 if lang is None else 2)


# ---- the API ----------------------------------------------------------------------

def _mails_to(addr):
    return [m for m in mailer.OUTBOX if m["to"] == addr]


def _lang_of(db, uid):
    db.expire_all()
    return db.get(models.User, uid).lang


def _is_te_only(mail):
    return TELUGU.search(mail["subject"]) and not ENGLISH_RUN.search(mail["subject"]) \
        and "----- English -----" not in mail["text"] and "Hello" not in mail["text"]


def _is_en_only(mail):
    return not any(TELUGU.search(mail[k]) for k in ("subject", "text", "html"))


def _is_bilingual(mail):
    return " · " in mail["subject"] and "----- English -----" in mail["text"]


def test_me_shows_lang_and_patch_sets_it(client, db, alice):
    user, tok = alice
    assert client.get("/auth/me", headers=bearer(tok)).json()["lang"] is None
    r = client.patch("/auth/me", json={"lang": "te"}, headers=bearer(tok))
    assert r.status_code == 200 and r.json()["lang"] == "te"
    assert _lang_of(db, user.id) == "te"
    assert client.get("/auth/me", headers=bearer(tok)).json()["lang"] == "te"
    assert client.patch("/auth/me", json={"lang": "en"}, headers=bearer(tok)).json()["lang"] == "en"


@pytest.mark.parametrize("body", [{"lang": "hi"}, {"lang": None}, {"lang": "TE"}, {}])
def test_patch_me_rejects_bad_lang(client, db, alice, body):
    user, tok = alice
    assert client.patch("/auth/me", json=body, headers=bearer(tok)).status_code == 422
    assert _lang_of(db, user.id) is None


def test_patch_me_is_rate_limited(client, alice, monkeypatch):
    from app.config import settings
    monkeypatch.setattr(settings, "rl_lang_user", 2)
    _, tok = alice
    codes = [client.patch("/auth/me", json={"lang": "te"}, headers=bearer(tok)).status_code
             for _ in range(3)]
    assert codes == [200, 200, 429]


def test_login_with_lang_updates_it_and_without_keeps_it(client, db, alice):
    user, _ = alice
    assert client.post("/auth/login", json={"email": user.email, "password": PASSWORD,
                                            "lang": "te"}).status_code == 200
    assert _lang_of(db, user.id) == "te"
    assert client.post("/auth/login", json={"email": user.email, "password": PASSWORD}).status_code == 200
    assert _lang_of(db, user.id) == "te"  # an old client never wipes it
    r = client.post("/auth/login", json={"email": user.email, "password": PASSWORD, "lang": "en"})
    assert r.status_code == 200 and set(r.json()["user"]) == {"id", "name", "email", "is_admin", "created_at"}
    assert _lang_of(db, user.id) == "en"


def test_bad_lang_is_422_on_login_register_upgrade(client, db, alice):
    user, legacy = alice
    assert client.post("/auth/login", json={"email": user.email, "password": PASSWORD,
                                            "lang": "fr"}).status_code == 422
    assert client.post("/auth/register", json={"name": "N", "email": "n@example.org",
                                               "password": "long enough pw", "lang": "fr"}).status_code == 422
    assert client.post("/auth/upgrade", json={"lang": "fr"}, headers=bearer(legacy)).status_code == 422
    assert _lang_of(db, user.id) is None


def test_upgrade_with_lang_stores_it(client, db, alice):
    user, legacy = alice
    r = client.post("/auth/upgrade", json={"device_name": "Redmi", "lang": "te"}, headers=bearer(legacy))
    assert r.status_code == 200, r.text
    assert _lang_of(db, user.id) == "te"


def test_new_device_mail_follows_login_lang(client, alice):
    user, _ = alice
    r = client.post("/auth/login", json={"email": user.email, "password": PASSWORD, "client": "app2",
                                         "device_name": "Redmi", "lang": "te"})
    assert r.status_code == 200
    [mail] = _mails_to(user.email)
    assert _is_te_only(mail) and "Redmi" in mail["text"]


@pytest.mark.parametrize("lang,check", [("te", _is_te_only), ("en", _is_en_only)])
def test_register_code_mail_uses_body_lang(client, db, lang, check):
    r = client.post("/auth/register", json={"name": "N", "email": "n@example.org",
                                            "password": "long enough pw", "lang": lang})
    assert r.status_code == 200, r.text
    [mail] = _mails_to("n@example.org")
    assert check(mail) and re.search(r"\b\d{6}\b", mail["text"])
    assert db.query(models.User).filter_by(email="n@example.org").one().lang == lang


def test_reset_mail_for_telugu_user_is_telugu_only(client, db, alice):
    user, tok = alice
    client.patch("/auth/me", json={"lang": "te"}, headers=bearer(tok))
    assert client.post("/auth/reset/request", json={"email": user.email}).status_code == 202
    [mail] = _mails_to(user.email)
    assert _is_te_only(mail) and "#token=" in mail["text"]
    assert not ENGLISH_RUN.search(_visible(mail["html"]))


def test_verify_request_mail_for_english_user(client, db, alice):
    user, tok = alice
    db.query(models.User).filter_by(id=user.id).update({"email_verified_at": None, "lang": "en"})
    db.commit()
    assert client.post("/auth/verify/request", json={"email": user.email}).status_code == 202
    [mail] = _mails_to(user.email)
    assert _is_en_only(mail)


def test_email_change_both_mails_use_user_lang(client, alice):
    user, tok = alice
    client.patch("/auth/me", json={"lang": "en"}, headers=bearer(tok))
    r = client.post("/auth/email", json={"password": PASSWORD, "new_email": "a2@example.org"},
                    headers=bearer(tok))
    assert r.status_code == 200
    [notice] = _mails_to(user.email)
    [code] = _mails_to("a2@example.org")
    assert _is_en_only(notice) and _is_en_only(code)


def test_old_client_with_no_lang_anywhere_gets_bilingual_mail(client, db):
    r = client.post("/auth/register", json={"name": "N", "email": "n@example.org", "password": "long enough pw"})
    assert r.status_code == 200 and set(r.json()) == {"access_token", "user"}
    assert client.post("/auth/login", json={"email": "n@example.org", "password": "long enough pw"}).status_code == 200
    assert client.post("/auth/reset/request", json={"email": "n@example.org"}).status_code == 202
    code, reset = _mails_to("n@example.org")
    assert _is_bilingual(code) and _is_bilingual(reset)
    assert db.query(models.User).filter_by(email="n@example.org").one().lang is None
