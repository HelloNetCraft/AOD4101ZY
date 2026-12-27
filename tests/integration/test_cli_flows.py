"""Integration tests (mock transport + JSON asset checks) for odu.py CLI flows."""

import http.server
import hashlib
import io
import json
import pathlib
import shutil
import socket
import subprocess
import sys
import tarfile
import tempfile
import threading
import unittest
from unittest.mock import patch

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src"))

import odu_manager.cli as cli  # noqa: E402
from backup.manager import create_backup, rollback_backup  # noqa: E402
from device.ssh_unlock import enable_lan_ssh  # noqa: E402
from odu_manager.transport import OduTransport, SSHResult  # noqa: E402


class FakeTransport:
    def __init__(self, probe_stdout: str, overlay_free_kb: str = "12000") -> None:
        self.ip = "192.168.0.1"
        self.user = "admin"
        self.port = 22
        self.password = None
        self.probe_stdout = probe_stdout
        self.overlay_free_kb = overlay_free_kb
        self.uploaded_paths = []
        self.commands = []

    def tcp_probe(self, port: int, timeout: float = 1.5) -> bool:
        return port in (22, 80, 443)

    def http_probe(self, path: str, https: bool = False, timeout: float = 4.0):
        if path == "/cgi-bin/luci/":
            return 403, "<!DOCTYPE html><title>OpenWrt - LuCI</title>"
        if path == "/api/sms/status":
            return 401, '{"error":"Authentication required"}'
        return 404, ""

    def host_key_fingerprint(self):
        return "2048 SHA256:TEST_FINGERPRINT 192.168.0.1 (RSA)"

    def upload_file(self, local_path: pathlib.Path, remote_path: str, mode: str = "0644", normalize_lf: bool = True) -> str:
        self.uploaded_paths.append(remote_path)
        return "deadbeef"

    def run(self, remote_cmd: str, stdin_bytes=None, timeout: int = 30, retries: int = 1, batch_mode: bool = False) -> SSHResult:
        self.commands.append(remote_cmd)
        if "OPENWRT_RELEASE" in remote_cmd:
            return SSHResult(0, self.probe_stdout, "")
        if "odu_deploy_runner.sh" in remote_cmd and "STARTED" in remote_cmd:
            return SSHResult(0, "STARTED\n", "")
        if "cat /tmp/.odu_deploy.done" in remote_cmd:
            return SSHResult(0, "DONE:0\n", "")
        if "cat /tmp/.odu_deploy.log" in remote_cmd:
            return SSHResult(0, "[+] Checking OpenWrt LuCI & SMS runtime components...\n", "")
        if "sh -s" in remote_cmd and "odu_sw_inspect" in remote_cmd:
            return SSHResult(0, "VLAN 1 ports 0 1 5\n", "")
        if "sh -s" in remote_cmd and stdin_bytes and b"Checking OpenWrt LuCI" in stdin_bytes:
            return SSHResult(0, "[+] Checking OpenWrt LuCI & SMS runtime components...\n", "")
        if "sh -s" in remote_cmd:
            return SSHResult(0, "BACKUP_ARCHIVE=/tmp/odu_backup_mock.tar.gz\n", "")
        if "PORT_8443=" in remote_cmd:
            return SSHResult(0, "HAS_UHTTPD=1\nUHTTPD=1\nRPCD=1\nPORT_8443=1\n", "")
        if "echo SSH_OK" in remote_cmd:
            return SSHResult(0, "SSH_OK\n", "")
        if "df -Pk /overlay" in remote_cmd:
            return SSHResult(0, self.overlay_free_kb, "")
        if "FW_OUT_7547" in remote_cmd:
            return SSHResult(0, "EXEC_cm=1\nEXEC_ztr69=1\nEXEC_hachi=1\nFW_OUT_7547=1\nFW_WAN_7547=1\nSINKHOLE_DNS=6\n", "")
        if "ACTIVE_CCMNI" in remote_cmd:
            return SSHResult(0, "ACTIVE_CCMNI=ccmni2\nHAS_CLAT=1\nV4_DEF=default dev 464-clatd\nV6_DEF=default dev ccmni2\nPING_V4=1\nPING_V6=1\nDNS_OK=1\n", "")
        if "SMSD=" in remote_cmd:
            return SSHResult(0, 'SMSD=1\nAT_SOCK=1\nDB_EXISTS=1\n{"connected":true,"ready":true,"ims_registered":true,"counts":{"total":2}}\n', "")
        if "INTERFACES & ROUTES" in remote_cmd:
            return SSHResult(0, "IMEI=123456789012345\ninet6 2409:40e2:111:222::1/64\n", "")
        return SSHResult(0, "OK\n", "")

    def run_bytes(self, remote_cmd: str, timeout: int = 60):
        buf = io.BytesIO()
        with tarfile.open(fileobj=buf, mode="w:gz") as tf:
            data = b"config uhttpd 'main'\n"
            ti = tarfile.TarInfo(name="odu_backup_mock/files/etc/config/uhttpd")
            ti.size = len(data)
            tf.addfile(ti, io.BytesIO(data))
        return 0, buf.getvalue(), ""


EXACT_PROBE = (
    "ARCH=aarch64\nKERNEL=5.4.238\nMODEL=AOD4101ZYR\n"
    "OPENWRT_RELEASE=21.02.7\nOPENWRT_REVISION=r16847-f8282da11e\n"
    "HAS_CCCI=1\nHAS_MIPC=1\n"
)


class TestCliIntegration(unittest.TestCase):
    def test_discover_and_verify_mock_exact(self) -> None:
        ft = FakeTransport(EXACT_PROBE)
        with patch.object(cli, "_transport_from_args", return_value=ft):
            self.assertEqual(cli.main(["discover"]), 0)
            self.assertEqual(cli.main(["verify"]), 0)

    def test_deploy_refuses_mismatched_hardware(self) -> None:
        ft = FakeTransport("ARCH=aarch64\nMODEL=JRDU4311\nHAS_CCCI=1\nHAS_MIPC=1\n")
        with patch.object(cli, "_transport_from_args", return_value=ft):
            self.assertEqual(cli.main(["deploy"]), 3)

    def test_deploy_dry_run_default_makes_no_writes(self) -> None:
        ft = FakeTransport(EXACT_PROBE)
        with patch.object(cli, "_transport_from_args", return_value=ft):
            rc = cli.main(["deploy"])
            self.assertEqual(rc, 0)
            self.assertEqual(ft.uploaded_paths, [])

    def test_deploy_apply_performs_backup_and_upload(self) -> None:
        ft = FakeTransport(EXACT_PROBE)
        with tempfile.TemporaryDirectory() as td:
            # Verify full apply pipeline up to tar upload using isolated temporary backup directory
            with patch.object(cli, "_transport_from_args", return_value=ft), patch(
                "odu_manager.cli.create_backup",
                return_value={"archive_path": str(pathlib.Path(td) / "b.tar.gz"), "member_count": 1},
            ):
                rc = cli.main(["deploy", "--apply"])
                self.assertEqual(rc, 0)
                self.assertTrue(any("odu_sw_inspect" in cmd for cmd in ft.commands))
                self.assertTrue(any("tar -xf - -C /" in cmd for cmd in ft.commands))

    def test_all_packaged_manifest_sources_exist(self) -> None:
        from luci.deployer import get_luci_manifest
        from network.manager import CORE_DEVICE_MANIFEST
        from sms.gateway import SMS_GATEWAY_MANIFEST

        for rel_src, _, _ in list(CORE_DEVICE_MANIFEST) + list(get_luci_manifest()) + list(SMS_GATEWAY_MANIFEST):
            self.assertTrue((ROOT / rel_src).is_file(), f"Missing manifest source: {rel_src}")

    def test_json_configs_valid(self) -> None:
        for p in (ROOT / "scripts" / "device" / "luci").glob("*.json"):
            data = json.loads(p.read_text(encoding="utf-8"))
            self.assertIsInstance(data, dict)

    def test_airtel_auto_batch_launcher_present(self) -> None:
        bat = ROOT / "airtel_AOD4101ZY.bat"
        self.assertTrue(bat.is_file())
        raw = bat.read_bytes()
        self.assertIn(b"\r\n", raw, "Windows .bat files must use CRLF line endings")
        txt = raw.decode("utf-8")
        self.assertIn("odu.py", txt)
        self.assertIn(" auto", txt)

    def test_standalone_bat_matches_generator_and_crlf(self) -> None:
        import importlib.util

        gen_path = ROOT / "scripts" / "windows" / "build_standalone_bat.py"
        spec = importlib.util.spec_from_file_location("build_standalone_bat", gen_path)
        assert spec and spec.loader
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)

        solo = ROOT / "airtel_AOD4101ZY_standalone.bat"
        self.assertTrue(solo.is_file())
        raw = solo.read_bytes()
        self.assertIn(b"\r\n", raw, "Standalone .bat must use CRLF line endings")
        self.assertEqual(raw.decode("utf-8"), mod.render_standalone_bat())

    def test_transport_askpass_special_chars_and_cleanup(self) -> None:
        secret = "P@ss%&!^$123"
        tr = OduTransport(ip="192.168.0.1", password=secret)
        ask_path = None
        with tr._askpass_env() as env:
            self.assertEqual(env["SSH_ASKPASS_REQUIRE"], "force")
            self.assertEqual(env["ODU_ASKPASS_SECRET"], secret)
            ask_path = pathlib.Path(env["SSH_ASKPASS"])
            self.assertTrue(ask_path.exists())
            out = subprocess.check_output([str(ask_path)], env=env)
            self.assertEqual(out.decode("utf-8").strip("\r\n"), secret)
        self.assertFalse(ask_path.exists())

    def test_auto_command_prompts_password_once(self) -> None:
        ft = FakeTransport(EXACT_PROBE)
        ft.password = None

        def run_side(remote_cmd, stdin_bytes=None, timeout=30, retries=1, batch_mode=False):
            if batch_mode and "echo SSH_OK" in remote_cmd:
                return SSHResult(255, "", "Permission denied")
            return FakeTransport.run(ft, remote_cmd, stdin_bytes, timeout, retries, batch_mode)

        with tempfile.TemporaryDirectory() as td, patch.object(cli, "_transport_from_args", return_value=ft), patch(
            "odu_manager.cli.sys.stdin.isatty", return_value=True
        ), patch("odu_manager.cli.getpass.getpass", return_value="mock_pw") as gp, patch(
            "odu_manager.cli.create_backup",
            return_value={"archive_path": str(pathlib.Path(td) / "b.tar.gz"), "member_count": 1},
        ), patch("odu_manager.cli.time.sleep", return_value=None):
            with patch.object(ft, "run", side_effect=run_side):
                rc = cli.main(["auto", "--yes"])
        self.assertEqual(rc, 0)
        self.assertEqual(gp.call_count, 1)
        self.assertEqual(ft.password, "mock_pw")

    def test_deploy_recovers_from_transient_ssh_disconnect(self) -> None:
        ft = FakeTransport(EXACT_PROBE)
        poll_calls = {"n": 0}

        def run_side(remote_cmd, stdin_bytes=None, timeout=30, retries=1, batch_mode=False):
            if "cat /tmp/.odu_deploy.done" in remote_cmd:
                poll_calls["n"] += 1
                if poll_calls["n"] == 1:
                    return SSHResult(255, "", "client_loop: send disconnect: Connection reset")
                if poll_calls["n"] == 2:
                    raise TimeoutError("transient bounce")
                return SSHResult(0, "DONE:0\n", "")
            return FakeTransport.run(ft, remote_cmd, stdin_bytes, timeout, retries, batch_mode)

        with tempfile.TemporaryDirectory() as td, patch.object(cli, "_transport_from_args", return_value=ft), patch(
            "odu_manager.cli.create_backup",
            return_value={"archive_path": str(pathlib.Path(td) / "b.tar.gz"), "member_count": 1},
        ), patch("odu_manager.cli.time.sleep", return_value=None), patch.object(ft, "run", side_effect=run_side):
            rc = cli.main(["--password", "pw", "auto", "--yes"])
        self.assertEqual(rc, 0)
        self.assertEqual(poll_calls["n"], 3)

    def test_transport_retries_transient_255(self) -> None:
        tr = OduTransport(ip="192.168.0.1")
        calls = {"n": 0}

        def fake_subproc(*args, **kwargs):
            calls["n"] += 1
            if calls["n"] == 1:
                return subprocess.CompletedProcess(args[0], 255, b"", b"client_loop: send disconnect: Connection reset")
            return subprocess.CompletedProcess(args[0], 0, b"OK\n", b"")

        with patch("odu_manager.transport.subprocess.run", side_effect=fake_subproc), patch(
            "odu_manager.transport.time.sleep", return_value=None
        ):
            res = tr.run("echo OK", retries=1)
        self.assertEqual(res.returncode, 0)
        self.assertEqual(calls["n"], 2)

    def test_verify_stock_without_uhttpd_succeeds_cleanly(self) -> None:
        ft = FakeTransport(EXACT_PROBE)

        def run_side(remote_cmd, stdin_bytes=None, timeout=30, retries=1, batch_mode=False):
            if "OPENWRT_RELEASE" not in remote_cmd and "PORT_8443=" in remote_cmd:
                return SSHResult(0, "HAS_UHTTPD=0\nUHTTPD=0\nRPCD=0\nPORT_8443=0\n", "")
            if "OPENWRT_RELEASE" not in remote_cmd and "DB_EXISTS=" in remote_cmd:
                return SSHResult(0, "SMSD=0\nAT_SOCK=0\nDB_EXISTS=0\nCGI_AUTH=0\n{}\n", "")
            return FakeTransport.run(ft, remote_cmd, stdin_bytes, timeout, retries, batch_mode)

        with patch.object(cli, "_transport_from_args", return_value=ft), patch.object(
            ft, "http_probe", return_value=(404, "Not Found")
        ), patch.object(ft, "run", side_effect=run_side):
            rc = cli.main(["verify"])
        self.assertEqual(rc, 0)

    def test_verify_stock_mini_httpd_with_active_smsd_succeeds(self) -> None:
        ft = FakeTransport(EXACT_PROBE)

        def run_side(remote_cmd, stdin_bytes=None, timeout=30, retries=1, batch_mode=False):
            if "OPENWRT_RELEASE" not in remote_cmd and "PORT_8443=" in remote_cmd:
                return SSHResult(0, "HAS_UHTTPD=0\nUHTTPD=0\nRPCD=1\nPORT_8443=0\n", "")
            if "OPENWRT_RELEASE" not in remote_cmd and "DB_EXISTS=" in remote_cmd:
                return SSHResult(0, 'SMSD=1\nAT_SOCK=1\nDB_EXISTS=1\nCGI_AUTH=1\n{"connected":true,"ready":true,"ims_registered":false,"counts":{"total":0}}\n', "")
            return FakeTransport.run(ft, remote_cmd, stdin_bytes, timeout, retries, batch_mode)

        with patch.object(cli, "_transport_from_args", return_value=ft), patch.object(
            ft, "http_probe", return_value=(404, "Not Found")
        ), patch.object(ft, "run", side_effect=run_side):
            rc = cli.main(["verify"])
        self.assertEqual(rc, 0)

    def test_diagnostics_redacts_before_save(self) -> None:
        ft = FakeTransport(EXACT_PROBE)
        with tempfile.TemporaryDirectory() as td:
            fake_root = pathlib.Path(td)
            with patch.object(cli, "_transport_from_args", return_value=ft), patch.object(cli, "REPO_ROOT", fake_root):
                rc = cli.main(["diagnostics"])
                self.assertEqual(rc, 0)
                diag_files = list((fake_root / "diagnostics").glob("odu_diag_*.txt"))
                self.assertEqual(len(diag_files), 1)
                txt = diag_files[0].read_text(encoding="utf-8")
                self.assertNotIn("123456789012345", txt)
                self.assertNotIn("2409:40e2:111:222::1", txt)

    def test_backup_and_rollback_cycle(self) -> None:
        ft = FakeTransport(EXACT_PROBE)
        with tempfile.TemporaryDirectory() as td:
            bdir = pathlib.Path(td) / "backups"
            res = create_backup(ft, ROOT, backups_dir=bdir)
            self.assertEqual(res["status"], "VERIFIED")
            arc = pathlib.Path(str(res["archive_path"]))
            self.assertTrue(arc.is_file())
            self.assertTrue(pathlib.Path(str(res["manifest_path"])).is_file())

            rb_dry = rollback_backup(ft, ROOT, arc, dry_run=True)
            self.assertTrue(rb_dry["dry_run"])

            rb_live = rollback_backup(ft, ROOT, arc, remove_sms=True, dry_run=False)
            self.assertEqual(rb_live["status"], "ROLLED_BACK")
            self.assertIn("/tmp/restore_odu.sh", ft.uploaded_paths)

    def test_missing_ssh_dependency_doctor(self) -> None:
        ft = FakeTransport(EXACT_PROBE)
        with patch.object(cli, "_transport_from_args", return_value=ft), patch(
            "odu_manager.cli.shutil.which", return_value=None
        ):
            self.assertEqual(cli.main(["doctor"]), 1)

    def test_transport_timeout_raises_timeout_error(self) -> None:
        tr = OduTransport(ip="192.0.2.1", connect_timeout=1)
        with patch(
            "odu_manager.transport.subprocess.run",
            side_effect=subprocess.TimeoutExpired(cmd="ssh", timeout=1),
        ):
            with self.assertRaises(TimeoutError):
                tr.run("echo hi", timeout=1, retries=0)

    def test_mock_stock_webui_ssh_unlock_flow(self) -> None:
        login_html = (ROOT / "tests" / "fixtures" / "login_sample.html").read_text(encoding="utf-8")
        ssh_html = (ROOT / "tests" / "fixtures" / "remmagssh_sample.html").read_text(encoding="utf-8")
        seen_posts = []

        class MockHandler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path.startswith("/cgi-bin/login.cgi"):
                    self.send_response(200)
                    self.send_header("Set-Cookie", "csrftoken=mock_csrf")
                    self.end_headers()
                    self.wfile.write(login_html.encode("utf-8"))
                elif self.path.startswith("/cgi-bin/RemMagSSH.cgi"):
                    self.send_response(200)
                    self.end_headers()
                    self.wfile.write(ssh_html.encode("utf-8"))
                else:
                    self.send_response(404)
                    self.end_headers()

            def do_POST(self):
                length = int(self.headers.get("Content-Length", "0"))
                body = self.rfile.read(length).decode("utf-8")
                seen_posts.append((self.path, body))
                if self.path.startswith("/cgi-bin/login.cgi"):
                    self.send_response(200)
                    self.send_header("Set-Cookie", "COOKIE_SESSION_KEY=mock_sess_123")
                    self.end_headers()
                    self.wfile.write(b"OK")
                else:
                    self.send_response(200)
                    self.end_headers()
                    self.wfile.write(b"Saved")

            def log_message(self, format, *args):
                return

        srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), MockHandler)
        t = threading.Thread(target=srv.serve_forever, daemon=True)
        t.start()
        try:
            port = srv.server_address[1]
            with patch("device.ssh_unlock.check_port", return_value=(True, "SSH-2.0-dropbear")):
                res = enable_lan_ssh(ip=f"127.0.0.1:{port}", password="test_only_password", dry_run=False)
            self.assertEqual(res["http_status"], 200)
            self.assertTrue(res["ssh_open"])
            self.assertTrue(any("SSHAccessInterface=LAN" in body for _, body in seen_posts))
            self.assertTrue(any("RemMagSSH_H=1" in body for _, body in seen_posts))
        finally:
            srv.shutdown()
            srv.server_close()

    def test_transport_cmdsh_exec_fallback_to_ssh_t(self) -> None:
        tr = OduTransport(ip="tunnel.example.invalid", port=37779, lan_ip="192.168.0.1", connect_timeout=1)
        calls = []

        def fake_subproc(cmd, **kwargs):
            calls.append(cmd)
            if "-T" not in cmd:
                return subprocess.CompletedProcess(cmd, 255, b"", b"exec request failed on channel 0\r\n")
            stdin_txt = kwargs["input"].decode("utf-8")
            s_tok = [ln.split("'")[1] for ln in stdin_txt.splitlines() if ln.startswith("printf '__ODU_S_")][0]
            e_tok = s_tok.replace("_S_", "_E_")
            out = f"Banner\n{s_tok}\nHELLO_OK\n\n{e_tok}:0\n".encode("utf-8")
            return subprocess.CompletedProcess(cmd, 0, out, b"")

        with patch("odu_manager.transport.subprocess.run", side_effect=fake_subproc):
            res = tr.run("echo HELLO_OK", timeout=5, retries=0)
        self.assertEqual(res.returncode, 0)
        self.assertIn("HELLO_OK", res.stdout)
        self.assertTrue(tr._use_tty_shell)
        self.assertTrue(any("-T" in c for c in calls))

    def test_standalone_bat_powershell_ast_and_malformed_http_and_ssh_tty_fallback(self) -> None:
        ps_exe = shutil.which("powershell.exe") or shutil.which("powershell")
        if not ps_exe:
            self.skipTest("Windows PowerShell not available in this environment")

        bat_text = (ROOT / "airtel_AOD4101ZY_standalone.bat").read_text(encoding="utf-8")
        marker = "# ===POWERSHELL_PAYLOAD_BEGIN==="
        self.assertIn(marker, bat_text)
        ps_code = bat_text.split(marker, 1)[1]

        sid_val = "TESTSID98765"
        pw_val = "MockPass42!"
        expected_hash = hashlib.md5(f"{pw_val}:{sid_val}".encode("utf-8")).hexdigest()
        captured_posts = []
        stop_evt = threading.Event()

        def handle_conn(conn: socket.socket) -> None:
            try:
                conn.settimeout(3.0)
                data = b""
                while b"\r\n\r\n" not in data:
                    chunk = conn.recv(4096)
                    if not chunk:
                        break
                    data += chunk
                hdr, _, rest = data.partition(b"\r\n\r\n")
                req_line = hdr.split(b"\r\n")[0].decode("ascii", "replace")
                cl = 0
                for ln in hdr.split(b"\r\n")[1:]:
                    if ln.lower().startswith(b"content-length:"):
                        cl = int(ln.split(b":", 1)[1].strip())
                while len(rest) < cl:
                    chunk = conn.recv(4096)
                    if not chunk:
                        break
                    rest += chunk
                body_str = rest[:cl].decode("utf-8", "replace")

                if req_line.startswith("GET /cgi-bin/login.cgi "):
                    raw = (
                        "HTTP/1.1 302 Found\r\n"
                        "Bad Header Name: redirect\r\n"
                        "Location: /cgi-bin/login_real.cgi\r\n"
                        "Content-Length: 0\r\n\r\n"
                    )
                elif req_line.startswith("GET /cgi-bin/login_real.cgi "):
                    html = f'<html><input type="hidden" id="id_SID_Reference" value="{sid_val}"></html>'
                    raw = (
                        "HTTP/1.1 200 OK\r\n"
                        "Bad Header Name: breaks HttpWebRequest\r\n"
                        "X-Weird[Key]: invalid-rfc\r\n"
                        f"Content-Length: {len(html)}\r\n"
                        "Content-Type: text/html\r\n\r\n" + html
                    )
                elif req_line.startswith("POST /cgi-bin/login.cgi "):
                    captured_posts.append(("login", body_str))
                    if f"LoginPasswordValue={expected_hash}" in body_str:
                        raw = (
                            "HTTP/1.1 200 OK\r\n"
                            "Invalid Space Header: cgi\r\n"
                            "Set-Cookie: COOKIE_SESSION_KEY=MOCKSESS999; path=/\r\n"
                            "Content-Length: 2\r\n\r\nOK"
                        )
                    else:
                        raw = "HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\nFAIL"
                elif req_line.startswith("GET /cgi-bin/RemMagSSH.cgi "):
                    form = (
                        '<form name="RemMagSSH">'
                        '<select name="SSHAccessInterface">'
                        '<option value="LAN/WAN">LAN/WAN</option>'
                        '<option value="LAN" selected>LAN</option>'
                        "</select>"
                        '<input type="text" name="SSHservicePort" value="22">'
                        '<input type="hidden" name="RemMagSSH_H" value="0">'
                        "</form>"
                    )
                    raw = (
                        "HTTP/1.1 200 OK\r\n"
                        "Another Bad Header: cgi\r\n"
                        f"Content-Length: {len(form)}\r\n\r\n" + form
                    )
                elif req_line.startswith("POST /cgi-bin/RemMagSSH.cgi "):
                    captured_posts.append(("RemMagSSH", body_str))
                    raw = "HTTP/1.1 200 OK\r\nBad Header: zyxel\r\nContent-Length: 2\r\n\r\nOK"
                else:
                    raw = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n"
                conn.sendall(raw.encode("utf-8"))
            finally:
                conn.close()

        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.bind(("127.0.0.1", 0))
        srv.listen(8)
        srv.settimeout(0.2)
        port = srv.getsockname()[1]

        def serve() -> None:
            while not stop_evt.is_set():
                try:
                    c, _ = srv.accept()
                except socket.timeout:
                    continue
                except OSError:
                    break
                handle_conn(c)

        t = threading.Thread(target=serve, daemon=True)
        t.start()
        try:
            with tempfile.TemporaryDirectory() as td:
                ps_file = pathlib.Path(td) / "payload.ps1"
                ps_file.write_text(ps_code, encoding="utf-8")

                fake_ssh_py = pathlib.Path(td) / "fake_ssh.py"
                fake_ssh_py.write_text(
                    "\n".join(
                        [
                            "import sys",
                            "args = sys.argv[1:]",
                            "if '-T' not in args:",
                            "    sys.stderr.write('exec request failed on channel 0\\n')",
                            "    sys.exit(255)",
                            "stdin_txt = sys.stdin.read()",
                            "s_tok = [ln.split(\"'\")[1] for ln in stdin_txt.splitlines() if ln.startswith(\"printf '__ODU_S_\")][0].rstrip('\\\\n')",
                            "e_tok = s_tok.replace('_S_', '_E_')",
                            "sys.stdout.write(f'Banner\\n{s_tok}\\nTTY_FALLBACK_OK\\n\\n{e_tok}:0\\n')",
                            "sys.exit(0)",
                        ]
                    ),
                    encoding="utf-8",
                )
                fake_ssh_cmd = pathlib.Path(td) / "fake_ssh.cmd"
                fake_ssh_cmd.write_text(f'@echo off\r\n"{sys.executable}" "{fake_ssh_py}" %*\r\n', encoding="ascii")

                func_start = ps_code.index("function Test-TcpPort")
                func_end = ps_code.index("function Install-LuciViaPcRelay")
                funcs_ps = ps_code[func_start:func_end]
                harness_file = pathlib.Path(td) / "harness.ps1"
                harness_file.write_text(
                    "\n".join(
                        [
                            "$errors = $null; $tokens = $null",
                            f"[void][System.Management.Automation.Language.Parser]::ParseFile('{ps_file}', [ref]$tokens, [ref]$errors)",
                            'Write-Output ("PARSE_ERRORS=" + $errors.Count)',
                            'foreach ($e in $errors) { Write-Output ($e.Extent.StartLineNumber.ToString() + ": " + $e.Message) }',
                            f'$Ip = "127.0.0.1:{port}"',
                            '$User = "admin"; $SshPort = 22',
                            f'$KnownHosts = "{td}\\kh"',
                            f'$script:ActivePassword = "{pw_val}"',
                            funcs_ps,
                            'Enable-LanSshViaWebUi "http"',
                            '$pr = Invoke-HttpProbe "/cgi-bin/login_real.cgi" $false',
                            'Write-Output ("PROBE_CODE=" + $pr.Code)',
                            f'function Get-Command([string]$Name, $ErrorAction) {{ if ($Name -eq "ssh") {{ return @{{ Source = "{fake_ssh_cmd}" }} }} Microsoft.PowerShell.Core\\Get-Command @PSBoundParameters }}',
                            '$res = Invoke-OduSsh "echo hi" -Retries 0',
                            'Write-Output ("SSH_FALLBACK=" + $res.Code + ":" + $res.Stdout.Trim() + ":TTY=" + $script:UseTtyShell)',
                        ]
                    ),
                    encoding="utf-8",
                )
                proc = subprocess.run(
                    [ps_exe, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(harness_file)],
                    capture_output=True,
                    text=True,
                    timeout=30,
                )
            self.assertEqual(proc.returncode, 0, msg=f"STDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}")
            self.assertIn("PARSE_ERRORS=0", proc.stdout)
            self.assertIn("PROBE_CODE=200", proc.stdout)
            self.assertIn("SSH_FALLBACK=0:TTY_FALLBACK_OK:TTY=True", proc.stdout)
            self.assertTrue(
                any(k == "RemMagSSH" and "SSHAccessInterface=LAN" in body and "RemMagSSH_H=1" in body for k, body in captured_posts)
            )
        finally:
            stop_evt.set()
            srv.close()
            t.join(timeout=2.0)

    def test_python_ssh_unlock_tolerates_malformed_http_headers(self) -> None:
        sid_val = "PYSID777"
        pw_val = "SerialPw88!"
        expected_hash = hashlib.md5(f"{pw_val}:{sid_val}".encode("utf-8")).hexdigest()
        captured_posts = []
        stop_evt = threading.Event()

        def handle_conn(conn: socket.socket) -> None:
            try:
                conn.settimeout(3.0)
                data = b""
                while b"\r\n\r\n" not in data:
                    chunk = conn.recv(4096)
                    if not chunk:
                        break
                    data += chunk
                hdr, _, rest = data.partition(b"\r\n\r\n")
                req_line = hdr.split(b"\r\n")[0].decode("ascii", "replace")
                cl = 0
                for ln in hdr.split(b"\r\n")[1:]:
                    if ln.lower().startswith(b"content-length:"):
                        cl = int(ln.split(b":", 1)[1].strip())
                while len(rest) < cl:
                    chunk = conn.recv(4096)
                    if not chunk:
                        break
                    rest += chunk
                body_str = rest[:cl].decode("utf-8", "replace")
                if req_line.startswith("GET /cgi-bin/login.cgi "):
                    html = f'<html><input type="hidden" id="id_SID_Reference" value="{sid_val}"></html>'
                    raw = f"HTTP/1.1 200 OK\r\nBad Header Space: zyxel\r\nContent-Length: {len(html)}\r\n\r\n{html}"
                elif req_line.startswith("POST /cgi-bin/login.cgi "):
                    captured_posts.append(("login", body_str))
                    if f"LoginPasswordValue={expected_hash}" in body_str:
                        raw = "HTTP/1.1 200 OK\r\nBad Header Space: ok\r\nSet-Cookie: COOKIE_SESSION_KEY=PYSESS1; path=/\r\nContent-Length: 2\r\n\r\nOK"
                    else:
                        raw = "HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\nFAIL"
                elif req_line.startswith("GET /cgi-bin/RemMagSSH.cgi "):
                    form = '<form name="RemMagSSH"><select name="SSHAccessInterface"><option value="LAN" selected>LAN</option></select><input type="text" name="SSHservicePort" value="22"></form>'
                    raw = f"HTTP/1.1 200 OK\r\nWeird[Hdr]: 1\r\nContent-Length: {len(form)}\r\n\r\n{form}"
                else:
                    captured_posts.append(("RemMagSSH", body_str))
                    raw = "HTTP/1.1 200 OK\r\nBad Header: ok\r\nContent-Length: 2\r\n\r\nOK"
                conn.sendall(raw.encode("utf-8"))
            finally:
                conn.close()

        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.bind(("127.0.0.1", 0))
        srv.listen(8)
        srv.settimeout(0.2)
        port = srv.getsockname()[1]

        def serve() -> None:
            while not stop_evt.is_set():
                try:
                    c, _ = srv.accept()
                except socket.timeout:
                    continue
                except OSError:
                    break
                handle_conn(c)

        t = threading.Thread(target=serve, daemon=True)
        t.start()
        try:
            with patch("device.ssh_unlock.check_port", return_value=(True, "SSH-2.0-dropbear")):
                res = enable_lan_ssh(ip=f"127.0.0.1:{port}", password=pw_val, dry_run=False)
            self.assertEqual(res["http_status"], 200)
            self.assertTrue(res["ssh_open"])
            self.assertTrue(any(k == "RemMagSSH" and "SSHAccessInterface=LAN" in body for k, body in captured_posts))
        finally:
            stop_evt.set()
            srv.close()
            t.join(timeout=2.0)

    def test_standalone_exe_interactive_prompts_defaults(self) -> None:
        import odu_manager.standalone_exe as standalone_exe

        called = {}

        def fake_cli_main(argv):
            called["argv"] = argv
            return 0

        with patch("odu_manager.standalone_exe._prompt_text", side_effect=["192.168.0.1", "1"]), patch(
            "odu_manager.standalone_exe._prompt_password", return_value="SERIAL123"
        ), patch("odu_manager.standalone_exe._pause_if_interactive"), patch.object(
            cli, "main", side_effect=fake_cli_main
        ):
            rc = standalone_exe.main([])
        self.assertEqual(rc, 0)
        self.assertEqual(
            called["argv"],
            ["--ip", "192.168.0.1", "--user", "admin", "--password", "SERIAL123", "auto", "--sim", "1", "--yes"],
        )


if __name__ == "__main__":
    unittest.main()
