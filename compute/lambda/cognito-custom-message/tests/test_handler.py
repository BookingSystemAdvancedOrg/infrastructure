"""Run: python3 -m unittest discover -s compute/lambda/cognito-custom-message/tests"""

import os
import re
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "src"))

import handler  # noqa: E402

RESET_URL = "https://app.example.se/aterstall-losenord"


def event(trigger="CustomMessage_ForgotPassword", email="anna@example.se", code="{####}"):
    attributes = {"sub": "abc", "email_verified": "true"}
    if email is not None:
        attributes["email"] = email
    return {
        "version": "1",
        "triggerSource": trigger,
        "userName": "abc",
        "request": {
            "userAttributes": attributes,
            "codeParameter": code,
            "usernameParameter": None,
        },
        "response": {"smsMessage": None, "emailMessage": None, "emailSubject": None},
    }


def run(e, language="sv", url=RESET_URL):
    env = {"LANGUAGE": language, "RESET_URL": url}
    with mock.patch.dict(os.environ, env, clear=False):
        return handler.handler(e, None)


class ForgotPasswordLinkTest(unittest.TestCase):
    def test_the_email_is_a_link_with_code_and_address_in_the_fragment(self):
        result = run(event())
        message = result["response"]["emailMessage"]
        self.assertIn(
            'href="https://app.example.se/aterstall-losenord#code={####}&amp;email=anna%40example.se"',
            message,
        )
        self.assertEqual(result["response"]["emailSubject"], "Välj ett nytt lösenord")
        self.assertIn("anna@example.se", message)

    def test_the_code_placeholder_appears_exactly_once(self):
        # Cognito puts the real code in place of the placeholder; a second
        # copy might be left as "{####}".
        message = run(event())["response"]["emailMessage"]
        self.assertEqual(message.count("{####}"), 1)

    def test_the_placeholder_cognito_sends_is_used(self):
        message = run(event(code="{%%%%}"))["response"]["emailMessage"]
        self.assertIn("#code={%%%%}&amp;", message)
        self.assertNotIn("{####}", message)

    def test_addresses_are_encoded_in_the_link_and_escaped_in_the_text(self):
        message = run(event(email="o'brien+bar&co@example.se"))["response"]["emailMessage"]
        self.assertIn("email=o%27brien%2Bbar%26co%40example.se", message)
        self.assertIn("o&#x27;brien+bar&amp;co@example.se", message)
        self.assertNotIn("o'brien", message)

    def test_a_trailing_slash_in_the_url_is_ignored(self):
        message = run(event(), url=RESET_URL + "/")["response"]["emailMessage"]
        self.assertIn("aterstall-losenord#code=", message)

    def test_without_an_address_the_link_carries_only_the_code(self):
        message = run(event(email=None))["response"]["emailMessage"]
        self.assertIn('href="https://app.example.se/aterstall-losenord#code={####}"', message)
        self.assertIn("ditt konto", message)

    def test_operators_get_english(self):
        result = run(event(), language="en", url="https://ops.example.se/reset-password")
        self.assertEqual(result["response"]["emailSubject"], "Choose a new Booqy Console password")
        self.assertIn('href="https://ops.example.se/reset-password#code={####}', result["response"]["emailMessage"])
        self.assertIn("authenticator code", result["response"]["emailMessage"])

    def test_every_body_is_html_cognito_accepts(self):
        for language in ("sv", "en"):
            message = run(event(), language=language)["response"]["emailMessage"]
            self.assertLess(len(message), 20000)
            self.assertEqual(message.count("{####}"), 1)

    def test_without_a_reset_url_the_email_shows_the_plain_code(self):
        with mock.patch.dict(os.environ, {"LANGUAGE": "sv"}, clear=False):
            os.environ.pop("RESET_URL", None)
            response = handler.handler(event(), None)["response"]
        self.assertEqual(response["emailSubject"], "Din kod från Booqy")
        self.assertEqual(response["emailMessage"].count("{####}"), 1)
        self.assertNotIn("<a ", response["emailMessage"])

    def test_an_unknown_language_falls_back_to_english(self):
        result = run(event(), language="de")
        self.assertEqual(result["response"]["emailSubject"], "Choose a new Booqy Console password")


HIDDEN_USERNAME = re.compile(r'<div style="display:none;[^"]*">\{username\}</div>')


def invite(language="sv", name="Anna Svensson", app_url="https://app.example.se", email="anna@example.se"):
    e = event(trigger="CustomMessage_AdminCreateUser", email=email)
    e["request"]["usernameParameter"] = "{username}"
    if name is not None:
        e["request"]["userAttributes"]["name"] = name
    with mock.patch.dict(os.environ, {"LANGUAGE": language, "APP_URL": app_url}, clear=False):
        return handler.handler(e, None)["response"]


class InviteTest(unittest.TestCase):
    def test_both_placeholders_once_and_a_button_to_the_app(self):
        for language, subject in (("sv", "Välkommen till Booqy"), ("en", "Welcome to Booqy Console")):
            response = invite(language)
            message = response["emailMessage"]
            self.assertEqual(response["emailSubject"], subject)
            self.assertEqual(message.count("{username}"), 1)
            self.assertEqual(message.count("{####}"), 1)
            self.assertIn('href="https://app.example.se"', message)
            self.assertLess(len(message), 20000)

    def test_the_address_is_shown_and_cognitos_user_name_is_hidden(self):
        # In a pool that signs in with email, {username} can be a generated id.
        for language in ("sv", "en"):
            message = invite(language)["emailMessage"]
            self.assertIn(">anna@example.se</div>", message)
            self.assertEqual(len(HIDDEN_USERNAME.findall(message)), 1)

    def test_the_address_is_escaped_and_never_a_placeholder(self):
        message = invite(email="o'b&{####}{username}@example.se")["emailMessage"]
        self.assertIn(">o&#x27;b&amp;####username@example.se</div>", message)
        self.assertEqual(message.count("{####}"), 1)
        self.assertEqual(message.count("{username}"), 1)

    def test_without_an_address_the_row_says_which_one(self):
        for email in (None, "", "{}"):
            self.assertIn(">Adressen som det här mejlet skickades till</div>", invite(email=email)["emailMessage"])
        self.assertIn(">The address this email was sent to</div>", invite("en", email=None)["emailMessage"])

    def test_the_greeting_uses_the_first_name(self):
        self.assertIn(">Välkommen, Anna</h1>", invite()["emailMessage"])
        self.assertIn(">Welcome, Anna</h1>", invite("en")["emailMessage"])

    def test_without_a_name_the_heading_is_still_complete(self):
        for name in (None, "", "   "):
            self.assertIn(">Välkommen till Booqy</h1>", invite(name=name)["emailMessage"])

    def test_the_name_is_escaped_cut_and_never_a_placeholder(self):
        self.assertIn("&lt;b&gt;Bo&lt;/b&gt;", invite(name="<b>Bo</b>")["emailMessage"])
        self.assertIn("A" * 40 + "</h1>", invite(name="A" * 90)["emailMessage"])
        self.assertEqual(invite(name="{####} {username}")["emailMessage"].count("{####}"), 1)

    def test_without_an_app_url_the_pool_template_is_kept(self):
        self.assertIsNone(invite(app_url="")["emailMessage"])


class CodeTest(unittest.TestCase):
    def test_verification_messages_show_the_code_once(self):
        for trigger in handler.CODE_TRIGGERS:
            response = run(event(trigger=trigger))["response"]
            self.assertEqual(response["emailSubject"], "Din kod från Booqy")
            self.assertEqual(response["emailMessage"].count("{####}"), 1)

    def test_other_triggers_are_left_alone(self):
        for trigger in ("CustomMessage_SignUp", "CustomMessage_Authentication"):
            self.assertEqual(run(event(trigger=trigger)), event(trigger=trigger), trigger)


class TemplateTest(unittest.TestCase):
    def read(self, *path):
        with open(os.path.join(os.path.dirname(__file__), "..", *path), encoding="utf-8") as f:
            return f.read()

    def test_the_pool_templates_are_up_to_date(self):
        # Fails: run python3 compute/lambda/cognito-custom-message/src/emails.py
        for file_name in handler.emails.POOL_TEMPLATES:
            self.assertEqual(self.read("templates", file_name), handler.emails.pool_template(file_name), file_name)

    def test_the_pool_templates_have_what_cognito_and_terraform_fill_in(self):
        for file_name in handler.emails.POOL_TEMPLATES:
            template = self.read("templates", file_name)
            self.assertEqual(template.count("{####}"), 1, file_name)
            self.assertEqual(template.count("{username}"), int("invite" in file_name), file_name)
            self.assertEqual(len(HIDDEN_USERNAME.findall(template)), int("invite" in file_name), file_name)
            self.assertEqual("__APP_URL__" in template, "invite" in file_name, file_name)
            self.assertNotIn("${", template)

    def test_terraform_uses_the_same_subjects(self):
        modules = {"sv": "cognito", "en": "cognito-platform"}
        for language, module in modules.items():
            terraform = self.read("..", "..", "..", "storage", module, "main.tf")
            for kind in ("invite", "code"):
                self.assertIn('"%s"' % handler.emails.TEXTS[kind, language]["subject"], terraform)

    def test_no_long_dashes(self):
        for kind, language in handler.emails.TEXTS:
            message = handler.emails.render(kind, language)[1]
            self.assertFalse(set(message) & {chr(0x2013), chr(0x2014)})
            self.assertNotIn("&" + "ndash;", message)
            self.assertNotIn("&" + "mdash;", message)


if __name__ == "__main__":
    unittest.main()
