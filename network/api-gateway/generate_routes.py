#!/usr/bin/env python3
"""Regenerates ROUTES.md and routes.json from the *.tf files here.

Both are derived, not hand-maintained - they're parsed straight out of the
aws_apigatewayv2_route resources and the feature route lists, so they can't
say anything different from what Terraform will actually deploy. A route key
written in a *.tf file that the parser misses is an error, not a gap.

Run after any route change (tests/test_routes.py fails until you do):
    python3 generate_routes.py
"""

import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).parent
ROUTES_MD = HERE / "ROUTES.md"
ROUTES_JSON = HERE / "routes.json"

COMMENT_RE = re.compile(r"(^|\s)#[^\n]*")
LITERAL_KEY_RE = re.compile(r'"((?:GET|POST|PUT|PATCH|DELETE|OPTIONS|HEAD|ANY) /[^"\s]*)"')
ROUTE_RESOURCE_RE = re.compile(r'resource\s+"aws_apigatewayv2_route"\s+"\w+"\s*\{')
# The Lambda a route calls, from its integration's name.
TARGET_RE = re.compile(r'aws_apigatewayv2_integration\.(?:feature\["([a-z-]+)"\]|(\w+))\.id')
ROUTE_KEY_RE = re.compile(r'route_key\s*=\s*"([A-Z]+) (\S+)"')
AUTH_RE = re.compile(r'authorization_type\s*=\s*"(\w+)"')
# The local a for_each iterates, e.g. for_each = toset(local.manage_menu_methods).
FOR_EACH_LOCAL_RE = re.compile(r'for_each\s*=.*?local\.(\w+)')
# A for_each route whose method comes from a `locals { <x>_methods = [...] }`
# list, e.g. route_key = "${each.value} /users/{proxy+}".
FOREACH_ROUTE_KEY_RE = re.compile(r'route_key\s*=\s*"\$\{each\.value\}\s+(\S+)"')
# A for_each route over a list of full route keys, e.g.
#   locals { platform_tenants_routes = ["GET /platform/tenants", ...] }
#   route_key = each.value
# or over an inline toset([...]) of them.
EACH_VALUE_ROUTE_KEY_RE = re.compile(r'route_key\s*=\s*each\.value\b')
TOSET_RE = re.compile(r'toset\(\[(?P<items>[^\]]*)\]\)')
# A for_each over a map of "METHOD /path" = "AUTH" (route_key = each.key,
# authorization_type = each.value), e.g. locals { get_reservation_routes = {...} }.
EACH_KEY_ROUTE_KEY_RE = re.compile(r'route_key\s*=\s*each\.key\b')
EACH_VALUE_AUTH_RE = re.compile(r'authorization_type\s*=\s*each\.value\b')
# Routes behind the operator-pool authorizer (/platform/*) are labelled
# differently from tenant-pool JWT routes.
PLATFORM_AUTHORIZER_RE = re.compile(r'authorizer_id\s*=\s*aws_apigatewayv2_authorizer\.platform\.id')
# Feature route files (<feature-id>-routes.tf, made into resources by
# feature-routes.tf): entries { route_key = "METHOD /path", auth = "..." }.
FEATURE_ENTRY_RE = re.compile(r'route_key\s*=\s*"([A-Z]+) (\S+)"\s*,\s*auth\s*=\s*"(\w+)"')
FEATURE_AUTH_LABELS = {"jwt": "JWT", "public": "NONE", "operator": "JWT (operator)"}


def route_blocks(text):
    """Each aws_apigatewayv2_route resource in a file, braces matched."""
    for m in ROUTE_RESOURCE_RE.finditer(text):
        depth, i = 1, m.end()
        while depth and i < len(text):
            depth += {"{": 1, "}": -1}.get(text[i], 0)
            i += 1
        yield text[m.start():i]


def local_items(text, name, opener):
    """The inside of `name = [ ... ]` or `name = { ... }` (a map closes on its own
    line: its keys hold {locationId}); None when not found."""
    if opener == "[":
        m = re.search(rf'\b{name}\s*=\s*\[(?P<items>[^\]]*)\]', text)
    else:
        m = re.search(rf'\b{name}\s*=\s*\{{(?P<items>.*?)\n\s*\}}', text, re.DOTALL)
    return m.group("items") if m else None


def parse_routes(folder=HERE):
    files = [folder / "main.tf", *sorted(p for p in folder.glob("*.tf") if p.name != "main.tf")]
    routes, literal_keys, unread = [], set(), []
    for f in files:
        text = COMMENT_RE.sub(r"\1", f.read_text())
        literal_keys.update(LITERAL_KEY_RE.findall(text))
        for block in route_blocks(text):
            target = TARGET_RE.search(block)
            function = (target.group(1) or target.group(2).replace("_", "-")) if target else ""
            found = block_routes(block, text)
            # feature-routes.tf only turns the feature entries (read below) into resources.
            if not found and "local.feature_routes" not in block:
                unread.append(f"{f.name}: {block.splitlines()[0]}")
            for method, path, auth in found:
                if auth == "JWT" and PLATFORM_AUTHORIZER_RE.search(block):
                    auth = "JWT (operator)"
                routes.append({"lambda": function, "method": method, "path": path, "auth": auth})
        # Operator routes are served by platform-tenants, which forwards to the feature.
        for method, path, auth in FEATURE_ENTRY_RE.findall(text):
            feature = f.name.removesuffix("-routes.tf")
            routes.append({
                "lambda": "platform-tenants" if auth == "operator" else feature,
                "method": method,
                "path": path,
                "auth": FEATURE_AUTH_LABELS[auth],
            })
    missing = unread + sorted(literal_keys - {f"{r['method']} {r['path']}" for r in routes})
    if missing:
        sys.exit("Routes in *.tf that this script could not read:\n  " + "\n  ".join(missing))
    return routes


def block_routes(block, text):
    """(method, path, auth) for each route one resource creates."""
    local = FOR_EACH_LOCAL_RE.search(block)
    local = local.group(1) if local else None

    def items(opener):
        return local_items(text, local, opener) if local else None

    # Map of "METHOD /path" = "AUTH": the auth comes with each key.
    if EACH_KEY_ROUTE_KEY_RE.search(block) and EACH_VALUE_AUTH_RE.search(block):
        pairs = items("{") or ""
        return re.findall(r'"([A-Z]+) (\S+)"\s*=\s*"(\w+)"', pairs)

    auth_match = AUTH_RE.search(block)
    if not auth_match:
        return []  # an auth this script can't resolve: no row rather than a wrong one
    auth = auth_match.group(1)

    # A literal route_key.
    keys = ROUTE_KEY_RE.findall(block)
    if keys:
        return [(method, path, auth) for method, path in keys]

    # for_each over an inline toset([...]) of complete "METHOD /path" keys
    # (a named local wins: `cond ? toset(local.x) : toset([])` lists local.x).
    toset_match = TOSET_RE.search(block)
    if toset_match and not local and EACH_VALUE_ROUTE_KEY_RE.search(block):
        return [(method, path, auth) for method, path in re.findall(r'"([A-Z]+) (\S+)"', toset_match.group("items"))]

    # for_each over a methods list: route_key = "${each.value} /path".
    foreach_match = FOREACH_ROUTE_KEY_RE.search(block)
    if foreach_match:
        methods = re.findall(r'"([A-Z]+)"', items("[") or "")
        return [(method, foreach_match.group(1), auth) for method in methods]

    # for_each over a list of complete "METHOD /path" keys.
    if EACH_VALUE_ROUTE_KEY_RE.search(block):
        return [(method, path, auth) for method, path in re.findall(r'"([A-Z]+) (\S+)"', items("[") or "")]

    return []  # no shape matched


def render_markdown(routes):
    lines = [
        "<!-- GENERATED FILE - do not hand-edit. Run `python3 generate_routes.py` -->",
        "<!-- after changing routes in a *.tf file to bring this back in sync.    -->",
        "",
        "# HTTP API routes",
        "",
        "One row per route defined in the `*.tf` files here. `Auth` is `NONE` (no token required),",
        "`JWT` (a valid access token from the TENANT user pool in the `Authorization`",
        "header, validated by the `cognito` authorizer; the Lambda then checks the",
        "token's tenant_id against the resource) or `JWT (operator)` (an access token",
        "from the OPERATOR user pool with the `platform/admin` scope, validated by the",
        "`platform` authorizer).",
        "",
        "| Method | Path | Auth | Lambda |",
        "|---|---|---|---|",
    ]
    for r in routes:
        lines.append(f"| {r['method']} | `{r['path']}` | {r['auth']} | {r['lambda']} |")
    lines.append("")
    return "\n".join(lines)


def render_json(routes):
    """Sorted, one route per line: application keeps a copy (contracts/routes.json)."""
    rows = sorted(routes, key=lambda r: (r["path"], r["method"]))
    return "[\n" + ",\n".join(" " + json.dumps({k: r[k] for k in ("method", "path", "auth")}) for r in rows) + "\n]\n"


def main():
    routes = parse_routes()
    ROUTES_MD.write_text(render_markdown(routes), newline="\n")
    ROUTES_JSON.write_text(render_json(routes), newline="\n")
    print(f"wrote {len(routes)} routes to {ROUTES_MD} and {ROUTES_JSON}")


if __name__ == "__main__":
    main()
