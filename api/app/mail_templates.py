"""Plain Telugu-first, English-second mails. Each returns (subject, text, html).

No codes in subjects (subjects end up in notification previews and logs)."""

from html import escape

_FOOT_TE = "— శ్రవణం"
_FOOT_EN = "— Sravanam"


def _p(paragraphs: list[str], highlight: str | None = None, link: str | None = None) -> str:
    body = "".join(f"<p>{escape(p)}</p>" for p in paragraphs)
    if highlight:
        body += (f'<p style="font-size:28px;letter-spacing:6px;font-weight:bold">'
                 f"{escape(highlight)}</p>")
    if link:
        body += f'<p><a href="{escape(link, quote=True)}">{escape(link)}</a></p>'
    return body


def _doc(*parts: str) -> str:
    return ('<!doctype html><html><body style="font-family:sans-serif;line-height:1.6">'
            + '<hr style="border:0;border-top:1px solid #ccc">'.join(parts) + "</body></html>")


def verify_code(name: str, code: str, minutes: int) -> tuple[str, str, str]:
    te = [f"నమస్కారం {name},", "మీ శ్రవణం ధృవీకరణ కోడ్ ఇది:",
          f"ఈ కోడ్ {minutes} నిమిషాలు మాత్రమే పనిచేస్తుంది. మీరు అడగకపోతే ఈ మెయిల్‌ను పట్టించుకోకండి."]
    en = [f"Hello {name},", "Your Sravanam verification code is:",
          f"It works for {minutes} minutes. If you did not ask for it, ignore this mail."]
    text = "\n".join(te[:2] + [code] + te[2:] + [_FOOT_TE, "", *en[:2], code, *en[2:], _FOOT_EN])
    html = _doc(_p(te[:2], code) + _p(te[2:] + [_FOOT_TE]), _p(en[:2], code) + _p(en[2:] + [_FOOT_EN]))
    return "శ్రవణం ధృవీకరణ కోడ్ · Sravanam verification code", text, html


def reset_link(name: str, url: str, minutes: int) -> tuple[str, str, str]:
    te = [f"నమస్కారం {name},",
          f"పాస్‌వర్డ్ మార్చుకోవడానికి ఈ లింక్ నొక్కండి. ఇది {minutes} నిమిషాలు, ఒక్కసారి మాత్రమే పనిచేస్తుంది:"]
    te2 = ["మీరు అడగకపోతే ఏమీ చేయనవసరం లేదు — మీ పాస్‌వర్డ్ మారదు.", _FOOT_TE]
    en = [f"Hello {name},", f"Tap this link to choose a new password. It works once, for {minutes} minutes:"]
    en2 = ["If you did not ask for this, do nothing — your password stays the same.", _FOOT_EN]
    text = "\n".join([*te, url, *te2, "", *en, url, *en2])
    html = _doc(_p(te, link=url) + _p(te2), _p(en, link=url) + _p(en2))
    return "శ్రవణం పాస్‌వర్డ్ మార్పు · Reset your Sravanam password", text, html


def new_device(name: str, device: str) -> tuple[str, str, str]:
    te = [f"నమస్కారం {name},", f"మీ శ్రవణం ఖాతాలో కొత్త ఫోన్‌లో సైన్-ఇన్ అయింది: {device}",
          "ఇది మీరు కాకపోతే, యాప్‌లో వెంటనే పాస్‌వర్డ్ మార్చి 'అన్ని ఫోన్‌ల నుండి సైన్ అవుట్' నొక్కండి.", _FOOT_TE]
    en = [f"Hello {name},", f"Your Sravanam account was just signed in on a new device: {device}",
          "If this was not you, change your password in the app and choose 'Sign out everywhere'.", _FOOT_EN]
    return ("శ్రవణం: కొత్త ఫోన్‌లో సైన్-ఇన్ · New sign-in to Sravanam",
            "\n".join(te + [""] + en), _doc(_p(te), _p(en)))


def email_changed(name: str, new_email_redacted: str) -> tuple[str, str, str]:
    te = [f"నమస్కారం {name},", f"మీ శ్రవణం ఖాతా ఇమెయిల్ {new_email_redacted} కి మార్చబడింది.",
          "ఇది మీరు చేయకపోతే, వెంటనే బన్నీకి చెప్పండి.", _FOOT_TE]
    en = [f"Hello {name},", f"The email on your Sravanam account was changed to {new_email_redacted}.",
          "If you did not do this, tell Bunny straight away.", _FOOT_EN]
    return ("శ్రవణం ఇమెయిల్ మార్పు · Your Sravanam email was changed",
            "\n".join(te + [""] + en), _doc(_p(te), _p(en)))
