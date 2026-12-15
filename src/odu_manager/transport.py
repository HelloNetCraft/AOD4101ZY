"""Standard-library SSH, file streaming, and HTTP probing transport."""

from __future__ import annotations

import hashlib
import os
import pathlib
import socket
import ssl
import subprocess
import time
import urllib.error
import urllib.request
from typing import Dict, List, Optional, Tuple


class SSHResult:
    def __init__(self, returncode: int, stdout: str, stderr: str) -> None:
        self.returncode = returncode
        self.stdout = stdout
        self.stderr = stderr


class OduTransport:
    """Safe wrapper around system OpenSSH (`ssh`) and Python HTTP probes."""

    def __init__(
        self,
        ip: str = "192.168.0.1",
        user: str = "admin",
        port: int = 22,
        known_hosts_path: Optional[pathlib.Path] = None,
        strict_host_key: bool = False,
        connect_timeout: int = 6,
    ) -> None:
        self.ip = ip
        self.user = user
        self.port = port
        self.known_hosts_path = known_hosts_path
        self.strict_host_key = strict_host_key
        self.connect_timeout = connect_timeout

    def _base_ssh_args(self, batch_mode: bool = False) -> List[str]:
        mode = "yes" if self.strict_host_key else "accept-new"
        args = [
            "ssh",
            "-p",
            str(self.port),
            "-o",
            f"StrictHostKeyChecking={mode}",
            "-o",
            f"ConnectTimeout={self.connect_timeout}",
            "-o",
            "ServerAliveInterval=10",
            "-o",
            "ServerAliveCountMax=2",
        ]
        if batch_mode:
            args.extend(["-o", "BatchMode=yes"])
        if self.known_hosts_path is not None:
            self.known_hosts_path.parent.mkdir(parents=True, exist_ok=True)
            args.extend(["-o", f"UserKnownHostsFile={self.known_hosts_path}"])
        args.append(f"{self.user}@{self.ip}")
        return args

    def run(
        self,
        remote_cmd: str,
        stdin_bytes: Optional[bytes] = None,
        timeout: int = 30,
        retries: int = 1,
        batch_mode: bool = False,
    ) -> SSHResult:
        cmd = self._base_ssh_args(batch_mode=batch_mode) + [remote_cmd]
        last_exc: Optional[Exception] = None
        for attempt in range(retries + 1):
            try:
                proc = subprocess.run(
                    cmd,
                    input=stdin_bytes,
                    capture_output=True,
                    timeout=timeout,
                )
                return SSHResult(
                    proc.returncode,
                    proc.stdout.decode("utf-8", errors="replace"),
                    proc.stderr.decode("utf-8", errors="replace"),
                )
            except subprocess.TimeoutExpired as exc:
                last_exc = exc
                if attempt < retries:
                    time.sleep(1.5)
                    continue
        raise TimeoutError(f"SSH command timed out after {timeout}s: {last_exc}")

    def run_bytes(self, remote_cmd: str, timeout: int = 60) -> Tuple[int, bytes, str]:
        cmd = self._base_ssh_args() + [remote_cmd]
        proc = subprocess.run(cmd, capture_output=True, timeout=timeout)
        return proc.returncode, proc.stdout, proc.stderr.decode("utf-8", errors="replace")

    def upload_file(
        self,
        local_path: pathlib.Path,
        remote_path: str,
        mode: str = "0644",
        normalize_lf: bool = True,
    ) -> str:
        data = local_path.read_bytes()
        if normalize_lf:
            data = data.replace(b"\r\n", b"\n")
        expected_md5 = hashlib.md5(data).hexdigest()
        tmp_path = f"/tmp/.odu_up_{os.getpid()}_{local_path.name}"

        res = self.run(
            f"cat > '{tmp_path}' && chmod {mode} '{tmp_path}' && md5sum '{tmp_path}' | awk '{{print $1}}'",
            stdin_bytes=data,
            timeout=30,
        )
        if res.returncode != 0:
            raise RuntimeError(f"Upload failed for {remote_path}: {res.stderr.strip()}")
        got_md5 = res.stdout.strip().splitlines()[-1].strip() if res.stdout.strip() else ""
        if got_md5 != expected_md5:
            self.run(f"rm -f '{tmp_path}'", timeout=10)
            raise RuntimeError(f"MD5 mismatch uploading {remote_path}: expected={expected_md5} got={got_md5}")

        mv = self.run(f"mkdir -p \"$(dirname '{remote_path}')\" && mv '{tmp_path}' '{remote_path}'", timeout=15)
        if mv.returncode != 0:
            raise RuntimeError(f"Install move failed for {remote_path}: {mv.stderr.strip()}")
        return expected_md5

    def tcp_probe(self, port: int, timeout: float = 1.5) -> bool:
        try:
            with socket.create_connection((self.ip, port), timeout=timeout):
                return True
        except OSError:
            return False

    def http_probe(self, path: str, https: bool = False, timeout: float = 4.0) -> Tuple[Optional[int], str]:
        scheme = "https" if https else "http"
        url = f"{scheme}://{self.ip}{path}"
        ctx = None
        if https:
            ctx = ssl.create_default_context()
            ctx.check_hostname = False
            ctx.verify_mode = ssl.CERT_NONE
        try:
            req = urllib.request.Request(url, method="GET")
            with urllib.request.urlopen(req, timeout=timeout, context=ctx) as resp:
                return resp.status, resp.read(1024).decode("utf-8", errors="replace")
        except urllib.error.HTTPError as exc:
            body = exc.read(1024).decode("utf-8", errors="replace") if exc.fp else ""
            return exc.code, body
        except Exception as exc:
            return None, str(exc)

    def host_key_fingerprint(self) -> Optional[str]:
        try:
            scan = subprocess.run(
                ["ssh-keyscan", "-T", "3", "-p", str(self.port), self.ip],
                capture_output=True,
                timeout=6,
            )
            if scan.returncode != 0 or not scan.stdout.strip():
                return None
            fp = subprocess.run(
                ["ssh-keygen", "-lf", "-"],
                input=scan.stdout,
                capture_output=True,
                timeout=5,
            )
            if fp.returncode == 0:
                return fp.stdout.decode("utf-8", errors="replace").strip()
        except Exception:
            pass
        return None
