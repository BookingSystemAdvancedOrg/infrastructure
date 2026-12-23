"""Run: python3 -m unittest discover -s compute/lambda/demo-request/tests"""

import json
import unittest
from unittest import mock

from test_handler import TODAY, event, handler, payload


class RateLimitTest(unittest.TestCase):
    def setUp(self):
        handler._recent.clear()
        self.addCleanup(handler._recent.clear)
        self.now = 1_000_000.0
        self.ses = mock.Mock()
        for patch in (
            mock.patch.object(handler, "ses", return_value=self.ses),
            mock.patch.object(handler, "today_stockholm", return_value=TODAY),
            mock.patch.object(handler.clock, "time", side_effect=lambda: self.now),
        ):
            patch.start()
            self.addCleanup(patch.stop)

    def post(self, ip="203.0.113.7", **over):
        ev = event(payload(**over))
        ev["headers"]["X-Forwarded-For"] = f"{ip}, 130.176.1.1"
        res = handler.handler(ev, None)
        return res["statusCode"], json.loads(res["body"])

    def test_one_address_is_refused_before_the_email(self):
        for _ in range(handler.IP_MAX):
            self.assertEqual(self.post()[0], 200)
        self.assertEqual(self.post(), (429, {"error": "too_many_requests"}))
        self.assertEqual(self.ses.send_email.call_count, handler.IP_MAX)
        # someone else still gets through, and so does the same address later
        self.assertEqual(self.post(ip="198.51.100.4")[0], 200)
        self.now += handler.IP_WINDOW
        self.assertEqual(self.post()[0], 200)

    def test_forged_addresses_meet_the_global_cap(self):
        for i in range(handler.GLOBAL_MAX):
            self.assertEqual(self.post(ip=f"198.51.100.{i}")[0], 200)
        self.assertEqual(self.post(ip="192.0.2.1")[0], 429)
        self.assertEqual(self.ses.send_email.call_count, handler.GLOBAL_MAX)
        self.now += handler.GLOBAL_WINDOW
        self.assertEqual(self.post(ip="192.0.2.1")[0], 200)

    def test_refused_requests_do_not_use_up_the_global_cap(self):
        for _ in range(handler.GLOBAL_MAX * 2):
            self.post()
        self.assertEqual(self.post(ip="198.51.100.4")[0], 200)

    def test_invalid_and_dropped_requests_do_not_count(self):
        for _ in range(handler.IP_MAX + 1):
            self.assertEqual(self.post(email="fel")[0], 422)
            self.assertEqual(self.post(elapsedMs=100)[0], 200)
        self.assertEqual(self.post()[0], 200)


if __name__ == "__main__":
    unittest.main()
