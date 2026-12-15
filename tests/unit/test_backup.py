"""Unit tests for backup archive integrity and SHA-256 verification."""

import io
import pathlib
import sys
import tarfile
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src"))

from backup.manager import verify_backup_archive  # noqa: E402


class TestBackupIntegrity(unittest.TestCase):
    def _make_tar_gz(self, path: pathlib.Path, entries: dict) -> None:
        with tarfile.open(path, "w:gz") as tf:
            for name, content in entries.items():
                data = content.encode("utf-8")
                ti = tarfile.TarInfo(name=name)
                ti.size = len(data)
                tf.addfile(ti, io.BytesIO(data))

    def test_valid_backup_archive(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            arc = pathlib.Path(td) / "odu_backup_test.tar.gz"
            self._make_tar_gz(
                arc,
                {
                    "odu_backup_test/files/etc/config/uhttpd": "config uhttpd 'main'\n",
                    "odu_backup_test/state/system_release.txt": "OpenWrt 21.02.7\n",
                },
            )
            res = verify_backup_archive(arc)
            self.assertEqual(res["status"], "VERIFIED")
            self.assertEqual(res["member_count"], 2)
            self.assertEqual(len(str(res["archive_sha256"])), 64)

    def test_rejects_missing_files_directory(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            arc = pathlib.Path(td) / "invalid.tar.gz"
            self._make_tar_gz(arc, {"other/foo.txt": "bar"})
            with self.assertRaises(RuntimeError):
                verify_backup_archive(arc)


if __name__ == "__main__":
    unittest.main()
