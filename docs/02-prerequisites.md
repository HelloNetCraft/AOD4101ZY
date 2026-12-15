# 02 — Prerequisites (Stage A: Computer Preparation)

## Windows (Primary Workflow)

1. **Operating System:** Windows 10 (1803+) or Windows 11.
2. **Python 3.8+ (Standard Library Only):**
   - Check in PowerShell:
     ```powershell
     python --version
     ```
   - No `pip install` packages are required — `odu.py` uses Python standard library modules (`urllib`, `http.cookiejar`, `hashlib`, `tarfile`, `subprocess`, `socket`).
   - If missing, install officially from python.org or Windows `winget install Python.Python.3.12`.
3. **Windows OpenSSH Client (`ssh`, `ssh-keyscan`, `ssh-keygen`):**
   - Check in PowerShell:
     ```powershell
     ssh -V
     ```
   - If missing: Open **Settings → System → Optional Features → Add a feature → OpenSSH Client**.
4. **Environment Pre-check Script:**
   ```powershell
   .\scripts\windows\check_env.ps1
   ```
   Or double-click `airtel_AOD4101ZY.bat` in the repository root (interactive menu: `.\scripts\windows\START.bat`).

---

## Linux / macOS Workflow

1. Ensure `python3` (3.8+) and `openssh-client` (`ssh`) are installed:
   ```sh
   ./scripts/linux/check_env.sh
   ```
2. Install missing OS packages using your distribution package manager (`apt install python3 openssh-client` on Debian/Ubuntu).

---

## Network & Physical Connection Prerequisites

1. Power the ODU through its supplied **PoE injector**.
2. Connect your computer's Ethernet adapter directly to the PoE injector's **LAN** port.
3. Configure your Ethernet adapter for **Automatic (DHCP)** (recommended) or static IP `192.168.0.150/24` with gateway `192.168.0.1`.
4. Confirm ICMP/TCP reachability:
   ```sh
   python odu.py doctor
   ```
