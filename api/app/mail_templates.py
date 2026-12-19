"""Transactional mails. Each builder returns (subject, text, html).

Design rules (DESIGN §18.5, "looks like it came from a company"):
- Telugu first, English second, same content in both.
- Brand: deep green header (#0E1715), saffron accent (#E8A228), cream card (#FFFDF8)
  - the same palette as the site, so the mail and the app feel like one product.
- Table layout + inline styles only: Gmail, Outlook and phone clients strip <style>
  and ignore flexbox/grid.
- No codes or links in subjects (subjects land in notification previews and logs);
  a hidden preheader gives the inbox a calm one-line summary instead.
- Every user-supplied value is escaped. Links are built by the caller from
  PUBLIC_BASE_URL, never from the request.
"""

from html import escape

SITE = "https://sravanam.98487840.xyz"
LOGO = f"{SITE}/icon-192.png"

_GREEN = "#0E1715"
_SAFFRON = "#E8A228"
_SAFFRON_TEXT = "#9A5B00"
_SAFFRON_SOFT = "#FBF1DE"
_CREAM = "#F4EFE4"
_CARD = "#FFFDF8"
_INK = "#1B1A16"
_MUTED = "#6B675E"
_RULE = "#E7E0D2"
_FONT = ("'Noto Sans Telugu','Noto Sans',-apple-system,BlinkMacSystemFont,"
         "'Segoe UI',Roboto,Helvetica,Arial,sans-serif")

_SIGN_TE = "శ్రవణం బృందం"
_SIGN_EN = "The Sravanam team"
_AUTO_EN = "This is an automated message about your Sravanam account. Please don't reply to it."
_AUTO_TE = "ఇది మీ శ్రవణం ఖాతా గురించి స్వయంచాలకంగా పంపిన సందేశం. దయచేసి దీనికి జవాబు ఇవ్వకండి."


# ----------------------------------------------------------------- building blocks

def _para(text: str, *, size: int = 16, color: str = _INK, bold: bool = False, mb: int = 14) -> str:
    weight = "700" if bold else "400"
    return (f'<p style="margin:0 0 {mb}px 0;font-family:{_FONT};font-size:{size}px;'
            f'line-height:1.6;color:{color};font-weight:{weight}">{escape(text)}</p>')


def _code_box(code: str) -> str:
    return (f'<table role="presentation" cellpadding="0" cellspacing="0" border="0" '
            f'style="margin:6px 0 18px 0"><tr><td style="background:{_SAFFRON_SOFT};'
            f'border:1px solid {_SAFFRON};border-radius:12px;padding:14px 26px;'
            f"font-family:'SFMono-Regular',Menlo,Consolas,'Courier New',monospace;"
            f'font-size:32px;font-weight:700;letter-spacing:10px;color:{_INK}">'
            f"{escape(code)}</td></tr></table>")


def _button(label: str, url: str) -> str:
    u = escape(url, quote=True)
    return (f'<table role="presentation" cellpadding="0" cellspacing="0" border="0" '
            f'style="margin:6px 0 18px 0"><tr><td align="center" bgcolor="{_SAFFRON}" '
            f'style="border-radius:10px"><a href="{u}" target="_blank" '
            f'style="display:inline-block;padding:14px 28px;font-family:{_FONT};'
            f'font-size:16px;font-weight:700;color:{_INK};text-decoration:none;'
            f'border-radius:10px">{escape(label)}</a></td></tr></table>')


def _fallback_link(lead: str, url: str) -> str:
    u = escape(url, quote=True)
    return (f'<p style="margin:0 0 14px 0;font-family:{_FONT};font-size:13px;line-height:1.5;'
            f'color:{_MUTED}">{escape(lead)}<br><a href="{u}" style="color:{_SAFFRON_TEXT};'
            f'word-break:break-all">{escape(url)}</a></p>')


def _note(text: str) -> str:
    """A quiet boxed line for the 'if this was not you' guidance."""
    return (f'<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" '
            f'style="margin:4px 0 16px 0"><tr><td style="background:#F6F3EC;border-left:3px solid '
            f'{_SAFFRON};border-radius:6px;padding:12px 14px;font-family:{_FONT};font-size:14px;'
            f'line-height:1.55;color:{_INK}">{escape(text)}</td></tr></table>')


def _lang_divider() -> str:
    return (f'<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" '
            f'style="margin:22px 0 18px 0"><tr><td style="border-top:1px solid {_RULE};'
            f'font-size:0;line-height:0">&nbsp;</td></tr><tr><td style="padding-top:10px;'
            f'font-family:{_FONT};font-size:11px;letter-spacing:2px;text-transform:uppercase;'
            f'color:{_MUTED}">English</td></tr></table>')


def _doc(preheader: str, title_te: str, te_html: str, en_html: str) -> str:
    """The shared shell: preheader, branded header, card, footer."""
    return f"""<!doctype html>
<html lang="te"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light only"><meta name="supported-color-schemes" content="light">
<title>{escape(title_te)}</title></head>
<body style="margin:0;padding:0;background:{_CREAM}">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;color:{_CREAM}">{escape(preheader)}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background:{_CREAM}">
<tr><td align="center" style="padding:28px 12px">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"
         style="max-width:560px;background:{_CARD};border-radius:16px;overflow:hidden;border:1px solid {_RULE}">
    <tr><td style="background:{_GREEN};padding:20px 28px">
      <table role="presentation" cellpadding="0" cellspacing="0" border="0"><tr>
        <td style="vertical-align:middle;padding-right:12px">
          <img src="{LOGO}" width="40" height="40" alt="" style="display:block;border:0;border-radius:10px"></td>
        <td style="vertical-align:middle;font-family:{_FONT};color:#F4EFE4">
          <div style="font-size:20px;font-weight:700;line-height:1.2">శ్రవణం</div>
          <div style="font-size:12px;letter-spacing:2px;text-transform:uppercase;color:{_SAFFRON}">Sravanam</div></td>
      </tr></table>
    </td></tr>
    <tr><td style="height:4px;background:{_SAFFRON};font-size:0;line-height:0">&nbsp;</td></tr>
    <tr><td style="padding:30px 28px 10px 28px">
      {te_html}
      {_lang_divider()}
      {en_html}
    </td></tr>
    <tr><td style="padding:6px 28px 26px 28px">
      <p style="margin:0;font-family:{_FONT};font-size:15px;line-height:1.6;color:{_INK}">
        {escape(_SIGN_TE)} · {escape(_SIGN_EN)}</p>
    </td></tr>
  </table>
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:560px">
    <tr><td style="padding:18px 28px 0 28px;font-family:{_FONT};font-size:12px;line-height:1.6;color:{_MUTED};text-align:center">
      {escape(_AUTO_TE)}<br>{escape(_AUTO_EN)}<br><br>
      <a href="{SITE}" style="color:{_SAFFRON_TEXT};text-decoration:none;font-weight:700">శ్రవణం · Sravanam</a>
      &nbsp;·&nbsp; Telugu pravachanams, free and ad-free
    </td></tr>
  </table>
</td></tr></table>
</body></html>"""


def _text(te: list[str], en: list[str]) -> str:
    """Plain-text part: same content, same order, no markup."""
    return "\n".join([*te, "", f"— {_SIGN_TE}", "", "----- English -----", "", *en, "",
                      f"— {_SIGN_EN}", "", _AUTO_EN, SITE])


# ----------------------------------------------------------------- the four mails

def verify_code(name: str, code: str, minutes: int) -> tuple[str, str, str]:
    te_html = (_para(f"నమస్కారం {name} గారు,", bold=True)
               + _para("మీ ఇమెయిల్‌ను ధృవీకరించడానికి ఈ కోడ్‌ను శ్రవణం యాప్‌లో నమోదు చేయండి:")
               + _code_box(code)
               + _para(f"ఈ కోడ్ {minutes} నిమిషాలు మాత్రమే పనిచేస్తుంది.", size=14, color=_MUTED)
               + _note("ఈ కోడ్‌ను ఎవరికీ చెప్పకండి — శ్రవణం బృందం కూడా ఎప్పుడూ అడగదు. "
                       "మీరు అడగకపోతే, ఈ మెయిల్‌ను పట్టించుకోనవసరం లేదు."))
    en_html = (_para(f"Hello {name},", bold=True)
               + _para("Enter this code in the Sravanam app to verify your email address:")
               + _code_box(code)
               + _para(f"The code expires in {minutes} minutes.", size=14, color=_MUTED)
               + _note("Never share this code with anyone — the Sravanam team will never ask for it. "
                       "If you didn't request it, you can safely ignore this email."))
    text = _text(
        [f"నమస్కారం {name} గారు,", "మీ ఇమెయిల్‌ను ధృవీకరించడానికి ఈ కోడ్‌ను శ్రవణం యాప్‌లో నమోదు చేయండి:",
         "", f"    {code}", "", f"ఈ కోడ్ {minutes} నిమిషాలు మాత్రమే పనిచేస్తుంది.",
         "ఈ కోడ్‌ను ఎవరికీ చెప్పకండి. మీరు అడగకపోతే, ఈ మెయిల్‌ను పట్టించుకోనవసరం లేదు."],
        [f"Hello {name},", "Enter this code in the Sravanam app to verify your email address:",
         "", f"    {code}", "", f"The code expires in {minutes} minutes.",
         "Never share this code with anyone. If you didn't request it, you can safely ignore this email."])
    html = _doc("మీ ధృవీకరణ కోడ్ · Your verification code", "శ్రవణం ధృవీకరణ కోడ్", te_html, en_html)
    return "మీ శ్రవణం ధృవీకరణ కోడ్ · Your Sravanam verification code", text, html


def reset_link(name: str, url: str, minutes: int) -> tuple[str, str, str]:
    te_html = (_para(f"నమస్కారం {name} గారు,", bold=True)
               + _para("మీ శ్రవణం ఖాతాకు పాస్‌వర్డ్ మార్చమని అభ్యర్థన వచ్చింది. "
                       "కొత్త పాస్‌వర్డ్ ఎంచుకోవడానికి కింది బటన్ నొక్కండి:")
               + _button("కొత్త పాస్‌వర్డ్ ఎంచుకోండి", url)
               + _para(f"ఈ లింక్ {minutes} నిమిషాలు, ఒక్కసారి మాత్రమే పనిచేస్తుంది. "
                       "పాస్‌వర్డ్ మార్చగానే, మిగతా అన్ని ఫోన్‌ల నుండి సైన్ అవుట్ అవుతుంది.",
                       size=14, color=_MUTED)
               + _note("మీరు అడగకపోతే, ఏమీ చేయనవసరం లేదు — మీ పాస్‌వర్డ్ మారదు."))
    en_html = (_para(f"Hello {name},", bold=True)
               + _para("We received a request to reset the password for your Sravanam account. "
                       "Tap the button below to choose a new one:")
               + _button("Choose a new password", url)
               + _para(f"This link works once and expires in {minutes} minutes. Once you change "
                       "your password, every other phone is signed out.", size=14, color=_MUTED)
               + _note("If you didn't ask for this, no action is needed — your password stays the same.")
               + _fallback_link("Button not working? Copy this link into your browser:", url))
    text = _text(
        [f"నమస్కారం {name} గారు,", "కొత్త పాస్‌వర్డ్ ఎంచుకోవడానికి ఈ లింక్ తెరవండి:", "", url, "",
         f"ఈ లింక్ {minutes} నిమిషాలు, ఒక్కసారి మాత్రమే పనిచేస్తుంది.",
         "మీరు అడగకపోతే, ఏమీ చేయనవసరం లేదు — మీ పాస్‌వర్డ్ మారదు."],
        [f"Hello {name},", "Open this link to choose a new password:", "", url, "",
         f"This link works once and expires in {minutes} minutes.",
         "If you didn't ask for this, no action is needed — your password stays the same."])
    html = _doc("పాస్‌వర్డ్ మార్చుకోండి · Reset your password", "శ్రవణం పాస్‌వర్డ్ మార్పు", te_html, en_html)
    return "మీ శ్రవణం పాస్‌వర్డ్ మార్చుకోండి · Reset your Sravanam password", text, html


def new_device(name: str, device: str) -> tuple[str, str, str]:
    te_html = (_para(f"నమస్కారం {name} గారు,", bold=True)
               + _para("మీ శ్రవణం ఖాతాలో ఒక కొత్త ఫోన్ నుండి సైన్-ఇన్ జరిగింది:")
               + _para(device, size=18, bold=True)
               + _para("ఇది మీరే అయితే, ఏమీ చేయనవసరం లేదు.", size=14, color=_MUTED)
               + _note("ఇది మీరు కాకపోతే: యాప్‌లో సెట్టింగ్‌లు → ఖాతా తెరిచి, పాస్‌వర్డ్ మార్చి, "
                       "'అన్ని ఫోన్‌ల నుండి సైన్ అవుట్' నొక్కండి."))
    en_html = (_para(f"Hello {name},", bold=True)
               + _para("Your Sravanam account was just signed in on a new device:")
               + _para(device, size=18, bold=True)
               + _para("If this was you, there's nothing else to do.", size=14, color=_MUTED)
               + _note("If this wasn't you: open Settings → Account in the app, change your password, "
                       "then tap 'Sign out on all phones'."))
    text = _text(
        [f"నమస్కారం {name} గారు,", "మీ శ్రవణం ఖాతాలో ఒక కొత్త ఫోన్ నుండి సైన్-ఇన్ జరిగింది:", device,
         "ఇది మీరు కాకపోతే: సెట్టింగ్‌లు → ఖాతా → పాస్‌వర్డ్ మార్చి, 'అన్ని ఫోన్‌ల నుండి సైన్ అవుట్' నొక్కండి."],
        [f"Hello {name},", "Your Sravanam account was just signed in on a new device:", device,
         "If this wasn't you: Settings → Account → change your password, then 'Sign out on all phones'."])
    html = _doc("కొత్త ఫోన్‌లో సైన్-ఇన్ · New sign-in to your account", "కొత్త సైన్-ఇన్", te_html, en_html)
    return "శ్రవణం: కొత్త ఫోన్‌లో సైన్-ఇన్ · New sign-in to your Sravanam account", text, html


def email_changed(name: str, new_email_redacted: str) -> tuple[str, str, str]:
    te_html = (_para(f"నమస్కారం {name} గారు,", bold=True)
               + _para("మీ శ్రవణం ఖాతా ఇమెయిల్ చిరునామా మార్చబడింది. కొత్త చిరునామా:")
               + _para(new_email_redacted, size=18, bold=True)
               + _para("ఇకపై మీ ఖాతా సందేశాలు కొత్త చిరునామాకు వెళ్తాయి.", size=14, color=_MUTED)
               + _note("ఈ మార్పు మీరు చేయకపోతే: శ్రవణం యాప్‌లో సైన్-ఇన్ పేజీలో "
                       "'పాస్‌వర్డ్ మర్చిపోయారా?' నొక్కి వెంటనే మీ ఖాతాను కాపాడుకోండి."))
    en_html = (_para(f"Hello {name},", bold=True)
               + _para("The email address on your Sravanam account was changed. The new address is:")
               + _para(new_email_redacted, size=18, bold=True)
               + _para("Account messages will go to the new address from now on.", size=14, color=_MUTED)
               + _note("If you didn't make this change, secure your account right away: open the Sravanam "
                       "app and tap 'Forgot password?' on the sign-in screen."))
    text = _text(
        [f"నమస్కారం {name} గారు,", "మీ శ్రవణం ఖాతా ఇమెయిల్ చిరునామా మార్చబడింది. కొత్త చిరునామా:",
         new_email_redacted, "ఈ మార్పు మీరు చేయకపోతే, యాప్‌లో 'పాస్‌వర్డ్ మర్చిపోయారా?' నొక్కండి."],
        [f"Hello {name},", "The email address on your Sravanam account was changed. The new address is:",
         new_email_redacted, "If you didn't make this change, tap 'Forgot password?' in the app right away."])
    html = _doc("ఖాతా ఇమెయిల్ మార్పు · Your account email was changed", "ఇమెయిల్ మార్పు", te_html, en_html)
    return "మీ శ్రవణం ఇమెయిల్ మార్చబడింది · Your Sravanam email was changed", text, html
