"""ROUTES.md and routes.json say what the *.tf files deploy.

    python3 -m unittest discover -s network/api-gateway/tests -v
"""

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[1]))

import generate_routes

INTEGRATION = '"integrations/${aws_apigatewayv2_integration.some_fn.id}"'


class CommittedFiles(unittest.TestCase):
    def test_they_match_the_terraform_files(self):
        routes = generate_routes.parse_routes()
        hint = "run python3 network/api-gateway/generate_routes.py"
        self.assertEqual(generate_routes.ROUTES_MD.read_text(), generate_routes.render_markdown(routes), hint)
        self.assertEqual(generate_routes.ROUTES_JSON.read_text(), generate_routes.render_json(routes), hint)

    def test_every_route_has_a_function_and_is_listed_once(self):
        routes = generate_routes.parse_routes()
        self.assertEqual([r for r in routes if not r["lambda"]], [])
        keys = [(r["method"], r["path"]) for r in routes]
        self.assertEqual(sorted(keys), sorted(set(keys)))
        self.assertEqual(len(json.loads(generate_routes.render_json(routes))), len(routes))


class Parser(unittest.TestCase):
    def parse(self, **files):
        with tempfile.TemporaryDirectory() as folder:
            (Path(folder) / "main.tf").write_text("")
            for name, text in files.items():
                (Path(folder) / f"{name.replace('_', '-')}.tf").write_text(text)
            return generate_routes.parse_routes(Path(folder))

    def test_a_route_in_a_file_without_section_markers(self):
        routes = self.parse(billing_routes=f'''
resource "aws_apigatewayv2_route" "x" {{
  route_key          = "GET /tenant/{{id}}/billing" # comment
  target             = {INTEGRATION}
  authorization_type = "JWT"
}}
''')
        self.assertEqual(routes, [{"lambda": "some-fn", "method": "GET", "path": "/tenant/{id}/billing", "auth": "JWT"}])

    def test_braces_in_a_feature_route_do_not_hide_it(self):
        routes = self.parse(events_routes='''
locals {
  # Entry: { route_key = "METHOD /path", auth = "jwt" },
  events_routes = [
    { route_key = "GET /events/{eventId}", auth = "public", throttle = "public" },
    { route_key = "PUT /platform/{id}/events", auth = "operator" },
  ]
}
''')
        self.assertEqual([(r["lambda"], r["path"], r["auth"]) for r in routes],
                         [("events", "/events/{eventId}", "NONE"), ("platform-tenants", "/platform/{id}/events", "JWT (operator)")])

    def test_a_route_key_it_cannot_read_is_an_error(self):
        with self.assertRaises(SystemExit) as error:
            self.parse(odd_routes='''
locals {
  odd = { first = "GET /odd", second = "POST /odd/{id}" }
}
''')
        self.assertIn("GET /odd\n  POST /odd/{id}", str(error.exception))

    def test_a_route_resource_it_cannot_read_is_an_error(self):
        # The methods list is in another file, so no literal "METHOD /path" shows the gap.
        with self.assertRaises(SystemExit) as error:
            self.parse(odd_routes=f'''
resource "aws_apigatewayv2_route" "odd" {{
  for_each           = toset(local.elsewhere_methods)
  route_key          = "${{each.value}} /odd"
  target             = {INTEGRATION}
  authorization_type = "NONE"
}}
''')
        self.assertIn('odd-routes.tf: resource "aws_apigatewayv2_route" "odd"', str(error.exception))


if __name__ == "__main__":
    unittest.main()
