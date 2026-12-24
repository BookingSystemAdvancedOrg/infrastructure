"""Static check of the offboarding definition (nothing here evaluates JSONata).
Run: python3 -m unittest discover -s orchestration/tenant-workflows/tests

The byTenant index also returns the phone assistant's row (USER#agent:<l>),
which has tenantId but no email. A field the Map reads from such a row is
undefined, and Step Functions then fails the whole offboarding.
"""

import json
import pathlib
import re
import unittest

DEFINITION = pathlib.Path(__file__).parent.parent / "definitions" / "offboarding.asl.json"


class OffboardingUsersTest(unittest.TestCase):
    def setUp(self):
        self.states = json.loads(DEFINITION.read_text(encoding="utf-8"))["States"]

    def test_rows_without_the_fields_the_map_reads_are_left_out(self):
        disable = self.states["DisableUsers"]
        self.assertEqual(disable["Items"], "{% $users %}")
        read = set(re.findall(r"\$states\.input\.(\w+)\.S", json.dumps(disable["ItemProcessor"])))
        self.assertEqual(read, {"email"})
        # The outer brackets keep no match, or one, an array for the Map.
        self.assertEqual(self.states["ListUsers"]["Assign"]["users"],
                         "{% [$states.result.Items[$exists(email)]] %}")

    def test_the_filtered_field_is_fetched(self):
        fields = self.states["ListUsers"]["Arguments"]["ProjectionExpression"].split(", ")
        self.assertIn("email", fields)

    def test_a_clean_offboarding_sends_no_mail(self):
        archive = self.states["ArchiveWebsite"]
        self.assertEqual(self.states["SiteReposEnabled"]["Default"], "NeedsFollowUp")
        self.assertEqual(archive["Next"], "NeedsFollowUp")
        [catch] = archive["Catch"]
        self.assertEqual(catch["Next"], "NeedsFollowUp")
        self.assertIn("websiteFailure", catch["Assign"])
        choice = self.states["NeedsFollowUp"]
        self.assertEqual(choice["Default"], "Offboarded")
        self.assertEqual(choice["Choices"], [{"Condition": "{% $count($detachFailures) > 0 or $websiteFailure != '' %}",
                                              "Next": "NotifyOffboarded"}])


if __name__ == "__main__":
    unittest.main()
