"""Authorized LAN-only SSH unlock via stock Zyxel RemMagSSH.cgi WebUI (stdlib only)."""

from __future__ import annotations

import getpass
import hashlib
import http.cookiejar
import os
import re
import socket
import ssl
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser
from typing import Dict, Optional, Tuple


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


def _build_opener(https: bool):
    cj = http.cookiejar.CookieJar()
    handlers = [urllib.request.HTTPCookieProcessor(cj)]
    if https:
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        handlers.append(urllib.request.HTTPSHandler(context=ctx))
    return urllib.request.build_opener(*handlers), cj


def webui_login(opener, cj: http.cookiejar.CookieJar, ip: str, user: str, password: str, scheme: str = "http") -> Dict[str, str]:
    base = f"{scheme}://{ip}/cgi-bin"
    origin = f"{scheme}://{ip}"
    req = urllib.request.Request(
        f"{base}/login.cgi",
        headers={
            "User-Agent": "Mozilla/5.0",
            "Origin": origin,
            "Referer": f"{base}/login.cgi",
        },
        method="GET",
    )
    with opener.open(req, timeout=10) as resp:
        html = resp.read().decode("utf-8", errors="replace")

    csrf = next((c.value for c in cj if c.name == "csrftoken"), "")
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
    post_req = urllib.request.Request(f"{base}/login.cgi", data=payload, headers=ajax_headers, method="POST")
    with opener.open(post_req, timeout=10) as resp:
        post_text = resp.read().decode("utf-8", errors="replace")

    session_key = next((c.value for c in cj if c.name == "COOKIE_SESSION_KEY"), "")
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
    if csrf:
        ajax_headers["Cookie"] = f"csrftoken={csrf}; COOKIE_SESSION_KEY={session_key}"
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

    opener, cj = _build_opener(https=https)
    headers = webui_login(opener, cj, ip, user, password or "", scheme=scheme)

    get_req = urllib.request.Request(page_url, headers={"User-Agent": "Mozilla/5.0", "Referer": headers["Referer"]})
    with opener.open(get_req, timeout=10) as resp:
        before_html = resp.read().decode("utf-8", errors="replace")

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
    post_req = urllib.request.Request(page_url, data=post_data, headers=headers, method="POST")
    with opener.open(post_req, timeout=10) as resp:
        status_code = resp.status

    port_open, banner = check_port(ip, port)
    return {
        "dry_run": False,
        "http_status": status_code,
        "ssh_open": port_open,
        "ssh_banner": banner,
        "interface": interface,
        "port": port,
    }
