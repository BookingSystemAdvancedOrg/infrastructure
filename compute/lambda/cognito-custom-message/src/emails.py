"""Booqy's account emails: one layout, every message.

render(kind, language, ...) returns (subject, html). Kinds:

    invite  temporary password for a new restaurant owner or staff user
            (sv) or Booqy Console operator (en)
    reset   "forgot password" as a button to the app's reset page
    code    a plain verification code

Cognito sends HTML only (no plain-text part), caps a message at 20 000
characters and fills in {username} and {####} (the temporary password or
code). An invitation must contain both. {username} is Cognito's own user name,
which in pools that sign in with email can be a generated id, so it is hidden
and the invitation shows the address itself.

The pool templates that Cognito uses when this trigger is not attached (no
SES, e.g. dev) are the same emails written to ../templates/. After changing
anything here, run:

    python3 compute/lambda/cognito-custom-message/src/emails.py
"""

import html
import os

# Served by booqy-website; SVG is blocked by mail clients.
LOGO_URL = "https://booqy.se/assets/booqy-logo.png"

WINE = "#350001"
INK = "#1a120e"
BROWN = "#5c4f47"
MUTED = "#766a61"
PAPER = "#f1ece4"
CARD = "#fdfaf6"
LINE = "#e6ded3"

FONT = "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif"
MONO = "ui-monospace,SFMono-Regular,Menlo,Consolas,'Courier New',monospace"

# Restaurant operators get English, restaurants and their staff Swedish.
TEXTS = {
    ("invite", "sv"): {
        "subject": "Välkommen till Booqy",
        "preheader": "Ditt konto är klart. Logga in och välj ett eget lösenord.",
        "title": "Välkommen till Booqy",
        "title_name": "Välkommen, {name}",
        "lead": "Ditt konto till restaurangens adminpanel är klart.",
        "account": "E-post",
        "account_unknown": "Adressen som det här mejlet skickades till",
        "password": "Tillfälligt lösenord",
        "button": "Logga in",
        "note": "Första gången väljer du ett eget lösenord. Det tillfälliga lösenordet gäller i 7 dagar.",
    },
    ("invite", "en"): {
        "subject": "Welcome to Booqy Console",
        "preheader": "Your operator account is ready. Sign in and choose your password.",
        "title": "Welcome to Booqy Console",
        "title_name": "Welcome, {name}",
        "lead": "Your operator account is ready.",
        "account": "Email",
        "account_unknown": "The address this email was sent to",
        "password": "Temporary password",
        "button": "Sign in",
        "note": "At first sign-in you choose your own password and set up an authenticator app. "
                "The temporary password works for 3 days.",
    },
    ("reset", "sv"): {
        "subject": "Välj ett nytt lösenord",
        "preheader": "Länken fungerar en gång och i en timme.",
        "title": "Välj ett nytt lösenord",
        "lead": "Vi har fått en begäran om ett nytt lösenord för {account} i restaurangens adminpanel.",
        "account": "ditt konto",
        "button": "Välj nytt lösenord",
        "note": "Länken fungerar en gång och i en timme.",
    },
    ("reset", "en"): {
        "subject": "Choose a new Booqy Console password",
        "preheader": "The link works once and for one hour.",
        "title": "Choose a new password",
        "lead": "We received a request for a new password for {account} in Booqy Console.",
        "account": "your account",
        "button": "Choose new password",
        "note": "The link works once and for one hour. You still sign in with your authenticator code.",
    },
    ("code", "sv"): {
        "subject": "Din kod från Booqy",
        "preheader": "Skriv in koden för att fortsätta.",
        "title": "Din kod",
        "lead": "Skriv in koden för att fortsätta.",
        "note": "Dela inte koden med någon.",
    },
    ("code", "en"): {
        "subject": "Your Booqy code",
        "preheader": "Enter the code to continue.",
        "title": "Your code",
        "lead": "Enter the code to continue.",
        "note": "Do not share this code with anyone.",
    },
}

FOOTERS = {
    "sv": "Väntade du dig inte det här mejlet kan du bortse från det.",
    "en": "If you didn't expect this email, you can ignore it.",
}

# Dark mode: Apple Mail and iOS read the media query, Outlook.com the
# data-ogsc selectors. Gmail recolours by itself.
DARK = {
    ".bg": "background:#14100d !important",
    ".card": "background:#211a16 !important;border-color:#3a302a !important",
    ".ink": "color:#f5efe7 !important",
    ".soft": "color:#c9bdb2 !important",
    ".muted": "color:#a2948a !important",
    ".rule": "border-color:#3a302a !important",
    ".btn": "background:#f5efe7 !important",
    ".btn a": "color:#1a120e !important",
}


def _styles():
    media = "".join(f"{sel}{{{css}}}" for sel, css in DARK.items())
    outlook = "".join(f"[data-ogsc] {sel}{{{css}}}" for sel, css in DARK.items())
    return (
        "<style>:root{color-scheme:light dark;supported-color-schemes:light dark}"
        "@media (max-width:600px){.pad{padding:32px 24px !important}.outer{padding:16px 12px !important}}"
        f"@media (prefers-color-scheme:dark){{{media}}}{outlook}</style>"
    )


def _text(content, *, cls="soft", colour=BROWN, size=16, margin="0 0 24px"):
    return (f'<p class="{cls}" style="margin:{margin};font-family:{FONT};font-size:{size}px;'
            f'line-height:1.55;color:{colour}">{content}</p>')


def _detail(label, value, *, mono=False, first=False):
    border = "" if first else f"border-top:1px solid {LINE};"
    family = MONO if mono else FONT
    size = 20 if mono else 16
    return (
        f'<tr><td class="rule" style="{border}padding:14px 0">'
        f'<div class="muted" style="font-family:{FONT};font-size:13px;line-height:1.4;color:{MUTED}">{label}</div>'
        f'<div class="ink" style="margin-top:4px;font-family:{family};font-size:{size}px;line-height:1.4;'
        f'color:{INK};word-break:break-word;overflow-wrap:anywhere">{value}</div></td></tr>'
    )


def _details(rows):
    return (f'<table role="presentation" width="100%" cellpadding="0" cellspacing="0" class="rule" '
            f'style="margin:0 0 28px;border-top:1px solid {LINE};border-bottom:1px solid {LINE}">{rows}</table>')


def _button(label, href):
    return (
        '<table role="presentation" cellpadding="0" cellspacing="0" style="margin:0 0 28px"><tr>'
        f'<td class="btn" bgcolor="{WINE}" style="background:{WINE};border-radius:999px;mso-padding-alt:14px 32px">'
        f'<a href="{href}" style="display:inline-block;padding:14px 32px;font-family:{FONT};font-size:16px;'
        f'font-weight:600;line-height:20px;color:#fdfaf6;text-decoration:none">{label}</a></td></tr></table>'
    )


def _layout(language, texts, title, body):
    return (
        f'<!doctype html><html lang="{language}"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        '<meta name="color-scheme" content="light dark">'
        '<meta name="supported-color-schemes" content="light dark">'
        f'<title>{texts["subject"]}</title>{_styles()}'
        "<!--[if mso]><style>td,p,a,div,h1{font-family:'Segoe UI',Arial,sans-serif !important}</style><![endif]-->"
        f'</head><body class="bg" style="margin:0;padding:0;background:{PAPER}">'
        f'<div style="display:none;max-height:0;overflow:hidden;opacity:0;mso-hide:all">{texts["preheader"]}</div>'
        f'<table role="presentation" width="100%" cellpadding="0" cellspacing="0" class="bg" bgcolor="{PAPER}" '
        f'style="background:{PAPER}"><tr><td class="outer" align="center" style="padding:40px 16px">'
        '<!--[if mso]><table role="presentation" width="520" cellpadding="0" cellspacing="0"><tr><td><![endif]-->'
        '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px">'
        f'<tr><td class="card pad" bgcolor="{CARD}" style="background:{CARD};border:1px solid {LINE};'
        'border-radius:16px;padding:44px 48px;text-align:left">'
        f'<img src="{LOGO_URL}" width="56" height="56" alt="Booqy" style="display:block;width:56px;height:56px;'
        f'border:1px solid {LINE};border-radius:14px;margin:0 0 32px;font-family:{FONT};font-size:18px;color:{INK}">'
        f'<h1 class="ink" style="margin:0 0 14px;font-family:{FONT};font-size:28px;line-height:1.2;'
        f'font-weight:700;letter-spacing:-0.4px;color:{INK};word-break:break-word">{title}</h1>'
        f"{body}</td></tr>"
        f'<tr><td align="center" style="padding:24px 24px 0">'
        + _text(FOOTERS[language], cls="muted", colour=MUTED, size=13, margin="0 0 6px")
        + _text("Booqy", cls="muted", colour=MUTED, size=13, margin="0")
        + "</td></tr></table><!--[if mso]></td></tr></table><![endif]--></td></tr></table></body></html>"
    )


def first_name(full_name):
    """The first word of the name, safe to put in a heading. Braces are
    dropped so a name can never be taken for a Cognito placeholder."""
    words = (full_name or "").replace("{", "").replace("}", "").split()
    return words[0][:40] if words else ""


def render(kind, language, *, name="", username="", code="", link="", account=""):
    """(subject, html) for one email. name and account (the email address) are
    plain text (they are escaped here), link is a URL, username and code are
    what Cognito replaces."""
    if language not in ("sv", "en"):
        language = "en"
    texts = TEXTS[kind, language]
    title = texts["title"]
    name = first_name(name)
    if name and "title_name" in texts:
        title = texts["title_name"].format(name=html.escape(name))
    href = html.escape(link, quote=True)
    note = _text(texts["note"], cls="muted", colour=MUTED, size=14, margin="0")

    if kind == "invite":
        # Braces out, like the name: an address is never a placeholder.
        address = account.replace("{", "").replace("}", "") or texts["account_unknown"]
        body = (
            _text(texts["lead"])
            + _details(_detail(texts["account"], html.escape(address), first=True)
                       + _detail(texts["password"], code, mono=True))
            + _button(texts["button"], href)
            + note
            + _text(f'<a class="muted" href="{href}" style="color:{MUTED};word-break:break-all">{href}</a>',
                    cls="muted", colour=MUTED, size=13, margin="16px 0 0")
            + f'<div style="display:none;max-height:0;overflow:hidden;opacity:0;mso-hide:all">{username}</div>'
        )
    elif kind == "reset":
        who = html.escape(account or texts["account"])
        lead = texts["lead"].format(account=f'<span style="word-break:break-word;overflow-wrap:anywhere">{who}</span>')
        # The link carries the code, and the code placeholder may appear once:
        # no written-out URL here.
        body = _text(lead) + _button(texts["button"], href) + note
    else:
        body = (
            _text(texts["lead"])
            + f'<p class="ink rule" style="margin:0 0 28px;padding:20px 0;border-top:1px solid {LINE};'
              f'border-bottom:1px solid {LINE};font-family:{MONO};font-size:34px;letter-spacing:6px;'
              f'text-align:center;color:{INK}">{code}</p>'
            + note
        )
    return texts["subject"], _layout(language, texts, title, body)


# File name -> arguments, for the pool templates Terraform reads.
# __APP_URL__ is replaced by Terraform.
POOL_TEMPLATES = {
    f"{pool}-{kind}.html": (kind, language, extra)
    for pool, language in (("tenant", "sv"), ("operator", "en"))
    for kind, extra in (
        ("invite", {"username": "{username}", "code": "{####}", "link": "__APP_URL__"}),
        ("code", {"code": "{####}"}),
    )
}


def pool_template(file_name):
    kind, language, extra = POOL_TEMPLATES[file_name]
    return render(kind, language, **extra)[1]


if __name__ == "__main__":
    directory = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "templates")
    os.makedirs(directory, exist_ok=True)
    for file_name in POOL_TEMPLATES:
        with open(os.path.join(directory, file_name), "w", encoding="utf-8") as out:
            out.write(pool_template(file_name))
        print(file_name, len(pool_template(file_name)))
