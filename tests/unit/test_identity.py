"""Unit tests for ODU hardware and firmware classification."""

import pathlib
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src"))

from device.identity import classify_device, parse_probe_output  # noqa: E402


class TestDeviceIdentity(unittest.TestCase):
    def test_exact_match(self) -> None:
        raw = """
        ARCH=aarch64
        KERNEL=5.4.238
        MODEL=Zyxel NR7002 / AOD4101ZYR
        BOARD_NAME=mt6890-f4101
        RELEASE_VER=AOD4101ZYR_1.5
        OPENWRT_RELEASE=21.02.7
        OPENWRT_REVISION=r16847-f8282da11e
        HAS_CCCI=1
        HAS_MIPC=1
        """
        cls = classify_device(parse_probe_output(raw))
        self.assertEqual(cls.status, "EXACT_MATCH")
        self.assertTrue(cls.deployable)

    def test_exact_match_evb6890_target(self) -> None:
        raw = """
        ARCH=aarch64
        KERNEL=5.4.238-svn29805
        MODEL=evb6890v1_64_cpe
        BOARD_NAME=evb6890v1_64_cpe
        OPENWRT_RELEASE=21.02.7
        OPENWRT_REVISION=r16847-f8282da11e
        OPENWRT_TARGET=gem6xxx/evb6890v1_64_cpe_emmc
        HAS_CCCI=1
        HAS_MIPC=1
        """
        cls = classify_device(parse_probe_output(raw))
        self.assertEqual(cls.status, "EXACT_MATCH")
        self.assertTrue(cls.deployable)

    def test_compatible_variant_1907(self) -> None:
        raw = """
        ARCH=aarch64
        KERNEL=4.19.123
        MODEL=MitraStar F4101
        OPENWRT_RELEASE=19.07.8
        OPENWRT_REVISION=r11364-ef56c85848
        HAS_CCCI=1
        HAS_MIPC=1
        """
        cls = classify_device(parse_probe_output(raw))
        self.assertEqual(cls.status, "COMPATIBLE_VARIANT")
        self.assertTrue(cls.deployable)

    def test_untested_firmware(self) -> None:
        raw = """
        ARCH=aarch64
        KERNEL=6.1.0
        MODEL=Zyxel NR7002
        OPENWRT_RELEASE=24.10.0
        HAS_CCCI=1
        HAS_MIPC=1
        """
        cls = classify_device(parse_probe_output(raw))
        self.assertEqual(cls.status, "UNTESTED_FIRMWARE")
        self.assertFalse(cls.deployable)

    def test_unsupported_wrong_arch_or_missing_ccci(self) -> None:
        for raw in (
            "ARCH=armv7l\nMODEL=NR7002\nHAS_CCCI=1\nHAS_MIPC=1",
            "ARCH=aarch64\nMODEL=NR7002\nHAS_CCCI=0\nHAS_MIPC=1",
            "ARCH=aarch64\nMODEL=NR7002\nHAS_CCCI=1\nHAS_MIPC=0",
        ):
            cls = classify_device(parse_probe_output(raw))
            self.assertEqual(cls.status, "UNSUPPORTED_HARDWARE")
            self.assertFalse(cls.deployable)

    def test_rejects_other_odu_models(self) -> None:
        for model in ("JRDU4311", "JODU51741", "JODU52041", "AOD311NK"):
            cls = classify_device({"ARCH": "aarch64", "MODEL": model, "HAS_CCCI": "1", "HAS_MIPC": "1"})
            self.assertEqual(cls.status, "UNSUPPORTED_HARDWARE")
            self.assertFalse(cls.deployable)


if __name__ == "__main__":
    unittest.main()
