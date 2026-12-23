"""Cognito custom message trigger - every account email of a user pool.

One function per user pool (config.tf):

    tenant pool    Swedish, restaurant owners and staff
    operator pool  English, Booqy Console operators

    AdminCreateUser (and resend)  the invitation with the temporary password
    ForgotPassword                a link to the app's reset page
    ResendCode, VerifyUserAttribute,
    UpdateUserAttribute           the verification code

The layout and the copy are in emails.py. Other triggers, and messages that
cannot be built (no APP_URL), keep the pool's own template.

For ForgotPassword Cognito emails a 6-digit code. This trigger turns the
email into a link that carries the code and the address in the URL
fragment:

    <RESET_URL>#code=123456&email=anna%40example.se

A fragment never reaches a server (CloudFront, logs, Referer headers), and
the page removes it from the address bar once read. The page then only asks
for the new password and sends email + code + password to Cognito
(ConfirmForgotPassword). The code works once and for one hour; a newer
request replaces it.

Cognito only accepts a custom email from a pool that sends through SES
(EmailSendingAccount DEVELOPER) - storage/cognito* attach this trigger only
then; without SES the pool templates (../templates) are sent. Without
RESET_URL the email shows the plain code, which the apps also accept.

Infra-owned and deployed as a zip by Terraform, like pre-token-generation:
the trigger runs inside the Cognito call, so a failing or placeholder
function would break every invitation and password reset. No I/O, no
dependencies.
"""

import os
from urllib.parse import quote

import emails

CODE_TRIGGERS = (
    "CustomMessage_ResendCode",
    "CustomMessage_VerifyUserAttribute",
    "CustomMessage_UpdateUserAttribute",
)


def reset_link(base_url, code_parameter, email):
    """The page URL with the code placeholder and the address in the fragment."""
    fragment = f"code={code_parameter}"
    if email:
        fragment += "&email=" + quote(email, safe="")
    return f"{base_url}#{fragment}"


def _url(name):
    return os.environ.get(name, "").strip().rstrip("/")


def handler(event, context):
    source = event.get("triggerSource")
    language = os.environ.get("LANGUAGE", "en")
    request = event.get("request") or {}
    attributes = request.get("userAttributes") or {}
    # Cognito replaces these placeholders; the code one must appear in the
    # message exactly once.
    code = request.get("codeParameter") or "{####}"

    if source == "CustomMessage_AdminCreateUser":
        app_url = _url("APP_URL")
        if not app_url:
            print("APP_URL is not set - the pool template is used")
            return event
        kind, values = "invite", {
            "name": attributes.get("name") or "",
            "account": (attributes.get("email") or "").strip(),
            "username": request.get("usernameParameter") or "{username}",
            "code": code,
            "link": app_url,
        }
    elif source == "CustomMessage_ForgotPassword":
        base_url = _url("RESET_URL")
        if base_url:
            email = (attributes.get("email") or "").strip()
            kind, values = "reset", {"account": email, "link": reset_link(base_url, code, email)}
        else:
            print("RESET_URL is not set - the reset email shows the plain code")
            kind, values = "code", {"code": code}
    elif source in CODE_TRIGGERS:
        kind, values = "code", {"code": code}
    else:
        return event

    response = event.setdefault("response", {})
    response["emailSubject"], response["emailMessage"] = emails.render(kind, language, **values)
    return event
