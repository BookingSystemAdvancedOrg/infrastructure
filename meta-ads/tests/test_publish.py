"""Static check of the publish workflow (nothing here evaluates JSONata).
Run: python3 -m unittest discover -s meta-ads/tests
"""

import json
import pathlib
import re
import unittest

DEFINITION = pathlib.Path(__file__).parent.parent / "definitions" / "publish.asl.json"


class PublishRefusedTest(unittest.TestCase):
    def setUp(self):
        text = DEFINITION.read_text(encoding="utf-8")
        text = re.sub(r"%\{ for .*?%\{ endfor ~\}\n", "", text, flags=re.S)  # the templated steps
        self.states = json.loads(text.replace("${jobs_alias_arn}", "arn"))["States"]

    def test_only_an_expected_refusal_ends_without_an_alarm(self):
        self.assertEqual(self.states["MarkFailed"]["Next"], "PublishRefused")
        choice = self.states["PublishRefused"]
        self.assertEqual([c["Next"] for c in choice["Choices"]], ["Refused"])
        # An older function version answers without the field: that must fail.
        self.assertIn("$exists($states.input.Payload.expected)", choice["Choices"][0]["Condition"])
        self.assertEqual(choice["Default"], "Failed")
        self.assertEqual(self.states["Refused"]["Type"], "Succeed")
        self.assertEqual(self.states["Failed"]["Type"], "Fail")


if __name__ == "__main__":
    unittest.main()
