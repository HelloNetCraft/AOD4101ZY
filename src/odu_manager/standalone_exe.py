"""Standalone Windows executable entrypoint for Airtel Zyxel NR7002 / AOD4101ZYR."""

from __future__ import annotations

import getpass
import pathlib
import sys
from typing import List, Optional

if getattr(sys, "frozen", False) and hasattr(sys, "_MEIPASS"):
    _SRC_DIR = pathlib.Path(getattr(sys, "_MEIPASS")) / "src"
else:
    _SRC_DIR = pathlib.Path(__file__).resolve().parents[1]

if str(_SRC_DIR) not in sys.path:
    sys.path.insert(0, str(_SRC_DIR))

import odu_manager.cli as cli  # noqa: E402


def _pause_if_interactive(had_args: bool) -> None:
    if not had_args and sys.stdin and sys.stdin.isatty():
        try:
            input("\nPress Enter to exit...")
        except EOFError:
            pass


def _prompt_text(prompt: str, default: str = "") -> str:
    try:
        raw = input(prompt).strip()
    except EOFError:
        return default
    return raw or default


def _prompt_password(prompt: str) -> str:
    try:
        if sys.stdin and sys.stdin.isatty():
            return getpass.getpass(prompt)
        return input(prompt).strip()
    except EOFError:
        return ""


def _interactive_main() -> int:
    print("============================================================================")
    print(" Airtel Zyxel NR7002 / AOD4101ZYR - OpenWrt, LuCI & SMS Installer (.exe)")
    print(" NOTE: Provided strictly for educational and hardware research purposes.")
    print("============================================================================")
    print("")

    ip = _prompt_text("Enter ODU IP address [192.168.0.1]: ", "192.168.0.1")
    pw = _prompt_password("Enter ODU Serial Number / admin password (e.g. AZYODC...): ")
    while not pw:
        print("Password / Serial Number cannot be empty.")
        pw = _prompt_password("Enter ODU Serial Number / admin password: ")

    sim = _prompt_text("SIM slot mode [1=Physical SIM, 0=eSIM, auto=Keep/Auto] [1]: ", "1").lower()
    if sim not in ("1", "0", "auto"):
        print(f"Invalid choice '{sim}'; defaulting to '1' (Physical SIM).")
        sim = "1"

    print("")
    rc = cli.main(["--ip", ip, "--user", "admin", "--password", pw, "auto", "--sim", sim, "--yes"])
    if rc == 1 and sys.stdin and sys.stdin.isatty():
        retry = _prompt_text("\nIf the password/serial was mistyped, enter it again to retry (or press Enter to quit): ")
        if retry:
            rc = cli.main(["--ip", ip, "--user", "admin", "--password", retry, "auto", "--sim", sim, "--yes"])
    return rc


def main(argv: Optional[List[str]] = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    had_args = len(args) > 0
    try:
        if not had_args:
            rc = _interactive_main()
        else:
            # Support direct flags like `--ip 192.168.0.1 --password ...` without requiring `auto` subcommand
            known_cmds = {
                "doctor", "discover", "backup", "unlock", "deploy",
                "configure", "verify", "diagnostics", "rollback", "auto",
            }
            if not any(a in known_cmds for a in args) and "-h" not in args and "--help" not in args:
                auto_flags = {"--sim", "--apn", "--force-untested", "--dry-run", "--yes"}
                global_args: List[str] = []
                sub_args: List[str] = []
                i = 0
                while i < len(args):
                    tok = args[i]
                    if tok in ("--sim", "--apn") and i + 1 < len(args):
                        sub_args.extend([tok, args[i + 1]])
                        i += 2
                    elif tok in auto_flags or tok.startswith("--sim=") or tok.startswith("--apn="):
                        sub_args.append(tok)
                        i += 1
                    elif tok in ("--ip", "--user", "--password", "--ssh-port", "--known-hosts") and i + 1 < len(args):
                        global_args.extend([tok, args[i + 1]])
                        i += 2
                    else:
                        global_args.append(tok)
                        i += 1
                args = global_args + ["auto"] + sub_args
            rc = cli.main(args)
    except KeyboardInterrupt:
        print("\nInterrupted by user.")
        rc = 130
    _pause_if_interactive(had_args)
    return rc


if __name__ == "__main__":
    raise SystemExit(main())
