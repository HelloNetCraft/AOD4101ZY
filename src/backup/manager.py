"""Timestamped ODU backup, SHA-256 manifest verification, and safe rollback."""

from __future__ import annotations

import datetime
import hashlib
import io
import json
import pathlib
import tarfile
from typing import Dict, List, Optional

from odu_manager.transport import OduTransport


def _sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def verify_backup_archive(archive_path: pathlib.Path) -> Dict[str, object]:
    """Verify gzip/tar readability and compute per-member sizes & SHA-256 hashes."""
    if not archive_path.is_file():
        raise FileNotFoundError(f"Backup archive not found: {archive_path}")

    raw = archive_path.read_bytes()
    archive_sha256 = _sha256_bytes(raw)
    entries: List[Dict[str, object]] = []
    has_files_dir = False

    with tarfile.open(fileobj=io.BytesIO(raw), mode="r:gz") as tf:
        for m in tf.getmembers():
            if "/files/" in m.name or m.name.endswith("/files") or m.name == "files":
                has_files_dir = True
            file_hash = None
            if m.isfile():
                extracted = tf.extractfile(m)
                if extracted is not None:
                    file_hash = _sha256_bytes(extracted.read())
            entries.append(
                {
                    "name": m.name,
                    "size": m.size,
                    "type": "dir" if m.isdir() else ("link" if m.issym() else "file"),
                    "sha256": file_hash,
                }
            )

    if not entries or not has_files_dir:
        raise RuntimeError(f"Backup archive '{archive_path.name}' missing expected 'files/' tree.")

    return {
        "archive": archive_path.name,
        "archive_size": len(raw),
        "archive_sha256": archive_sha256,
        "member_count": len(entries),
        "status": "VERIFIED",
        "members": entries,
    }


def create_backup(
    transport: OduTransport,
    repo_root: pathlib.Path,
    backups_dir: Optional[pathlib.Path] = None,
) -> Dict[str, object]:
    """Run on-device backup collector, download archive, and write SHA-256 manifest."""
    backup_script = repo_root / "scripts" / "recovery" / "backup_odu.sh"
    if not backup_script.is_file():
        raise FileNotFoundError(f"Missing recovery backup script: {backup_script}")

    if backups_dir is None:
        backups_dir = repo_root / "backups"
    ts = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
    dest_dir = backups_dir / f"odu_backup_{ts}"
    dest_dir.mkdir(parents=True, exist_ok=True)

    transport.upload_file(backup_script, "/tmp/backup_odu.sh", mode="0755", normalize_lf=True)
    res = transport.run("/tmp/backup_odu.sh", timeout=90)
    if res.returncode != 0:
        raise RuntimeError(f"Remote backup_odu.sh failed (rc={res.returncode}): {res.stderr.strip()}")

    archive_remote = ""
    for line in res.stdout.splitlines():
        if line.startswith("BACKUP_ARCHIVE="):
            archive_remote = line.split("=", 1)[1].strip()
    if not archive_remote:
        raise RuntimeError(f"Could not parse BACKUP_ARCHIVE path from output:\n{res.stdout}")

    rc, raw_bytes, err = transport.run_bytes(f"cat '{archive_remote}'", timeout=90)
    transport.run(f"rm -f '{archive_remote}' /tmp/backup_odu.sh", timeout=15)
    if rc != 0 or not raw_bytes:
        raise RuntimeError(f"Failed to download {archive_remote}: {err.strip()}")

    archive_local = dest_dir / pathlib.Path(archive_remote).name
    archive_local.write_bytes(raw_bytes)

    manifest = verify_backup_archive(archive_local)
    manifest["created_at"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
    manifest["device_ip"] = transport.ip
    manifest["note"] = "Contains device configuration backups. Keep local and NEVER commit to public git."

    manifest_path = dest_dir / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    return {
        "backup_dir": str(dest_dir),
        "archive_path": str(archive_local),
        "manifest_path": str(manifest_path),
        "archive_size": manifest["archive_size"],
        "archive_sha256": manifest["archive_sha256"],
        "member_count": manifest["member_count"],
        "status": manifest["status"],
    }


def rollback_backup(
    transport: OduTransport,
    repo_root: pathlib.Path,
    archive_path: pathlib.Path,
    remove_sms: bool = False,
    remove_voip: bool = False,
    dry_run: bool = True,
) -> Dict[str, object]:
    """Verify backup integrity and restore backed-up configs onto ODU."""
    manifest = verify_backup_archive(archive_path)
    restore_script = repo_root / "scripts" / "recovery" / "restore_odu.sh"
    if not restore_script.is_file():
        raise FileNotFoundError(f"Missing restore script: {restore_script}")

    flags = []
    if remove_sms:
        flags.append("--remove-sms")
    if remove_voip:
        flags.append("--remove-voip")

    if dry_run:
        return {
            "dry_run": True,
            "verified_archive": str(archive_path),
            "archive_sha256": manifest["archive_sha256"],
            "member_count": manifest["member_count"],
            "action": f"Would stream {archive_path.name} and run restore_odu.sh {' '.join(flags)}".strip(),
        }

    transport.upload_file(restore_script, "/tmp/restore_odu.sh", mode="0755", normalize_lf=True)
    raw = archive_path.read_bytes()
    remote_tar = "/tmp/.odu_restore.tar.gz"
    res_up = transport.run(f"cat > '{remote_tar}'", stdin_bytes=raw, timeout=90)
    if res_up.returncode != 0:
        raise RuntimeError(f"Failed streaming restore archive: {res_up.stderr.strip()}")

    flag_str = " ".join(flags)
    res_run = transport.run(f"/tmp/restore_odu.sh '{remote_tar}' {flag_str}; rc=$?; rm -f '{remote_tar}' /tmp/restore_odu.sh; exit $rc", timeout=90)
    if res_run.returncode != 0:
        raise RuntimeError(f"Rollback script failed (rc={res_run.returncode}): {res_run.stderr.strip()}")

    return {
        "dry_run": False,
        "restored_from": str(archive_path),
        "archive_sha256": manifest["archive_sha256"],
        "output": res_run.stdout.strip(),
        "status": "ROLLED_BACK",
    }
