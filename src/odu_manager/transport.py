"""Standard-library SSH, file streaming, and HTTP probing transport."""

from __future__ import annotations

import base64
import contextlib
import hashlib
import os
import pathlib
import socket
import ssl
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from typing import Dict, Iterator, List, Optional, Tuple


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
        password: Optional[str] = None,
        lan_ip: str = "192.168.0.1",
    ) -> None:
        self.ip = ip
        self.lan_ip = lan_ip
        self.user = user
        self.port = port
        self.known_hosts_path = known_hosts_path
        self.strict_host_key = strict_host_key
        self.connect_timeout = connect_timeout
        self.password = password
        self._use_tty_shell = False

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
            "ServerAliveInterval=20",
            "-o",
            "ServerAliveCountMax=6",
            "-o",
            "TCPKeepAlive=yes",
        ]
        if batch_mode:
            args.extend(["-o", "BatchMode=yes"])
        elif self.password is not None:
            args.extend(["-o", "NumberOfPasswordPrompts=1", "-o", "PubkeyAuthentication=no"])
        if self.known_hosts_path is not None:
            self.known_hosts_path.parent.mkdir(parents=True, exist_ok=True)
            args.extend(["-o", f"UserKnownHostsFile={self.known_hosts_path}"])
        args.append(f"{self.user}@{self.ip}")
        return args

    @contextlib.contextmanager
    def _askpass_env(self, batch_mode: bool = False) -> Iterator[Dict[str, str]]:
        env = os.environ.copy()
        if batch_mode or self.password is None:
            yield env
            return

        with tempfile.TemporaryDirectory() as td:
            td_path = pathlib.Path(td)
            py_exe = sys.executable
            if os.name == "nt":
                helper = td_path / "askpass.cmd"
                helper.write_text(
                    f'@echo off\r\n"{py_exe}" -c "import os,sys; sys.stdout.write(os.environ.get(\'ODU_ASKPASS_SECRET\',\'\')+\'\\n\')"\r\n',
                    encoding="utf-8",
                )
                askpass_str = str(helper)
                try:
                    import ctypes
                    buf = ctypes.create_unicode_buffer(512)
                    if ctypes.windll.kernel32.GetShortPathNameW(askpass_str, buf, 512):
                        askpass_str = buf.value
                except Exception:
                    pass
            else:
                helper = td_path / "askpass.sh"
                helper.write_text(
                    f'#!/bin/sh\nexec "{py_exe}" -c "import os,sys; sys.stdout.write(os.environ.get(\'ODU_ASKPASS_SECRET\',\'\')+\'\\n\')"\n',
                    encoding="utf-8",
                )
                os.chmod(helper, 0o700)
                askpass_str = str(helper)

            env["SSH_ASKPASS"] = askpass_str
            env["SSH_ASKPASS_REQUIRE"] = "force"
            env["DISPLAY"] = env.get("DISPLAY") or "1"
            env["ODU_ASKPASS_SECRET"] = self.password
            yield env

    def _run_via_tty_shell(
        self,
        remote_cmd: str,
        stdin_bytes: Optional[bytes] = None,
        timeout: int = 30,
        batch_mode: bool = False,
    ) -> SSHResult:
        """Fallback for firmwares whose login shell (/bin/cmdsh) rejects SSH exec channels."""
        token = f"{os.getpid()}_{int(time.time() * 1000) % 1000000}"
        start_mark = f"__ODU_S_{token}__"
        end_mark = f"__ODU_E_{token}__"
        cmd_body = remote_cmd.replace("\r\n", "\n")
        if stdin_bytes is not None:
            b64_data = base64.encodebytes(stdin_bytes).decode("ascii")
            in_eof = f"EOF_IN_{token}"
            run_stmt = (
                f"cat << '{in_eof}' | openssl base64 -d | sh -c 'eval \"$1\"' _ \"$__ODU_CMD__\"\n"
                f"{b64_data}{in_eof}\n"
            )
            # Simpler: pipe decoded stdin directly into subshell running cmd_body
            script = (
                f"printf '{start_mark}\\n'\n"
                f"cat << '{in_eof}' | openssl base64 -d | ( {cmd_body}\n )\n"
                f"{b64_data}{in_eof}\n"
                f"__RC__=$?\n"
                f"printf '\\n{end_mark}:%s\\n' \"$__RC__\"\n"
                f"exit 0\n"
            )
        else:
            script = (
                f"printf '{start_mark}\\n'\n"
                f"{cmd_body}\n"
                f"__RC__=$?\n"
                f"printf '\\n{end_mark}:%s\\n' \"$__RC__\"\n"
                f"exit 0\n"
            )

        base_args = self._base_ssh_args(batch_mode=batch_mode)
        ssh_cmd = [base_args[0], "-T"] + base_args[1:]
        with self._askpass_env(batch_mode=batch_mode) as env:
            proc = subprocess.run(
                ssh_cmd,
                input=script.encode("utf-8"),
                env=env,
                capture_output=True,
                timeout=timeout,
            )
        raw_out = proc.stdout.decode("utf-8", errors="replace")
        raw_err = proc.stderr.decode("utf-8", errors="replace")
        if start_mark in raw_out and f"{end_mark}:" in raw_out:
            body = raw_out.split(start_mark, 1)[1].lstrip("\r\n")
            before_end, _, after_end = body.rpartition(f"{end_mark}:")
            rc_str = after_end.splitlines()[0].strip() if after_end.strip() else "0"
            rc = int(rc_str) if rc_str.isdigit() else proc.returncode
            return SSHResult(rc, before_end.rstrip("\n") + ("\n" if before_end else ""), raw_err)
        return SSHResult(proc.returncode, raw_out, raw_err)

    def run(
        self,
        remote_cmd: str,
        stdin_bytes: Optional[bytes] = None,
        timeout: int = 30,
        retries: int = 1,
        batch_mode: bool = False,
    ) -> SSHResult:
        if self._use_tty_shell:
            return self._run_via_tty_shell(
                remote_cmd, stdin_bytes=stdin_bytes, timeout=timeout, batch_mode=batch_mode
            )
        cmd = self._base_ssh_args(batch_mode=batch_mode) + [remote_cmd]
        last_exc: Optional[Exception] = None
        for attempt in range(retries + 1):
            try:
                with self._askpass_env(batch_mode=batch_mode) as env:
                    proc = subprocess.run(
                        cmd,
                        input=stdin_bytes,
                        env=env,
                        capture_output=True,
                        timeout=timeout,
                    )
                res = SSHResult(
                    proc.returncode,
                    proc.stdout.decode("utf-8", errors="replace"),
                    proc.stderr.decode("utf-8", errors="replace"),
                )
                if res.returncode == 255 and "exec request failed on channel 0" in res.stderr.lower():
                    self._use_tty_shell = True
                    return self._run_via_tty_shell(
                        remote_cmd, stdin_bytes=stdin_bytes, timeout=timeout, batch_mode=batch_mode
                    )
                if res.returncode == 255 and attempt < retries:
                    time.sleep(2.0)
                    continue
                return res
            except subprocess.TimeoutExpired as exc:
                last_exc = exc
                if attempt < retries:
                    time.sleep(1.5)
                    continue
        raise TimeoutError(f"SSH command timed out after {timeout}s: {last_exc}")

    def run_bytes(self, remote_cmd: str, timeout: int = 60) -> Tuple[int, bytes, str]:
        if not self._use_tty_shell:
            cmd = self._base_ssh_args() + [remote_cmd]
            with self._askpass_env() as env:
                proc = subprocess.run(cmd, env=env, capture_output=True, timeout=timeout)
            err_txt = proc.stderr.decode("utf-8", errors="replace")
            if not (proc.returncode == 255 and "exec request failed on channel 0" in err_txt.lower()):
                return proc.returncode, proc.stdout, err_txt
            self._use_tty_shell = True

        res = self._run_via_tty_shell(f"({remote_cmd}) | openssl base64", timeout=timeout)
        if res.returncode != 0:
            return res.returncode, b"", res.stderr
        try:
            return 0, base64.b64decode(res.stdout.encode("ascii")), res.stderr
        except Exception as exc:
            return 1, b"", f"base64 decode failed: {exc}"

    def upload_file(
        self,
        local_path: pathlib.Path,
        remote_path: str,
        mode: str = "0644",
        normalize_lf: bool = True,
    ) -> str:
        """Atomically upload file, verify remote MD5, and move into place in one SSH call."""
        data = local_path.read_bytes()
        if normalize_lf:
            data = data.replace(b"\r\n", b"\n")
        expected_md5 = hashlib.md5(data).hexdigest()
        tmp_path = f"/tmp/.odu_up_{os.getpid()}_{local_path.name}"

        remote_cmd = (
            f"cat > '{tmp_path}' && chmod {mode} '{tmp_path}' && "
            f"GOT=$(md5sum '{tmp_path}' | awk '{{print $1}}') && "
            f"[ \"$GOT\" = '{expected_md5}' ] && "
            f"mkdir -p \"$(dirname '{remote_path}')\" && mv '{tmp_path}' '{remote_path}' && echo \"$GOT\" || "
            f"{{ rm -f '{tmp_path}'; exit 1; }}"
        )
        res = self.run(remote_cmd, stdin_bytes=data, timeout=30)
        if res.returncode != 0:
            raise RuntimeError(
                f"Upload failed for {remote_path}: {res.stderr.strip() or res.stdout.strip()}"
            )
        return expected_md5

    def tcp_probe(self, port: int, timeout: float = 1.5) -> bool:
        try:
            with socket.create_connection((self.ip, port), timeout=timeout):
                return True
        except OSError:
            return False

    def http_probe(self, path: str, https: bool = False, timeout: float = 4.0) -> Tuple[Optional[int], str]:
        scheme = "https" if https else "http"
        if self.ip != self.lan_ip and self.ip not in ("127.0.0.1", "localhost"):
            kflag = "-k " if https else ""
            res = self.run(
                f"curl -s {kflag}--max-time {int(max(2, timeout))} -w '\\n__HTTP_CODE:%{{http_code}}' '{scheme}://{self.lan_ip}{path}'",
                timeout=int(max(6, timeout + 4)),
            )
            if res.returncode == 0 and "__HTTP_CODE:" in res.stdout:
                body, _, code_line = res.stdout.rpartition("__HTTP_CODE:")
                code_str = code_line.strip().splitlines()[0] if code_line.strip() else "0"
                if code_str.isdigit() and int(code_str) > 0:
                    return int(code_str), body[:1024]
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
