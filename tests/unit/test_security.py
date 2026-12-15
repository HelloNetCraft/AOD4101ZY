"""Unit tests for diagnostic redaction and public-repository secret scanning."""

import pathlib
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src"))

from security.redactor import redact_text, scan_repository_secrets  # noqa: E402


class TestSecurityAndRedaction(unittest.TestCase):
    def test_redact_text_scrubs_identifiers(self) -> None:
        sample = (
            "Serial: AZYOD99990001234\n"
            "IMEI=123456789012345\n"
            "IMSI: 405856000001234\n"
            "ICCID: 8991856000000123456\n"
            "Authorization: Bearer abcdef1234567890\n"
            "Authorization: LuCI 0123456789abcdef0123456789abcdef\n"
            "sipPassword = test_secret_pw\n"
            "Phone: +919999988888\n"
            "WAN6: 2409:40e2:1a1:279d::1/64\n"
            "DNSv6: 2606:4700:4700::1111\n"
        )
        red = redact_text(sample)
        for secret in (
            "AZYOD99990001234",
            "123456789012345",
            "405856000001234",
            "8991856000000123456",
            "abcdef1234567890",
            "0123456789abcdef0123456789abcdef",
            "test_secret_pw",
            "+919999988888",
            "2409:40e2:1a1:279d::1",
        ):
            self.assertNotIn(secret, red)
        self.assertIn("2606:4700:4700::1111", red)
        self.assertIn("[REDACTED_PHONE]", red)
        self.assertIn("[REDACTED_GLOBAL_V6]", red)

    def test_repository_contains_no_secrets(self) -> None:
        findings = scan_repository_secrets(ROOT)
        self.assertEqual(findings, [], f"Secret scanner findings: {findings}")


if __name__ == "__main__":
    unittest.main()
