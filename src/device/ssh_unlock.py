"""Authorized LAN-only SSH unlock via stock Zyxel RemMagSSH.cgi WebUI (stdlib only)."""

from __future__ import annotations

import getpass
import hashlib
import os
import re
import socket
import ssl
import urllib.parse
from html.parser import HTMLParser
from typing import Dict, List, Optional, Tuple


class _TolerantHttpSession:
    """Raw HTTP/1.1 client that tolerates non-RFC Zyxel mini_httpd CGI response headers."""

    def __init__(self, timeout: float = 10.0) -> None:
        self.timeout = timeout
        self.cookies: Dict[str, str] = {}

    @staticmethod
    def _decode_chunked(raw: bytes) -> bytes:
        out = bytearray()
        pos = 0
        while pos < len(raw):
            end = raw.find(b"\r\n", pos)
            if end < 0:
                break
            sz_tok = raw[pos:end].split(b";", 1)[0].strip()
            try:
                sz = int(sz_tok, 16)
            except ValueError:
                break
            pos = end + 2
            if sz == 0:
                break
            out.extend(raw[pos : pos + sz])
            pos += sz + 2
        return bytes(out)

    def _single_request(
        self,
        method: str,
        url: str,
        headers: Optional[Dict[str, str]] = None,
        data: Optional[bytes] = None,
    ) -> Tuple[int, Dict[str, str], str]:
        parsed = urllib.parse.urlsplit(url)
        use_tls = parsed.scheme.lower() == "https"
        host = parsed.hostname or "127.0.0.1"
        port = parsed.port or (443 if use_tls else 80)
        authority = parsed.netloc
        path = parsed.path or "/"
        if parsed.query:
            path = f"{path}?{parsed.query}"

        req_hdrs: Dict[str, str] = {
            "Host": authority,
            "User-Agent": "Mozilla/5.0",
            "Connection": "close",
        }
        if headers:
            for k, v in headers.items():
                if k.lower() != "cookie":
                    req_hdrs[k] = v
        if self.cookies:
            req_hdrs["Cookie"] = "; ".join(f"{k}={v}" for k, v in self.cookies.items())
        if data is not None:
            req_hdrs.setdefault("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
            req_hdrs["Content-Length"] = str(len(data))

        lines = [f"{method} {path} HTTP/1.1"] + [f"{k}: {v}" for k, v in req_hdrs.items()] + ["", ""]
        wire = "\r\n".join(lines).encode("ascii", errors="replace")
        if data:
            wire += data

        with socket.create_connection((host, port), timeout=self.timeout) as raw_sock:
            raw_sock.settimeout(self.timeout)
            sock: socket.socket = raw_sock
            if use_tls:
                ctx = ssl.create_default_context()
                ctx.check_hostname = False
                ctx.verify_mode = ssl.CERT_NONE
                sock = ctx.wrap_socket(raw_sock, server_hostname=host)
            try:
                sock.sendall(wire)
                buf = bytearray()
                hdr_end = -1
                sep_len = 4
                content_len: Optional[int] = None
                is_chunked = False
                while True:
                    try:
                        chunk = sock.recv(8192)
                    except socket.timeout:
                        if buf:
                            break
                        raise
                    if not chunk:
                        break
                    buf.extend(chunk)
                    if hdr_end < 0:
                        idx = buf.find(b"\r\n\r\n")
                        if idx >= 0:
                            hdr_end = idx
                            sep_len = 4
                        else:
                            idx2 = buf.find(b"\n\n")
                            if idx2 >= 0:
                                hdr_end = idx2
                                sep_len = 2
                        if hdr_end >= 0:
                            pre = bytes(buf[:hdr_end]).decode("latin-1", errors="replace")
                            m_te = re.search(r"(?im)^transfer-encoding:\s*[^\r\n]*chunked", pre)
                            m_cl = re.search(r"(?im)^content-length:\s*(\d+)", pre)
                            if m_te:
                                is_chunked = True
                            elif m_cl:
                                content_len = int(m_cl.group(1))
                    if hdr_end >= 0:
                        body_have = len(buf) - (hdr_end + sep_len)
                        if not is_chunked and content_len is not None and body_have >= content_len:
                            break
                        if is_chunked and buf.endswith(b"0\r\n\r\n"):
                            break
            finally:
                if use_tls:
                    sock.close()

        if hdr_end < 0:
            return 0, {}, bytes(buf).decode("utf-8", errors="replace")

        hdr_text = bytes(buf[:hdr_end]).decode("latin-1", errors="replace")
        body_bytes = bytes(buf[hdr_end + sep_len :])
        if not is_chunked and content_len is not None and len(body_bytes) > content_len:
            body_bytes = body_bytes[:content_len]

        hdr_lines: List[str] = hdr_text.splitlines()
        status_code = 0
        if hdr_lines:
            ms = re.match(r"^HTTP/\S+\s+(\d{3})", hdr_lines[0])
            if ms:
                status_code = int(ms.group(1))

        hdr_map: Dict[str, str] = {}
        for ln in hdr_lines[1:]:
            if ":" not in ln:
                continue
            hn, hv = ln.split(":", 1)
            hn_l = hn.strip().lower()
            hv_s = hv.strip()
            if hn_l == "set-cookie":
                nv = hv_s.split(";", 1)[0].strip()
                if "=" in nv:
                    ck, cv = nv.split("=", 1)
                    self.cookies[ck.strip()] = cv.strip()
            hdr_map[hn_l] = hv_s

        if is_chunked:
            body_bytes = self._decode_chunked(body_bytes)
        return status_code, hdr_map, body_bytes.decode("utf-8", errors="replace")

    def request(
        self,
        method: str,
        url: str,
        headers: Optional[Dict[str, str]] = None,
        data: Optional[bytes] = None,
    ) -> Tuple[int, Dict[str, str], str]:
        cur_method = method
        cur_url = url
        cur_data = data
        for _ in range(4):
            code, hdrs, body = self._single_request(cur_method, cur_url, headers=headers, data=cur_data)
            if code in (301, 302, 303, 307, 308) and hdrs.get("location"):
                cur_url = urllib.parse.urljoin(cur_url, hdrs["location"])
                if code in (301, 302, 303) and cur_method == "POST":
                    cur_method = "GET"
                    cur_data = None
                continue
            return code, hdrs, body
        return code, hdrs, body


class FormParser(HTMLParser):
    """Collect HTML form fields and select options as a browser submits them."""

    def __init__(self) -> None:
        super().__init__()
        self.forms: Dict[str, Dict[str, Dict[str, object]]] = {}
        self.cur: Optional[str] = None
        self.sel: Optional[str] = None

    def handle_starttag(self, tag: str, attrs) -> None:
        a = dict(attrs)
        if tag == "form":
            self.cur = a.get("name") or a.get("id") or f"form{len(self.forms)}"
            self.forms[self.cur] = {"fields": {}, "options": {}}
        elif self.cur is None:
            return
        elif tag == "input" and a.get("name"):
            t = (a.get("type") or "text").lower()
            if t in ("checkbox", "radio") and "checked" not in a:
                return
            if t in ("submit", "button", "image", "reset"):
                return
            self.forms[self.cur]["fields"][a["name"]] = a.get("value", "") or ""
        elif tag == "select" and a.get("name"):
            self.sel = a["name"]
            self.forms[self.cur]["options"][self.sel] = []
        elif tag == "option" and self.sel:
            val = a.get("value", "")
            opts = self.forms[self.cur]["options"][self.sel]
            assert isinstance(opts, list)
            opts.append(val)
            if "selected" in a:
                self.forms[self.cur]["fields"][self.sel] = val

    def handle_endtag(self, tag: str) -> None:
        if tag == "select" and self.sel and self.cur:
            f = self.forms[self.cur]
            opts = f["options"][self.sel]
            assert isinstance(opts, list)
            if self.sel not in f["fields"] and opts:
                f["fields"][self.sel] = opts[0]
            self.sel = None
        elif tag == "form":
            self.cur = None


def parse_ssh_form(html: str) -> Optional[Dict[str, object]]:
    parser = FormParser()
    parser.feed(html)
    if "RemMagSSH" in parser.forms:
        return parser.forms["RemMagSSH"]
    for form in parser.forms.values():
        if any("ssh" in k.lower() for k in form["fields"]):
            return form
    return None


def check_port(ip: str, port: int, timeout: float = 4.0) -> Tuple[bool, str]:
    try:
        with socket.create_connection((ip, port), timeout=timeout) as sock:
            sock.settimeout(timeout)
            try:
                banner = sock.recv(100).decode(errors="replace").strip()
            except socket.timeout:
                banner = ""
            return True, banner
    except OSError as exc:
        return False, str(exc)


def webui_login(sess: _TolerantHttpSession, ip: str, user: str, password: str, scheme: str = "http") -> Dict[str, str]:
    base = f"{scheme}://{ip}/cgi-bin"
    origin = f"{scheme}://{ip}"
    _, _, html = sess.request(
        "GET",
        f"{base}/login.cgi",
        headers={
            "User-Agent": "Mozilla/5.0",
            "Origin": origin,
            "Referer": f"{base}/login.cgi",
        },
    )

    m = re.search(r'id="id_SID_Reference"[^>]*value="([^"]+)"', html)
    if not m:
        raise RuntimeError("Could not locate login SID (id_SID_Reference) on login.cgi.")
    sid = m.group(1)

    pw_hash = hashlib.md5(f"{password}:{sid}".encode("utf-8")).hexdigest()
    payload = urllib.parse.urlencode(
        {
            "submitValue": "2",
            "LoginAccountValue": user,
            "LoginPasswordValue": pw_hash,
            "LoginSidValue": sid,
            "AURL": "login.cgi",
        }
    ).encode("utf-8")

    ajax_headers = {
        "User-Agent": "Mozilla/5.0",
        "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
        "X-Requested-With": "XMLHttpRequest",
        "Origin": origin,
        "Referer": f"{base}/login.cgi",
    }
    _, _, post_text = sess.request("POST", f"{base}/login.cgi", headers=ajax_headers, data=payload)

    session_key = sess.cookies.get("COOKIE_SESSION_KEY", "")
    if not session_key:
        auth_err = re.search(r'id="id_Auth_Error"[^>]*value="([^"]+)"', post_text)
        lock_time = re.search(r'id="id_Auth_LockTime"[^>]*value="([^"]+)"', post_text)
        chk_warn = re.search(r'id="id_Check_Warning"[^>]*value="([^"]+)"', post_text)
        if auth_err and auth_err.group(1) == "ON":
            secs = lock_time.group(1) if lock_time else "300"
            raise RuntimeError(f"Authentication locked out after failed attempts (wait {secs}s).")
        if chk_warn and chk_warn.group(1) in ("1", "2"):
            raise RuntimeError("Authentication failed (incorrect username or password).")
        raise RuntimeError("Authentication failed (wrong password or active session elsewhere).")

    ajax_headers["Referer"] = f"{base}/RemMagSSH.cgi"
    return ajax_headers


def enable_lan_ssh(
    ip: str = "192.168.0.1",
    user: str = "admin",
    password: Optional[str] = None,
    port: int = 22,
    interface: str = "LAN",
    https: bool = False,
    dump_only: bool = False,
    dry_run: bool = False,
) -> Dict[str, object]:
    """Authenticate to stock Airtel/Zyxel WebUI and enable LAN SSH via RemMagSSH.cgi."""
    if interface not in ("LAN", "Disable"):
        # Enforce repository policy: do not open SSH on WAN by default
        raise ValueError(f"Unsupported SSH interface '{interface}' (LAN-only permitted by security policy).")

    if not password:
        password = os.environ.get("AOD4101ZY_PASSWORD") or os.environ.get("ZYXEL_PASSWORD")
    if not password and not dry_run:
        password = getpass.getpass(f"WebUI admin password for {user}@{ip}: ")

    scheme = "https" if https else "http"
    page_url = f"{scheme}://{ip}/cgi-bin/RemMagSSH.cgi"

    if dry_run:
        return {
            "dry_run": True,
            "action": f"Would authenticate to {scheme}://{ip}/cgi-bin/login.cgi and POST SSHAccessInterface={interface}, SSHservicePort={port} to {page_url}",
        }

    sess = _TolerantHttpSession(timeout=10.0)
    headers = webui_login(sess, ip, user, password or "", scheme=scheme)

    _, _, before_html = sess.request("GET", page_url, headers={"User-Agent": "Mozilla/5.0", "Referer": headers["Referer"]})

    form = parse_ssh_form(before_html)
    if not form:
        raise RuntimeError("RemMagSSH form not found (device may already be running LuCI/OpenWrt WebUI without mini_httpd stock CGI).")

    fields = dict(form["fields"])  # type: ignore[arg-type]
    if dump_only:
        return {"dump_only": True, "fields": fields, "options": form["options"]}

    fields.update(
        {
            "SSHAccessInterface": interface,
            "SSHservicePort": str(port),
            "RemMagSSH_H": "1",
        }
    )
    post_data = urllib.parse.urlencode(fields).encode("utf-8")
    status_code, _, _ = sess.request("POST", page_url, headers=headers, data=post_data)

    port_open, banner = check_port(ip, port)
    return {
        "dry_run": False,
        "http_status": status_code,
        "ssh_open": port_open,
        "ssh_banner": banner,
        "interface": interface,
        "port": port,
    }
