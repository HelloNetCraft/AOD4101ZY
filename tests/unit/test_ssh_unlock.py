"""Unit tests for stock RemMagSSH.cgi parser and LAN-only unlock constraints."""

import pathlib
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src"))

from device.ssh_unlock import enable_lan_ssh, parse_ssh_form  # noqa: E402


class TestSshUnlock(unittest.TestCase):
    def test_parse_remmagssh_fixture(self) -> None:
        html = (ROOT / "tests" / "fixtures" / "remmagssh_sample.html").read_text(encoding="utf-8")
        form = parse_ssh_form(html)
        self.assertIsNotNone(form)
        self.assertEqual(form["fields"]["PageNum"], "7")
        self.assertEqual(form["fields"]["SSHAccessInterface"], "Disable")
        self.assertIn("LAN", form["options"]["SSHAccessInterface"])

    def test_refuses_wan_interface(self) -> None:
        with self.assertRaises(ValueError):
            enable_lan_ssh(interface="WAN", password="dummy", dry_run=True)

    def test_unlock_dry_run_no_network(self) -> None:
        res = enable_lan_ssh(password="dummy", dry_run=True)
        self.assertTrue(res["dry_run"])
        self.assertIn("SSHAccessInterface=LAN", str(res["action"]))


if __name__ == "__main__":
    unittest.main()
