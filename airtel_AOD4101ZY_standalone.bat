@echo off
setlocal EnableExtensions
set "ODU_SELF=%~f0"
set "ODU_WORKDIR=%~dp0"
if "%ODU_WORKDIR:~-1%"=="\" set "ODU_WORKDIR=%ODU_WORKDIR:~0,-1%"

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$m = '# ===' + 'POWERSHELL_PAYLOAD_BEGIN==='; $c = [System.IO.File]::ReadAllText($env:ODU_SELF, [System.Text.Encoding]::UTF8); $i = $c.IndexOf($m); if ($i -lt 0) { Write-Error 'Corrupt standalone launcher'; exit 99 }; & ([ScriptBlock]::Create($c.Substring($i + $m.Length))) @args" %*
exit /b %ERRORLEVEL%
# ===POWERSHELL_PAYLOAD_BEGIN===
$Ip = "192.168.0.1"
$User = "admin"
$Password = ""
$SshPort = 22
$Sim = "1"
$Apn = ""
$DryRun = $false
$Yes = $false
$ForceUntested = $false
$Help = $false

for ($idx = 0; $idx -lt $args.Count; $idx++) {
    $tok = [string]$args[$idx]
    switch -Regex ($tok.ToLowerInvariant()) {
        '^(-h|--help|/\?)$' { $Help = $true }
        '^(-ip|--ip)$' { if ($idx + 1 -lt $args.Count) { $Ip = [string]$args[++$idx] } }
        '^(-user|--user)$' { if ($idx + 1 -lt $args.Count) { $User = [string]$args[++$idx] } }
        '^(-password|--password)$' { if ($idx + 1 -lt $args.Count) { $Password = [string]$args[++$idx] } }
        '^(-sshport|--ssh-port)$' { if ($idx + 1 -lt $args.Count) { $SshPort = [int]$args[++$idx] } }
        '^(-sim|--sim)$' { if ($idx + 1 -lt $args.Count) { $Sim = [string]$args[++$idx] } }
        '^(-apn|--apn)$' { if ($idx + 1 -lt $args.Count) { $Apn = [string]$args[++$idx] } }
        '^(-dryrun|--dry-run)$' { $DryRun = $true }
        '^(-yes|--yes)$' { $Yes = $true }
        '^(-forceuntested|--force-untested)$' { $ForceUntested = $true }
    }
}
if ($Sim -notin @("1", "0", "auto")) {
    Write-Error "Invalid --sim value '$Sim' (expected 1, 0, or auto)."
    exit 2
}

if ($Help) {
    Write-Host ""
    Write-Host "Standalone Airtel Zyxel NR7002 / AOD4101ZYR Installer (No Python or Repo Needed)"
    Write-Host "Usage: airtel_AOD4101ZY_standalone.bat [--ip 192.168.0.1] [--user admin] [--sim 1|0|auto] [--apn APN] [--dry-run] [--yes]"
    Write-Host "  Default SIM mode: 1 (permanently locked to Physical USIM + dynamic carrier APN)"
    Write-Host "  Creates SHA-256 verified backup in .\backups\, deploys OpenWrt scripts, LuCI, 464XLAT & SMS Gateway"
    exit 0
}

$WorkDir = if ($env:ODU_WORKDIR) { $env:ODU_WORKDIR } else { (Get-Location).Path }
$BackupRoot = Join-Path $WorkDir "backups"
$DiagRoot = Join-Path $WorkDir "diagnostics"
$KnownHosts = Join-Path $BackupRoot "known_hosts"
$PayloadSha256 = "8f1267aed391656f8b4b888605113dd790cd63c37249cd5cfed75fbd4ebbc4dc"
$Md5CheckCmd = @'
[ "$(md5sum '/usr/bin/universal_cpe_unlock.sh' | awk '{print $1}')" = "3848cdb9aacd9cf49948643ca74a552f" ] && [ "$(md5sum '/usr/bin/set_led.sh' | awk '{print $1}')" = "da575166fb04930199fefd5b70fbde0b" ] && [ "$(md5sum '/usr/bin/odu_watchdog.sh' | awk '{print $1}')" = "4012e40e25800778326e0476e121acbb" ] && [ "$(md5sum '/usr/bin/verify_odu.sh' | awk '{print $1}')" = "be3c52daab579d700fbd8f0c07f4b0db" ] && [ "$(md5sum '/usr/bin/web_ports_setup.sh' | awk '{print $1}')" = "2df510e0128c183eaee517383e7657b4" ] && [ "$(md5sum '/usr/bin/signal' | awk '{print $1}')" = "b777fd1651a915c12d7c34011e22f22d" ] && [ "$(md5sum '/etc/init.d/universal-cpe' | awk '{print $1}')" = "78f2c5008746a2ae0579373b351c2bca" ] && [ "$(md5sum '/lib/netifd/proto/464xlat.sh' | awk '{print $1}')" = "dd69d9d5d4391229bc3e596217c7f04e" ] && [ "$(md5sum '/usr/bin/clat_hotplug.sh' | awk '{print $1}')" = "cc74eb038319bc983a000063da3ad96a" ] && [ "$(md5sum '/usr/bin/modem_reconnect.sh' | awk '{print $1}')" = "212576991f0b43a050a0fe0cc6775932" ] && [ "$(md5sum '/usr/bin/update_cellular_status.sh' | awk '{print $1}')" = "7af61a3759cfd3780a1d49e7a597f7cf" ] && [ "$(md5sum '/usr/bin/mstc_switch_inspect.sh' | awk '{print $1}')" = "8e146d42a9f5e960309aa972c66ca0a2" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/18_cpu.js' | awk '{print $1}')" = "bf7fa10d8d5b36bca7fe0893d0b86944" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/27_temperature.js' | awk '{print $1}')" = "dc7a55883c668f09206a636e7da259aa" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/35_cellular.js' | awk '{print $1}')" = "9cb82886f085f0737fa0c7fc240a7315" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/bandmanager.js' | awk '{print $1}')" = "81dbe309b1f39dd24ad936fab4aad73c" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/celllock.js' | awk '{print $1}')" = "dac0f8b4d896d43fe56f68f9e452d061" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/sms.js' | awk '{print $1}')" = "47e72bc0d6712f626393932f6b0891a1" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-bandmanager.json' | awk '{print $1}')" = "80c850138eb9061a61fa9bef2398112a" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-odu-sms.json' | awk '{print $1}')" = "264baf3979c23a583dde02fc79607f66" ] && [ "$(md5sum '/usr/share/luci/menu.d/luci-mod-modem.json' | awk '{print $1}')" = "c382a0a119ac8bfbf70ecc169fd7c2fc" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/pdu.lua' | awk '{print $1}')" = "8e8cd19c3935e08ca6e62d758990ce75" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/db.lua' | awk '{print $1}')" = "c5dd86a5396c838f3dcaed337222eb2b" ] && [ "$(md5sum '/usr/bin/odu-smsd' | awk '{print $1}')" = "9174eed2b87815da2427cc179199e90e" ] && [ "$(md5sum '/etc/init.d/odu-smsd' | awk '{print $1}')" = "c513a2cc38fe1651d7784063fb8c45c6" ] && [ "$(md5sum '/www/cgi-bin/api' | awk '{print $1}')" = "2899a0ebf7536aa1ef63022694ba7cd4" ]
'@

$BackupScriptSh = @'
#!/bin/sh
# ==============================================================================
# Pre-Modification Backup Script for Airtel Zyxel NR7002 / AOD4101ZYR ODU
# Captures configs, UCI state, firewall/switch/VLAN rules, init scripts & sysinfo
# Usage: /tmp/backup_odu.sh [/tmp/odu_backup]
# ==============================================================================

TS=$(date +%Y%m%d_%H%M%S 2>/dev/null || echo "backup")
BDIR="${1:-/tmp/odu_backup_$TS}"
mkdir -p "$BDIR/files" "$BDIR/state"

# 1. File backups (preserve paths)
for target in \
    /etc/config \
    /etc/rc.local \
    /etc/crontabs \
    /etc/banner \
    /etc/resolv.conf \
    /etc/dnsmasq.conf \
    /etc/udhcpd.conf \
    /etc/openwrt_release \
    /etc/device_info \
    /etc/releaseVersion \
    /etc/init.d/odufw \
    /etc/init.d/adb-tcp \
    /etc/init.d/universal-cpe \
    /etc/hotplug.d/iface \
    /lib/netifd/proto/464xlat.sh \
    /usr/bin/SET_APLockingData.sh \
    /usr/bin/web_ports_setup.sh \
    /usr/bin/odu_boot.sh \
    /usr/bin/jio_connect.sh \
    /usr/bin/set_led.sh \
    /usr/bin/universal_cpe_unlock.sh \
    /usr/bin/odu_watchdog.sh \
    /usr/bin/clat_hotplug.sh \
    /usr/bin/update_cellular_status.sh \
    /usr/script/greMonitorAgent.sh \
    /usr/script/greTryToDoAgent.sh \
    /www/index.html \
    /www/luci-static/resources/view/modem \
    /www/luci-static/resources/view/status/include
do
    if [ -e "$target" ]; then
        mkdir -p "$BDIR/files$(dirname "$target")"
        cp -a "$target" "$BDIR/files$(dirname "$target")/" 2>/dev/null || true
    fi
done

# 2. Live runtime state captures
{ uname -a; cat /etc/openwrt_release 2>/dev/null; } > "$BDIR/state/system_release.txt"
cat /proc/cpuinfo > "$BDIR/state/cpuinfo.txt" 2>/dev/null || true
uci show > "$BDIR/state/uci_show.txt" 2>/dev/null || true
ip addr show > "$BDIR/state/ip_addr.txt" 2>/dev/null || true
ip route show > "$BDIR/state/ip_route_v4.txt" 2>/dev/null || true
ip -6 rule show > "$BDIR/state/ip6_rule.txt" 2>/dev/null || true
ip -6 route show table all > "$BDIR/state/ip6_route_all.txt" 2>/dev/null || true
iptables-save > "$BDIR/state/iptables_save.txt" 2>/dev/null || true
ip6tables-save > "$BDIR/state/ip6tables_save.txt" 2>/dev/null || true
ebtables-save > "$BDIR/state/ebtables_save.txt" 2>/dev/null || true
swconfig dev switch0 show > "$BDIR/state/swconfig_switch0.txt" 2>/dev/null || true
switch an8855 acl get en > "$BDIR/state/an8855_acl.txt" 2>/dev/null || true
ps > "$BDIR/state/ps.txt" 2>/dev/null || true
ls -la /usr/bin/ztr69 /usr/bin/emdlogger1 /usr/sbin/HostsUpdater /usr/sbin/cm /usr/bin/scd > "$BDIR/state/vendor_bins.txt" 2>/dev/null || true

ARCHIVE="/tmp/odu_backup_${TS}.tar.gz"
tar -czf "$ARCHIVE" -C "$(dirname "$BDIR")" "$(basename "$BDIR")"
echo "BACKUP_ARCHIVE=$ARCHIVE"
ls -lh "$ARCHIVE"
'@

$SwitchInspectSh = @'
#!/bin/sh
# ==============================================================================
# Safe Read-Only Switch & VLAN Inspector (Replaces blind execution of mstc_switch.sh)
# Target: Airoha AN8855 / swconfig on Zyxel NR7002 / AOD4101ZYR
#
# WARNING: Upstream mstc_switch.sh runs `switch_airoha an8855 vlan destroy 0-4095`.
# NEVER execute mstc_switch.sh without first capturing this inspection & backup!
# ==============================================================================

OUT="${1:-/tmp/switch_inspection.txt}"

{
    echo "=== Timestamp ==="
    date
    echo "=== Binary Availability ==="
    for b in swconfig switch switch_airoha brctl ebtables; do
        command -v "$b" 2>/dev/null || echo "$b: NOT FOUND"
    done
    echo "=== Bridge State ==="
    brctl show 2>/dev/null || ip link show master br0 2>/dev/null
    echo "=== swconfig dev switch0 show ==="
    swconfig dev switch0 show 2>/dev/null || echo "swconfig switch0 unavailable"
    echo "=== AN8855 ACL State ==="
    switch an8855 acl get en 2>/dev/null || echo "switch an8855 acl get en unsupported"
    switch an8855 acl get rule 100 2>/dev/null || true
    switch an8855 acl get rule 120 2>/dev/null || true
    echo "=== UCI Network Switch Sections ==="
    uci show network 2>/dev/null | grep -E 'switch|vlan|ifname|device' || true
} > "$OUT"

echo "[+] Read-only switch inspection saved to $OUT"
'@

$PayloadTarGzB64 = @'
H4sIAADxU2UC/+y923oaSdIoOrfmKbJpdQO2OAqQhEftwQjL/C0hGpA989tuVgkKqcZQRVcVktW21rceYj/BfoJ9t+/Xo6wn
2RGRmVVZJw6y3TM923K3BHmIjMyMjIyMjIhcOnbx0jCLS9O40W1Hm43GC320NGfW+H3Buf7Ll/gpwc9+rUZ/4Sf0t1auVkt/
KVdrler+fqmK6eUaFmelv/wBP0vH1WxAxbYsd1W5dfl/0p/vv6Ppd65T37OjL/oDAI/1G2Os55sTbeHqE3YhaYzVTlir14YE
JDP2IzvRXP1Wu2ODsW0sXKg51Owr3WUvNXtyq9l6gzUN29Vn7L/vPsDvbn+/VKqwImueH1fLpfJ//6MPX84M19YGMJvsBSay
8+MLgDSwWg12pk8Mbai/Z2fD+sFhCQoP92sllm32z+rVHPvEzqyJPm+wX5b6GJvpn9RKpdN8sz9g2Var1ckBoFe6bUwN6IZ2
pRmm47IZ9IadL3Tzte2ySrlQqhT2AfKpYS4/sFqhWqjsHeSdG7NyeFCqffnhBYinljZhCxhSw3F102VjzbYN3c6b+hKGYsYc
3XUN88phxpQtbN3BMllTh0lg1zCyY+i0GNi8Zc7u2I02W+pOLvWG5aesqLvjIFsojC1zyt6xH39khaTsVKrZ647OX7X7/c5x
+yi981H93sjfp6FA7/Qfo+fN7vHorDn4mZcJJDXyJa9cvzkcnZ1LUGoKAbsYtEcXg84ZZsvPjby2dC3IbHebz0/bo+bx89Fp
s4tFgim8nePOgBIHreNRv/38/HyIJaOpjXwZSg+Gzf5w9Lo5bL08Pj/BksEUXip1et76efSicwp4F280u2gvE3gs/kqnYIJo
0NM7XsU0e/eUude6mWLwc356POp1jo92smPNDRar/FSc6DdFczmb5agsB2ZCKVErzSftvTGbsXxJTVfqKo3hjz6+tlj6zXfv
WNO0IMdmCVsEw8WgmWOdZQEkk7BzzHAY9NoEAnzK9A8GUmIh7cOHFFair1MjBf9Rgzs77KdA71JAyAuWybCXFz3x2Z6HRyrD
2n/vDFmnO2TDdv8slZpZVyNYEotsjn1MKb158o7tlDkOUOQKOpV3g/0CuOXAsLBPn5hrL/XUfSqlTSYj4E8jeznTRxZ02YMP
YwHrDTjpEdV3L2fwoZJm42uN0vZ4o861MXXZnj9L6R0ommZHLD01Zq5uBycdf9I7ADXN8i34RNDS8OFvERRlsY5frEwFefdn
jh6B6MrWN4XtV4hvBSYRBmlqmJORNnZhUEfj8dw0vEGaWjYzgFzYTtbRf2MlVinlnrKJ5WEGQ2IsGIyyDSNl3TJAgqUJxs5H
4z7NnLEFM3Q1sy5hsANIsitbX7D8byxjmLqbCY2hTwE+sECmrbtL2xTkKLqCfyaWycdNFChjByVxsfQAf5cbrMv5rfE7kLhk
wkgS751dQWcObHKa7cIGMjaQMd8a7via/WINoPjCKRRgYXzPOme98/6w2R02WHEJcpmDO/N4zjRzwhPw+++uXT8EWDqbW6bh
WjbsSJd3fv61Nr42WNbWL0FgIc4/NxwHEMsVoImfdcAYxmYO608fL13tcqY/hfoLzXHY3H0/0N3e6Vn3FLflG0ODHeS3Jewa
iPNZp9cqNoc4f9TvPcJr2M+XAB8qa5jvr62ZXtyvVffZcf+8V0jhlANWWMnDUJ9P+KCUlW6+tBzXuVhMQBCwPZrgjEyXBEhM
DBI+eAmheR5fz60JA5lSFgDi9fnYa81GZtRgY2s5mzDgakoFKi+pmKadcNeucM+U2DsknhSB1s742DcxG3lgKHto3w2tYyuY
jd0ctIejZg+HFzA51lwNcmO6S81G+7ewDdOdsowntL01ORt9a2aIb/J6ofEAWTqYJXvIGWlRWyyKzd4I2Wmne8KK7nxRdO5g
NqcW5AlcRzOQMWL5Isp5hoOExJrdgwNoTFD3tRDe2GmFNVunDtGLsghAcMkvLJCdWp0+s2HiQaKaG0CzJIvAYOgmQp2wrHZj
GRPg06Y+1h1Hs+9YD+uVoIL5nqFg4+ZwCx1b8zk2kr+ROCj4Vn76sayMJxQXZTSTsNbGM4Yyp27GsxaDZdqEUJi7RME4HEwp
3HwCPa4AMNUMGAFv2iQXXSBJloD3VmAZVgM8tH86GgxBTAgC/c1yqHM4zKc4yrwrQBeLGAFCjA9HdYcgpgMD0THhM3AMmrX4
UYmODOLgJOFQjh8torAQU16LXftLI1faDjlA6VXzdP0cbDr6AEzpYJtlcMG8KecP370pwa/HD+id368t+kZMAz4Dk8OxcVj+
BTvpt0cvzvuvm/3jWO5gLOrbFJZlj5ksl//nNm1sVU9I3R/4WcYAjl6YFOXmFGC+sQUmguvFgU6s5LjWIrYGjGtKiITRowdJ
iGWxAypcbjk2VrM4LIA054wnhamugRADo5RcA3+wihOqUpjj+XjEhYqRtjjKlDKBCoiTQXUUiZ520LGNh0bcQXE48BvMlVNE
dUooSZvMsRielpyFZc0oJ5Qd2ivxGEANRPdKBzaOPDCD4gzwy89BVs3f6pfFyVOQqCbOdXGS8eoGNkU8JGl4TjpkVDCecjwm
vJNdON7ahKXpCzefVJHmky8zfOLyQcardcP/fmLa7XuW+UibPBxT7jO+cMxPbocRhuEhxCWWkGRaabAebo72DcqlF3BKhXky
HRDRQBrVTWdpYzqcg/npfzB4ieqLZasD0rc2AfnbUy2MdRJRfb2Arc90zdFfYQHL5HQ5v4nNi0kriKUzie3LG/Ydy48ZZbju
3aAkwL83QZjJz1kdxDUlc8yqrF5dC0n2PAGWzB6zGm6rK7mFJ7RObGtxqWu2J5mK0ZnfjXXbLTrOdQHOlQHSBCDfsYUxsabM
q716PcY0l7dj28nDlFdYvsc8jYOsUYAW1YX5PRvcmWPGVxzK/reWPQGBDch9altzDp3SJ0DkrsUTBFUI2tGZvRiDQDebWbeO
AAUEaJieMkOFEhohAUodmebxWac7etkcvISdE5dC/kWDZXbKR0dpAp6WK6Nyn1FB801z8LJ5fP56q+och7DKxEfDO3AEE78D
VryjNLeC9fxKLTeQ1ygtRsR5XuoHp1E+2K9UG6XGIf409huNBgr2weZ/+ikWFhf1iZxjciO7HE0ddS+SChzDBSmd/dWnylXy
AaeooPAdsy1hU5gMR3SSgaClwt/w95vSu9Vb2Hd8R0J9AOEXf+5PL4HPmdpcP+LDmUnHbGvaZMJhEJ2Gm43sgBxJKvsmX35X
CDextoJcWUeZncVOTB3UJ9G5KlzR1jWo9HjD0re24eqR4mJLjo5ZSLj76rSxGXHgMgtqZz2hR5lJOdJL57KgTS4LtLmN9RF8
HvHj4lGmnEns76rq7ngxwuPoUaYGP5vBQI23cVWYG4sxSkYoFq2sJ+YEqiYWi0wH4JYH3KIzIjPkpCRJlSGpYK/BBr5WZ9A5
g97M9LEL+/IuQ+VPni5lbH1s3ehw1AaBU5/NljPYd0CUQZWQu1yQOND++7DfHL2qj467g6N0OjTPOCijW80cjWerhNTWRX8E
SIzOmj1g3IFK+bzmjkAIY5nm8EkbCkGZZ6EBhm6yPJR4a6NARZzXZBmnWHgsazTY47dZflB6mys8Lr4tFxdY9hrWGBYu51R1
rLxDCEjcmKHgyfeAcpTxKyPNhxTEq971nWOgcviChnoGYm/W785ROUdDKSHE9v8oo1bIbKhVUOsE9Ai0Rc1QEVgRyuG4vpdW
9b2yWd/b80t9MoE50WP7Xtm275UH9L3ygL7j9dGWU/89iNrWpc4Wgen2NFlyIDCR48PgBKF/WMyMseFCIRuXJIzf5Cmj25Zb
w9GZCylsvLRtVELOtQUwVNtxvTZbPZAKSNmTvGywzIo1E9A4fCd1DgJwWtWr99vN43/EaRoeSrKBTSg8L6q+C1hYSEQLXANG
5yKEkXk7Ap41suneLFx3M3pSQMRo5AQJhS4x47avNePVez5ovzxKc7uIg0p6V3w8LHsfSzWRW4pJwp8K/J/eZp1Qo+FupThN
H+suLGXvSqPZ67LJHYhASOFAtJd3RNC4aeCNA16ROEwvXBXYf8FuAnskHpPhY44tzRmq5HBHsQ1YCULk73VH/zU478ZQ8MIc
LWzrxsDj4ujybuQY8zVE3OufvxoBRAAmyFiCT4d2hjRAT79503AW2lhvvHv3uKF+ScNu8WsaN4t08m6B7AC7vUFji9n8c1sb
NvsndHHQjV6o78h+460zDWoLL6MRs8hNnFx2HGrrxUVXKCpX8A8otMWei8U33HBb7X77BLhMcw0Dw2LbYIDlAQWOwO5GmNRO
NkOFym2DC1XYDpn2eW8A/On1amEICq3GQ0Kt5DhVdNttVCaeHJWElAlcXsy/v6fhhucVLEtx9Hekbk5U8WUE//MnNAgxLq+m
5vnDH1MxnFmLctQQOoENI70jc0MSHe0k/sJaJdC0SMrn2jLJ7452Pkoe0MgvzfemdWveM2I/H32o9yyLowxpcrAb+Wf3u4zW
50cxqI28CczyPigMdZojEDviGaOhjfAMvd2ezgEGLkrSnSYDeI0Axun1W/z4Wh+/ByxCA1g+ZHvwL53G/0qs9GE6nU7g/+lG
u398P/GgFWwFm9jqNiZ+FaVxPZ8ct867w6Py7tt0p/eq+qr+Ng0flebeptOJTSmiX3N2q905IMPxoSHO+oxpUxf2TG+wimw8
51slna/wlATb41hntjYxLHbexekydR3ERF/C+9eyaHVxR5jFejoBqYn6BstIc3Way/KDaCHY18+UJ4OypFzEgi94y0WyYVUG
Tr/1ywNlbCoLexz7qLQece9A8i/jpl+mH5IJ8wXyWsPLIU/rAKIjSoYgId5aNqoargzHBeEarwuesN6Aaa6rja9ZdrlgrsX2
So5Pj1hx5BsRlVm5FjQi+veSLTyM/p1kDA+pk+ZwuAFOWGwblLD8FixGZTMeRoHt+mOE7GUm0F1MVk3NUmk+XC2Ux5fDfcyK
CEoEZC4s6FZHC6wfBcmitQrhglu+hxPame4KEsAMv1WRg71GVVA60ualrWvvA6kKG4vjcvwmUNmbUP5HSwhS3uG5jd0a7jVa
tMGZjgzETIvR8eAx3gDBxsQ6PXan+3qGjU8UPmsNyowx44nL2LXvcCGTFUtkCePPcQsEt0GUNrErI+wK4sLSH9/iie5tuhHa
u2EvNxYj926hQ94efLMtOLqaV2qStnSv5fcSfJc6foJGIKQS30/BGzXdHl0a7lxz3lO6L+xQibm7hOQyHMzxCxALfrtPbyCy
RWkt2FkYM6Ag+H3fYDt8fKJE41uPiBKqIidt685y5iYfSUuZBPrHn1fVUfP4uO+fe/0WAqfem+oI7Ti3Ovjmklo8eb1Je1e3
X6A1AN95sbY1Y4o08gWaC6jQ1/axPpqYTvkLNOvLP2I+g8ciGoRgEs1C/FIOAF4w21oCtwFqmwFWbKJPNaA2MhD1oJBdr2zF
sccqHqFbjESAARir7rdW8M4kHrqaAScA4kD2Aume/XBQn8k5c5vfonfOBiw7OBtYwHWL7JV1OmyT7by0fnQsBrnsSrjIoMQE
THpsW2jixq185XE3xCaNuYMHxRG/pUq0amxxBXODnU+nmdXKSoTo+BDLm9z+ha6fqg3Wgc1zYZHHytSwoVez2a5vhjLXTO1K
n0PurrQuvsQT0y7rNoew0Q5bPXY2GLDxTJsv0KcAj83Bqyf9UtiDJV87eUXyLxKpxy/jAhkQFW5Y2tTcpKL/SfZzZAWFlriw
i1cqrLLHDkqsWt1jeIPKyAz8AL+W9+Ef/a54+3zEl4J52HNXCNbp9i6GaEhBksYTNG/B607Y/qnN9A7+SSOiaGu+LdBqvZoH
EnInD4Vb/yxsuS0lWpi7cgQ/c5Qu7VK0UQ794Z3ZCCj1ZQWmuBq08WxEHiMJUIlOAGCz1Wr3hqn1/T6/GBKOQTBEcxKvDTq6
AZTUtnOwRSe8ijPrIfXmaM9nwsl5/B7Vci7pWVi/fdocto9323DAeH7aGbxsHz9oZL0qqa0pZmVr9YeOQf2rDkJ93SjEclfR
Yctb9rL85gzaZxkWB/aAHsW2tn6qo91Q2OIWJKPAUQA8vDsPQj08A9sB+fw5SK3jgb3zwbAPdIVeNuGhPmsOfrlo95vH7S2h
+L1WQCiEhoYD5tVMD5CcZHfwOz+daVcOG/yju9sfDPEvwgIhC2WsfB6kvfwcJM3yXrW0hqTVlgJIfsHWVoyNaPyz+lgpbdDC
Z/cNWkmQubblJvV/NTupf5FFWf+aq3K7BgPs64shvylXrX82LdOpCOks71r5xdxdprhjNRzVWHFhW2N07Suauls0FjdV+DUC
IfRWsycritXROn5ahGNaURSGY1fkYFdrMPWi9Lg7KB6/hLPaj8y0zPzEcOzlAhWH0P+B9BWNP76tMB/Ge8/J9XhR+NvEdOaa
89tq82EUsCfWHKVrtKXSxk5Bo3gHcJzTJpfQXgGybnTbxOgFkDHW4grAWbkwvdUuAdtobtiD+btERAuoEUMzmAQT5h1ANe5W
KWD8mwT0KF3c+QgA7ovlyn6hBP/K6/UiW0JuNNbADLtNKzavCH0jVymBALP1GYa3iKviubO/BFY8kGEW0G9VVB6RP/615bhk
oss1pK61HF/DKPuV0v9CIvFmXVHg8WHeSQeRjKEI4TmQ9qaa/eC8NWF66G9akJL889NPMb2Omy5Ys6PWy2b3pH0s7EQCrhxi
cEUYkBBainlewFbE91r8Fa2tdfuo8PhvxBnpcujJTiYGeHJYCtGU52+1BVBvpd2w9N886wsY7gSdpu/GEdfG2yc7nl+H2kz0
EkMZ1HLSTU7wbtrT1f86xjulvGP8rh+VHjBSsgtOMQipqHwr10rFdf2I74OKP6wha0FqjLRp5YFtWLObNH3GhZ8HctXtKVD5
Eezj6chlT3BF/LrzEWDhOti2v36ghx2A4DvLfP4EBTW50FvHvqHelgv0D/p6UKB/8KlSL9Ub1f1Sif9qlOEHV6Oq7Y8Ogrg2
A8Ceo6fpGmaIZYeGSpDmzkeoFjtiK0cpUPurDFfQRFapG7iL9VziBO+PUSsrbpaew6S3TmS9fJDQwtpsxbdT1li1m3GNvt9H
vxUcmDwIfPrRSgoN6ofVGCweJi8vemtxEYp0lKYU9kzOtapvbafXGyFOxSUuuQnHhodp8hPiHGhj/WcDdJb5FRc34MnKh5W3
hXL94G2hBH93Ml59mkW/vA6iXKBspXqYXBqgo+0H+YiyKhyQSivL4naNqsSZZvrlVrM/rEUqfJsVHheVb4Ak4oibaNGDtQoK
joIAIQZky/qEu4TgdWR9Ze7lAxX5B6XhUml9bZwQqCvmRdSESVlfc659GNHMUL+Vb3znWN9lf2p5r0NTnQAjQO7lmFs04jGS
sSiFw4ae0xXLQ6V6uSZ5fuJqVLmC75srKiW3tMJl7kff+V+6FyPIW/2SHNLoym25wDgygZgEK8pt6ApWb7DmzLhCXwA8ov4d
jtEs24LfOVZEXROe1jq9myqtFSz0IzsbXsgTWxBbPN6Ori13MVteJaIaLrQyEIIKfUlu9CPpiUYWhUsnsZ3k4kkXlkr4hWA8
tzA1KUhZk+XoVnPH1xMr0mXu571qzwrVzsTK00FXQC9SWR4jlcXdxSeX5kxjvfmhExQ3Eju7kp6jizV2VvEqeaZPEqdRyYdh
CwfmUWaOH+3oBFhARHlwOn2iELyIRalFYlFiIMqxUFxwE0Q4sS5mOpQCOv/Lf/hPdKi/fBur47+WKpXafij+6165Xv0W//VP
H/81OVpr/+Q5O+l1ztlp+xjVhq5tzdiFa8wM9w4qihSnwUgPCduG4xSBPOnXqHY1+mjrk13iCbuXs6V+/xXCq4oVEQrxCO3y
EI/UOA/yiBhQjEdgSAbGfkEvrapw6/B1TGNrZtmjhWbYdHAUPQGAjR34lfZSCHJjh/74qdhIYwd/B0+OFJAA2vOh//BD47ES
3/BGmwXzv//+cUPJvwRB7CgdHucdMnAL7UYTjKsHxePtwKDArShQFAMhtk1xJPcSf4oUW6eoVGFfQqVr19QdJwgeOqqAVktt
qrK8T6XGKJbSBBu8dzjiny5zUq4lmqCgWZVaDTXbOnv6lArSfH26yoUKYrFSoOD4TjM/jSMQsWAYpja/1O1Pd0GY5cpBDFQg
oU92jgWh8mLBgpcYNC8PxXMxBV1jDmciUdKaTnOKSO93PQjwcS4UNPbC0a70BtspsY98UGgMqdu8Q4irh8YnaOY+FBfWF/eh
Dd3RxikRLvYv336+zv4fEu/+wP2/Wqrs1UL7f7VSrnzb///0+/9Am+qsa5n5U8tCU00Myc5e6trMvYaj5HMY0fxAd92Zzl4L
0mNZvHyc5FEEB2H8cqbnvGjwGwSBz0bDsZcPC6X93FeQD3qd43CA78AiWhgTNa63LL46rLdfauOo3m/UFApOtfOgeN+r4nF7
aIVCcHvpkQjc37POlJ85MWK+y9BOmWXzefqLQYF1EIn0mCMbIuK4Tm6X3aLT2NIEoZDd6OYEKg0OD3//fWSPq3PHHeMpF5rJ
jsfj0aW+y8bzXalJ3WVzyB1du+5iUsmRq+V4nnEYVsGgN6FAxxT8eAqZcM7M/s9KLV8tYfuOBbWKHDw0NLEoZDCGMKCAS4z7
ImJnvCtLFDmE32dStHSgE6eQwqCOoxfNwXA07LR+HhyVpPKhTPoGPk6eo9J3pMSKDpVKSWGIB6Eo5yptsjSuPXoeYAYbNQ40
rk4SUqOjCUs1OGCeo/KgPRyetr0ueDG+Jx9UB71KLRLlm2v7eVtxV/0if56cl3BTECOWBpDcyWbV7+wJK+diHdHUUmmWv9JZ
jc8GjChG50oKPx4cqSRPGq5DrG7n7aV8VB0WvKuWqNIsgQTDwnvoSYPSeggbmP2/aHZOR63zi+4QKOMU6fJF5++jIdIJDir8
Sd1eG8D6sWLwViK9EyJmnAAM9xwJtMdVsX7Y9vAigOkOJbG8N+MBXZfw3iipl1aEJ4DAv4JShOsGhVEPh7lutk6J1ZAJsR/P
GoO/e/Euz7un/2C30AfJ0mw9zx09HArLLuBnW9oMjWMSwxIvzbFlTgxUV3F32pm2cGRU7DYGEDIxJrYY0m3iYn/Z2Njbx8dO
cuNfE/b6S4a+/lLhr79CCOwY36MvEAr7K4TDXncfnOACswpsoivM6kprXVs2bPOB9WX11iZWnjGgfAgdD0J5lYHlima/gGHo
Nhh+AePN0Bw8fBDrDxrF+h86jPWvN47qvkURnl8Ohz2+Ux3gc1j4dcC/oyMObhbisEWOOc5iZqBxj6uN3XhZY81lpXclBtsS
4gsS6XJmLmJ3kzbLNA5KillcRhGwliTU43i9VXnNxoChNyshx92prejjhhuYH1GNZkB5suu02aWb7psqw5jnLIu3+Xm8mN9l
5co1vyffld6fxePuQL3431UMCHK003OR2tbpiOIw5QbaDwNFl+X9Nol9itj+GcYkmxiU/KcYlXw5w5IvYVzy2QYmn29k8nmG
Jp9vbPKlDE7i18c6k83g8UuEG1MhPNQcZQuTlDhjtS1MU+Lv70M8S7Hah9nIklnIE7QOqefYj2y5cFw4u87ROpBxq0LH4yUB
8zifSXmaFOXo49kbJxtzy0BN/uJFu2dhuf02bHv9tmDgcl4FL1knFjWzTjYQ5+bXq/J9KOtsyTms9aV8iCuNzzm4NUW49Wfy
MD3YdNFfVt1BaNfZyrr8384oOtKp/zjL6BU9/Arm0ZVqqdYA9gzCHyWuHYy1ts8bj8lD7KAfMDhBY+gwgP9Yi+g12kJ1l8H9
hGTiYr0qH13kkTdgCwf8dzFa4o3Yt35U/OqcO3MM65pCW/EAVTKm1cLWp8aHzR6gvKkvph+OdrIGDGL9YQ9R0iM+RXyFss6K
6psjn9h4CceTSRE4Xtn71sBv+eqK2It05UOIxcvUREZotDlqnnZOukel6JLh3eHj6PUHz5IJjmjAZqjB+0YD5yEdOW7xI5dX
ng8xC9QSy1GZrhBhRQB64JqTm1fazJicGlMdDRJY6en20L4LwOsBhrpt6z7MvdIaqAkMIzzc5TW6ue/8EEZi6Hn8ooT7A5wZ
IrQkPR2Z0HIq5ZUslqGdugAr582vxXePM8KDE703Tc2tkvsmGVjFUGocha6kydA9iURHXD1KOuUsbOuee+t5VQiy1TMQMwvR
SfHYrw9mhZ3vKtPmWEVBuMIDtLrBmyD1rBGMHoW8Eh/ummj6HFikreNxz2EaPk4e1dQ89NWqh71c9SVfr9pe09LXpyBsCavg
sCX4Px0YLJ3eN/mf9RKcZyrMNcbvnVwgSqk/gPIW6AdWyeVYnjaPGErZzEz9M03Vg91sUcRhOo4V+faJ2kF8gOPGcO9YFg9k
cE5rnfXYFPp0qY3f88X8qjo6/1nsFq/q/me6njWv8OG0Msu/ZhUmZLg4hExnZlnvlwtgS9ZyMoUO4IllnlQlNAgchXJINuKt
1xUE4gTGbbDZpH4YtXoANVVuI6wjoUSpQtKbD9+zHrCCPJy18ouZdsdVsPjKSN575IDeY6AwALDy+bs8r2FtA/o6vYgLEsUu
f2odEBZPOhOcIldcFpeXS4ctYHq1K93xWj69aHVGrfOz3ml72FZkgyhbEJpVhSlg1sy4FDkjbKDgWLxEYL/lxW9vb/lji0jC
xrhIoenQXgQOVs5Ym8BcOM7GtfGgtLTHulO8MfTbIl8WIFeNZ8uJXiyXRs6d4+pzWMkPBSnCDxc9AdkhYDFMLDiI5cSI0umd
QMnQOzqKFYcYUaQAJIARMvbI457W4v3VBhy22Ru1ukNhQRQPfmxGXoeic08p1vSBA0yzPOzVexwrb2FNrFsT3fKdAgjA5q3t
Fix7EyS9oxYwUg6fX6izn5JRjouJGmvMguuErxAu/wORCA8OWiBP+UoTaweXjVgxqHXSi3MARiotzQV6gpN6CMVcOl72kdsm
TlO80iJOuM38qtl4zQpDlQnXj5uijFcco57/FKqySVOmRX+2aE3U2L5Bjiv+rldHV7qp28Z4m14Ga7JybRMMYkJxRuanODEc
d6rrQLexKkSPrN9Kun6LhJ1JhrD+oEDCOizJv/6VZV6ArNk+fxHsTghkyrHHxavfmUBghFbsDAnVaRSLsetOvqrqFIW5Y1Gy
/2JoKIsILNwAssYv1gACCzcgC3+xRrzdTYznJrRAXJQLWRvJ4RT19P3EsFEg9W3ubjFYz3sn2iKapUALeMdiXOIWWSlVyqX6
XkleVfI/eWAzedqile+zpcbGV0besOiZRkpDHYr/zbg1zKmSS3PmfbNtvCSiLY54Wd7bcnkiluEbp/9dBt33C9A+6n+ndyrz
UxwkSgN2jNxzAZIlfdcWi7wM28qc32aGq+/lMTws9oZKwEDkTeMD9AqSHDRVdOXgYJdjQ32LZWvxseRSTnoHvsU+wBEols+b
1kRfOPCBHtTI+yaa8RDWxDCODbuwJoLw9+yFEK6JIoRxlzEn8r+9tmApe+IUrX05LVDDwcEZN7y9FR/Y/YDX+y7FbC+4cAKC
VQUkCVK9OJRE4y6/H8E6kk/f3rDFkeh7Zqd0dJTu8ZXTYOnFx+lR+Z5Nf/yx+OsLoDX082n4iqqnZAiMT+TiKQxRzWNwIKcY
YEtJmUSeSZkeOwgqAFboGII6MNHH9UGocQaQr+KiJHQJLdl8IvkpLd6iwRhsDPnzKAsoLgrwh6W/FFPb+Yi43sNf0cH79Frl
VvhnCesPDq35qY42XP8eiK+ZJPnjokbgw+/n00SEC0V1GYRC6PPaU5ZHG53ixoHA1R9uzJ7Q+tra8fHBN2AZkWuTNXViyyLu
9nTDfWri3cgilxbqOKdYKo2UE15Mgb0SLez845i8msxLXFawepERT8Q5SLib8JQY827pWjBJJ05g7EisPtCuji63glS9gG7i
4WoOtEBGFVtuK0IWvHjJJUE+mNzzXOCaEnHVBeYZbCWTekTR2WZkMEQ+DSxTomtfvCmLzX7TaLyLz3P8utXqXnwBqs1zhe2E
rfPNxwPhZ11bc51l8KitFJ+Oy4flg5GIiJgp+1lo0CGeOgU4e8EMqbiyQKjJlEtKK6gohFaI+vgEjG3Xz36v3wVzIUGpfGWM
xA1Fpoji1qUyqkstkkey7JG3XUMRSik6V4aED2k+fGdsYxxHvFWwloBmXUFcSFt+5p46dgBr9F7XF6StZZmKkoevUStZyhDi
IvVxxm9+nm7b5OR7pSvd0RZGJkVUt41E4z1z7RN8wQd/FAK/KYQgaeBb3YlV5VvZfGUkcJY1FojEcFYU2PAd81Vcl7ifYU70
D2Q+8FhJ5ZoFSi4+3nhr+orvsa9tSmWZMemf39x2asL1akg18EecUm2Lq6G454Yjyl7hb7dS2Stq+g4waZBf9fgLg4QIKJFb
gkgklC08JwKeOLGHnM9XcCtt7GSz/reQg1Vy5wMrVckgh/GVvQ248Xw1PDx39Y2uZbrnr9HVaSdLaocnPzir1K/HnRf44lCW
VwJJVvGWki5HL5uDUat11u2MOj3V026VMQPMprF4mBGDpxhDO4a4u9gAPuVtbi4BK/6amwoioCn/uNIFTJIjjhp3zNsriUfb
7gNnpY/RVQiFK/4i9iGUK6W4d9/ohviie3re+llZOStxV6uUwxzBX1elWF5SCoZMZZlf5av0R2Vp5xbwyNtEFRmPUfTmQim3
4ip8U5fCVer6lrjqZLik5FVW0ZpOSYOfJQqFQ8xRYJTZTfWIDyC7qR/xQQMmtjTdI2WOYQGgQ52DjhSGcy0e7C32jrvM0ab6
7C6oy9/e8XGLnU+85LmtIUHiqKm3uhP9yoadcsKyWwyLFg71RrYZTuzIJKK8xQAoNKb6fwKpEaNLJ29QMrjft/Acf1j8D6B2
Y3o3Apr78iHA1sT/qpXLpXD8r/3S/rf4H3/6+B99XZvkz/FRt57luPljfTGz7vBlN/YKyc0Y83h7AzpAs2zvGpW1B6zIBlwN
wA4xcEd/aQKTcm0Dtd+KfQ4DFkavazssa6ItD3+tDk3wWT5/rc8Wu4ynLzRbm810rPE1IoFwG2L4yMoFNvjHYNg+Yz+yn9v9
bvsUG0unlqhlZ3ktRXf0/AKQK8WFujX2dIjvJcx1FX6lAJJX//h1s9+GFgavO7BzBVqYp2YOI0iue9c66/RajxPU7bXUWq9w
3P438wP/JO2oeeklD+TGtEsHpiqdcm6FYgtFUF6mxGXSsDbXmNFVQM1/Y87v/B4Mbrv/qtNqD3ZZr90fdGCkuy0cCbmF87GA
IcjPNGHbOYbj6+NAKMzHK6Jk8jp8Tl6hl55lxp/cFePrNsv44UY+8VPoJzyefxJW0J+4s80nac/2Sd3ZP/3u2vXDT/p8wnf+
8qeXsFacC7qxtD/56szxPBOy9xZj48XOoX2/AecBH7lIlNGoyfjtGEYrl07xw3ZSKBs10prXYK9zjM0RUSdVBMjKHFYLIJAO
X5/3f8ZYMe3+iybNJj6n0x5wg24STWgeA6cXZbR/5UH+G5/odJKKtTJNCZvn5YynpyI20ORsi9bhPLBf7AOHPuK1AnvR6bdf
N09PdwPe3z/SY5St0+ZZDx8EIsR5NbUUxtBFKxMcLt9fepD8xKI3LTGw6iqs+vbA+MNpSSjx3Pj66mNP9MblIPAaUsLFXin2
kagBi8eVT7OBGlB8LmnVO1OrWk8Ao0xpvcBa7dPTi9NmH08Cw4sB+6/BeRcZa/uXi3Z32GmeMkmLnnFVrCVpLDPsWsk1wk/e
BN5ZXf2eDb7Kjp419DD72VlafuqLT+e9wTP+sd1vDsVH8ay8+NL2P7d7zwftl/LL2Vnr5WnrZ6/c4BfxSX5oH5+9aPZ6R/Xd
vXBCuSRROW6dd6HhgDKCD0k+n2c72AH4kE56ZJa/PA/nBPidFkcL5a1sX5+A2hZ/OvcL5Hz4I4PWu+3WsPOqM/wHA7YyHPAp
9IzYriwLyIfbqXoedKIdn2g9kvHqrXgdZhM4/FJ5yGrigjZPFwB4Eau7IO+galqbFdC0Ymp9QOyKznI81h2n4H5wBSXw7rIs
wbLHRzvPYFVKc929oLlu4FAWKpPHd8j2V5atK8VjDWgDdb6dpP7c57/o5cgfdf4rVyp7e+H4j/vf4j//B5z/XuuXcJRD10oe
mmpAYUTaJplp2bSbrQvpCFAYcMqeiFTyI4UnyWK4kiLFLMk1mIz5SEb1+M68uK3KUpwtYSWmT3IBUB4YhCCQOLeNK8MEWRDw
vuCglDiCLMu9VvwUUr8GwZYAxyxsFwvys2go9ctsbt3oEwyq68VdcSxf0Xatja8NjJh4hxo513Cmhj6RMTTxltnFUIWwO8wp
2BgaOuOFMu9rA8Mb3ODDgV57WOegVMR+wqkAr8n0SeErHH5JyfldguUFeYGtedmPymxtYQEDs3pAdO4fpQyI9I3yBwadTWz9
xrCWDmoWro2pq0+inunKJCrmw76WHqfzCKdeKunDFcJh63wHdL9qUXwsPmXFX9Hr/ghkCgpyQjFRvLfGwrBTwdtVFDjVIt7R
jYKBphUvgXApNRRaevtQEzjvymCjNVbs2G2oQFZdpaPzUFkxDzCx0XmobDQPWJXPA3wqJgBZOeCVjQa88ocMeOUhAy7CwKJo
/T2qs86AaQW4mMq/8j/5gm8DqTi1Zt0oE0D3TWedbqfs+51FltSDF5S3nA5KxXULR8Ek7IqmRhmJrsnNkOMODrI2HyzfEeAh
WHnXdZQduKj/3PBaPjqxz9EkMZiYe6wvyG/iloByubQV+9kgcun3qGYN0X3Fp3vcOIDweVw0i72E82WebHwmDI6Etw5GvkHt
LpdHYLPBgjzUqZAzQLbg+zzZdkGJBgJLreF1cWunkrh2Hs4FfSZ4sAkXVHBZSaeVh9BpcrS2bQm18hBCrfwrCLWyBaHuFaQf
uBC5KJCJ45EeCriw2Fmze8xD/DVI7iUvuXaLDdDBFE0rSVIWN/E5T6STtsCexaUSjzqYhwaYodevAo6MIIw5szX2srKUrf8G
0mStdMjIr8Nh+QmulfJBpYZ2VLfYlj5m+QV8wMA6+niE9zvzK90cjZfQ/cbCNuZ6pVa/KYcs5/NYZelGUM+HE7GvoarO8vKf
LF1sdY/UoGznR+L0UWwddbrpcCVtMtE/uCyNlfWx25y5XXyupdNrqEH8jruDhgBTmGlmeu3N+vh6bk1YvVSK9GTNE5IoZk90
8oxUrTJV4+HYiyj1meiEikcBo+TNanh2yuvxch6MmHMUNHnesI5vBR1rxxqwiD7KlOKLoXX0kbCOjstXbHmPpC1vXDlcpEdR
++e4okAFR1Fb6IhBbfx9hx9WAhnIteYwDd8PAib43PMsI08z78U07mVzAaVhL5wYwKpd2ApttJAWl6/uNe6KpA7noDiAqbU0
vQcSJivMQgOMhZwJkj0Uwl5wAY+DzasluiVsDiIQBDjkQ4AVClTBKTxPajTEHeOrx3EKSRRKsaMM+bib2iyTCltnxyIDFBQ7
Fxl1h29d9Edn7eNO82gnG0aPSHEOi0Rb2rPLhAtu9V0LfPnYA6g+fDABpgu0sfPRy72Pmp8GOhNpe6PeKCuE3MXWPk0ZYzat
vmEYzeZx3hNZ9NcKj/u1QuOusA8PdTGmZGy50G71TTn/R77/aFwBe/g6bayx/6pWy+WQ/r9SLe190///6fX/+PTTczSdxQtF
z+x3QKSGhhMg3s/ZsaFdmZYDnJm1TjssWwySJOrXLzAAcJwFWODmGFJtQ/eMwaTRlzQCCxuHfQ1LMH517T0ZmXSxXU6HDZ/8
2+37VAqv8NGTm4qrl/rSqIe+NzJB52m87Q/WEvf/Xi38Hq7Vqp2EmpKWAn5jlBKpiEYEoartcM12TMV273kITWmC4CNKKeGK
ZMIerOnbK/h1RVqk2eOzvVBt1ZbBr89TY6qXS0n10fRB2UnTp8M267Va6U/pbp8+ZHC8Br+EhwutKpTBGvwSGeRInWCVmBon
x6Ea0hwjYEH1VqY32JtS+d1uCMovw/ZZLwiHkpS26XsDOpY6x5IitiwSZlrEFsy/yKQzgQiDuVSzNUwsvKsU7r6geIRiXTCo
KR7mBADe05z7OYY0n66esFOMtiTeoyyXP5Urn8p7Ird2wrr9tP9YJU9tAe9hHJp8YhJHe9Q5/ruCIB9t0pCZqCErPKYxZ4/f
ZskG7fHb3G7hcfFtubgAFPuDQeco3S02yZjO5AAQouLt4aVQdCX0RlE5ARTiQHayWZYvl/fYEyZqsMeswnI5Nnk+D1jUrX0T
z+e7POSEYqF2vtBtzbVsGJcG2/l43mvkL8z3pnVr3rPsDoyTZzLW7HWl3If2YnJ8To4TJrsKky3r9vUrlq2eFGsnOWyFM4X8
s3uoCd9q9Nkr2xzi479oK4pliWMp2c9Ro3SmOe8dnt17ruZiTxm96Ea5yC/UbLyJxo1I9BYZgpp9rJP5aaiLtO7TnBQzb80M
EaOHLcwVy8IE5bAK/4Yz7BXANc362q1okpY4NalOII9Wi0GsOl4kMj5LntM++cSU+J8y/1Phf/b8mJnqI1rGgnvX+I5fMe72
IYG+eXzcH/DgtyGnMXLGVyLbhuLaqkOj3o7hCiCggXd6GduZwGDwjIC7hzIoP+t3bKjPiT6Xth6g2p0gK0J+5ljj0Vz78GmO
TyXj7+rVJ9NeaCPTHX+aubr4tJgb43RGrGhYzoKJFYtXmf+/njaSLKH/QPkfRP/o+6/1b/4ff6z875nLoxLEMr/GcUAa6tAT
r2QYZIz1BruQdMdgq2712pCAZwY06xd25FC3p7nXjWTDfXlIQIfJXv+8dXxURoUkb8lZLrAtzA+ZwzPxIOl4pmvopiKMSADa
pTy2RN4cxQc/8c4IM9HK58pGTSYwlPG1MZvYuvk1rGx4hPnDQ/gA4la5lFI6mkqRNmXk8AH1Th/U+RFeq4zICMoc60o6+jbT
vYl3U1NMeAtaDFJsXWDNC+3WZHt4GVEusZpSajyzHN1v+h7xtBYRNL0Lu2TXg5ig9d6NXWKtza/thG43CZLco+7/E/cIDKwA
O7oxnRQp0FsRxIkPIE18SQPQNfy/Xq1Vw/y/VvvG//9w/Y8/9SzPjnVcpfnmRFvgE84iDx1dhqyHlDK2Zuwl8I2ZbkPd5xrK
VJbpMXlOVCrMJ76zDbrhIP98ws6GF6xcxZtM8qMp71VLDJ9rkCeoTrd1enHcHuHDqeJa4GPqUYFRRJDp0uThggB8NFEG+BWZ
hYIgdB7RkFKRn4/oKzT1tzTyKPo2EmhzY2hiVY845uPpFSlw5HeDXtZI71S8FJS74UwKUvkOFAZRX5Zc1Emshr8ieo+7NElI
/x2F30foFjK6As4KfMhZVzr1CA+T+JG/Fy0kbEw4SmObWcY7gjedaHs0mugwMRPdHN9h1H5AjKUbDfi1I+CmGRzlH/mXMV6y
iJUqIxlNDXOCOq26REgw50ePeIOm5aIjMYUK8lrqno/gfDM67XR/hnF6xB/2SD0CpvpIwsWeT4jmEDA/dkgcEDE+HnA8EVMD
gKEER5FKQpU0RQkUA5am58e4U8aOqJ5TeyjS/NuklV2glwJa590XnZMROqy3j0M9QRw9l7MJHMantjWnyL3CfSTiZxaoAagk
1MDu4Ju3KyoS/Xr9EbW91UYASkEA4ijl1RFxmCXZ5jXzbqw5rt8rcpyD89YM6F2tyGeKz0OySx2B4SdS3Q3UmbtLzgDCpYMt
yscj1KqOPVbmeK6jgphVStWDmK6WsYf0LIZzR5yhaCxuqvBrBIfsW82ebFqHXtOYFmGWiqImMjK1MmK/6sFSib7/GmhIOFn3
5GsEQGKLXsnPeKp0U+S+QFtqP4SDYSvg4hfs/Flz8MtFu988bicjKcB0AmDKiYCCGEg/Q2VMF+hQCP2B3/npTLty2OAf3d3+
YIh/Edaw1cONLJ8HQs+j5yFtaSvwk40EhvNhzSRhHxjCr9mD0CA/sBfEpDd9s/zRo89/rfzRo0crHikPMAbas4jb872CJAgR
XlpSVFlm4uaLbGbEeVla2CHhC9rpNP6HzCpUuC4KSw7LypUDUZr/B99Tah0MjoriAIlLXCKgLZvkCSyAF2fAojBLlpD1+RGN
Q+ApDggJfn9IgIkIRa4OXM+6NVfJRVEpyLfKDG8yXKyTW2lAWlKfNQhXQ3klKgxAohqeL7KhPfKiCcvdn2JOIR0pGx3u3w/Y
5MIiwOp9OVD1PiB9ZTGMg8T/sTdQQPf5nCqwbC9ybCFzhEifjsAhUiDy57ZgnBpMS0hxR7AKtBvNmOFwoZJCkhwVVgkz7Yts
qwvRKK4o4omLyUU49d+vOV5gjYU844iu/mce//+SEOfpD7T/qNRqpXpE/7v3zf/zz2//0dJs29DtfFdfghw486J7ZPEwlWMv
ObmxH1mfmG4TA5RReKCX+mxBaoWhZsNO3lh/y5mVegcRthxyy4eF0n4u9X3qe7pO0lCTofHowjeO/2JxiPIb5M9ZLrDjO1Ob
G2N8B4w5Yw1q8Vu4QoHfv5XIf1WET6SHt7Kmxa5haxxbEzKLFZd53EO0UqAnAhzSGePGwF0llQ1MBvjn1vhCf8Jft0T7WsMR
8XQI3F6B9fnRCC1jNGDm/luYwAdNfUZG+PLuF59xFHoEDCHBX8YcX4PgpjsEr1pgzcnE8c9Txb0Ks0zAU3lj0/KOYSKOSuAA
RtEK9AmHVytIP1/H3/BolITuZxdVP0d48ttl3eZwl6GwZ0z0+cJykQRANESN0BFJhF9eoe6H2VPnn6W9K1h8HQ7QgC7gza0X
rKaRB6l0qc3u6ZVRy8TMZmvYOe82eIA9vNzdQnwVGvDPFGA955NkKXa9P4kv0r8IhJJJqqnEntm0gix/7B+o/rltW1vXTW2v
APDqfoYeQLWqP6YIH97DtHJVeixCvFtr3gX4Cco7OhyKsvoHevWMTfWDUqNBsnWeVhQZ1Iw6L1Dnh59e1fHTysiwkyMlBmyK
P3qb9OIt3vt/iaduQ098qM/aRm25ZY+g8UAa9g0rBB0rKzA36aTJoaUJwO6LGrCmhTuytdU3QX7sWs8mAYOQAn/qvGqPXlWP
yMP18x90DQItK4blJrdxAqQVo6FAcS9UbNghkGso++2m99CffH42aAriM/TV9iARoOWUGtfUTnxmNjyjaLlPcF7Vv8qrtTEv
yOAQ9l4oplycgtLhN25zASQDNRSsV1QLei945b0wxQIR8TyuaCS9JvJrcEvq62MgS7ovCe/0WQkRPVJlW3gLI2go9HZdRORI
JIVY18YEgkgOnh6usCJiOj09Qi5Z8tbGY46FTYiVg6GnPzftDvfUrCTERN5m4fhxksMDHBvUPXkW/LVfrzam08PLRqN4WFdk
rEjDm/RIOP/hE+mjmWaObure5bugXbk6iOOIZ9c5C9luISngOJkH4HkhzKzZBJDgO1TcxoP64wfsO8Hw58JglLfl2YzKnzTf
GwDL+0b6cU6ah8ofSFEQ49ogCUlimEBjKiiyKw08WSO7DycVpftrn2bnXW403oIg73W5fK+Gc8z8SuJBJhIE/o3A3XYFF/J7
zh9qjyPSqDJMgljT/djI72GI/j1SGBcJXdzm1GLbSeKUIAZ2G2yqGTNyxi+J1sKNKDwKPQ/RpqjT643o5T3/rdbTYI76Snx4
wGYmyzvTyGPyifVX+D1Fo56o7fJdJRBrh7LjH+uWMkhanPwigx2Gv+rZMQ9Yc3LzCv04T42pjvFpWenpdpC+C8DqAW66bes+
vL3SGohxUe63eXBB/hy3e6MXndP2UZo/IEKt4UU5PWgfKDo8642geGzJAiQFSzdQKN0RddKpuKdJ0zuy9eT37HjQCJukG2BC
CzZxnVXPbCHrnSzS8sWrFa8YvhEljyLMemW15kk78FDFzkfAqJEv3edWvN0HLZy0+TsLJV+k5WlkA19a+6Cf2HpgBHagwTQG
T0kY3jXvp7G/qgOfWvUwDKpJlvZowdk057+/Kv6Rj/miUlICR6CVCyJ0PApupLEzLGaXMFo3U2K0RFnvKIJuH9nGJ9wkcpmV
AN74tbcgkCDL+XXnI4G4Z2llrjZ8H1DtAZPPBayZ9dD8RR7/wWjkYwuO+QDVRs2OlJZdy0LN1nSJhuZSJ1Ycj8ejS515T4k6
wosML8yYEXybWpGMEOAGCM9v1EFRSTJQ7Hm/NDo9PVonJJGU+mWO5qGWYX/mnxp5rnso3wc7Ih61a5+/kA/a+TSf8tUbgGvq
Y+oRsPuBbk7gDwYdscynlHSmmdqVPnkx064wyg5PPAfisLknCM/AwmeG2XdtyCUt3Q0IhnuYqn0IpZZrHIhMOF/4rbWW9ktr
cWqgo3e9ytP6ugbzfjnTh3w/o8RTGFVpncZTjvlJ39uo6sF0vpPpJvQXvc+XcwnctTXTQdA2wY7fjVOP8A4Se25iyxxf/N5c
upZpza2l46eRvhy6DPTAR+xRZFeuE9aPEndYyDvGgyXq22WGI6DdP02FX4vbeC/aeB96wB6kUluU3PyBnSy+zpiWK8ljuvWI
rtmP1vS1f9wdDJhcnvdeTyldmWjedkzzGPvQmFhTxgXIzd6yRMtrenL55UVPVFwXDyn0DM4KmTUQJkkpJ0MkxUnS+TmcBUhw
z8+4BTd8FwXgEzC6dWfm2Bfg7lFpS9dRjHRREcvV3eBFCc8T+tpdTyXY6WGQdTqD/IiXHKltNGekN+n0/hCVma97lK2Kpfhg
5WHY3M+vRwZ/e/X1B8hkEMvFJpVpu5QnzcB0BaHF6uxD52BpYCHsIjZoPVKrvE2ttdagW8IiQxR/bhMsRDcEGjrC+2CD47r6
gYWkM3y73z/ve4f4wLrTSSr320uFtRxr9eRKR5LNS5ULz00MTDfvjGzEYwoYYdhrLa3yoVT0+XPvViBZWxOgt2pF+tdtpA0N
gTCgYX8geAdGC2tmjO8eCs7vwnbg1OFQdJjqGl1lbuv34sEGtzEg1jWuVPkDbG+/SGsxXUoywg0MyOeZ4SaAUpCprx9gumB7
smrg6puMXBjMWiRkhQ2pLAmJlWB8Ok/iMtKshuwPuBeOvPls5JfSoZ+umH2hQn5iWTrkwIa8S5TjHUvQUZ2k6Fw6GHSyObvF
gIwiwDbMK95pk6jzhN9bnza7f83/hA7t/s04GXmAFMRFOlzGLIsWFsLYhYQs/l4yhiDG18G1mWVeOcYk0EQudE36KnSBrPKH
gElDHGdYTzWr2UKEXBKa86f3qzOCz28qtX71+/3+vKUfByeVtNQ2nrP61pNW/8Nmrf71pi2yMIUBFfKKOb3okp0arkMrPX95
5+qeNR4t3SJkHIiM/zIsvpB7wBpysS8vHX9pj4jEN56Ov4b3QmJrn+npUfljPD0qpdRXcvSo/HGOHtSJ+heaAiJyBJx3rfwC
j5jJa++zJyLSWOrPb/89x1hsI1sf82eG/8j3f6rlSiXy/g/8+Wb//We3/36BPithI3AvHtWx5mrKk499SXu+9XfHvLHe41X+
HQ9I7Ad4KjIRCgqvDmymTV34jdHOXlx0j6poDSW/lLeyIj/DsLFD/T07G9YPDtErvX9SK5VO883+4GsEDPSv+WMedicNXCEp
O9XsdUfnr9r9fue4jTc16vdGHu2QMQKWvOGW0S3CCx3jnKRT/rW0VycoWJ+fHo96nWPhjxUopgbaCGkTRa208iJKvqSmJ98H
ioBfF4N/NFiUOcHpAO8i7hh0id40zwI4JuEqZm/iPRP/AENwd3boht7vRIpCMGd4JBA1I8Paf+8M8bFSNmz3z1Ip8n/nhrwj
Ets8W6qVZrd+XK6Qja1vjLvK5MkzJ6UnT2M0QHy4Qpa9XoAT1aIrzjZHFChzxbeIAQ5HNRAEDYedd1mWr6VcCv+OXjXxUjI2
uiXLiIX3LJMY4zISUg+KB2LqyZB6QUW1UPJJDLgxU8iaMISTeTuiXtDTmzpGc1ijOl3dpyN8uGVFbWl/x8/JrzUgPT9Y6eyO
KESYN8KQXxkYhZreuX7CegOmua42vmZZfGnSYpWqk0v12yej85+PSqlWDQ27W1Uy9B4OpZX3yCe3MitXfHKD8isniAf53GKK
eAxQ9phP0e66uSIcqqtxaG+JQntrDHCkVqJwAiW2QQHLb0Cpqu3LcOg/fIKOppyGa4HXUJSkmppUjZaqeqWesvsQHxDUUo43
Z1cJlJu2CxR5tdjlJB6yPR/R0HMiOMKgjRS/UYSA/diq8q8nNN4fcYwoyGFQZxVi4hQX0l8BXCVcxFvLCcPnOLJIwq0aUVGr
yqcSfq0I5USsntvSo2rodbMLkx9h137wed90WxQP9h23U3wPOIaCFia6h94Y+Dz46PJu5BjzRBri1NDrn78aAUTFjlaADwcY
TQP0tGpn1FC/pIH0fk0j5aWTSW/Y7J+0h9RcRCzYkZiI+fH3ar9W9I6h0xy1LvrxI2FoGLtlTf89AyHRew4wrbo0pTtNBvAa
Ox99TO7TMVtdCIfxtT5+D1iEulA+ZHvwj/vMl1jpw3Q6ncD/042uL+L7iftHsBVsYmNTWGKKJ8cJQ6myJR6yN7PloArYwVF9
qyL8Nr3BgEaDBx+Vd9+mO71X1Vf1t+ndMMStLnBw13LtO9y3yqzC9iI2JMctYDaD6PhgkIIRemPiambpj29xobxNN0LYAHbG
YuTeLXTI24NvtqXNQUBUk7Sley2/l+D70sG3MeY6QSMQC81xYJee+CmXumbr9ujScOea857SfZKiEnN3CcllOC3gF2B2+O0+
vcEcinkUs8gHIK0KfWlbd5YzN5ktlDIJthSvqiMMtOqzHR96gOncVEfkXb8N48nFtXbyepO2rm4/t6X6Ri3VP78lAN15sbYl
Y4oE9JlN+byYGk2vtIvdxPuNwGzs/BaPCo20FwUsxl1hlfdbGo84Eo/0GivfOOsC78qc+LvAhfsmijESt/LlUmnjzsUYB8ck
KUPAF5HnkBeYIiWJyH/1rCUaHogOVqMdRCMEBYeIXnNloCwBY5ORiRmC8Ft2UbkyoXLYEcl3fzG+mHzmyaa9Y9/pAw5O2vi3
pYGWvASt02NZkrsUqcK/FM2tFVJJSYXbjmyBq5oCp7eVDawWV+VZURy5J6YD28tvfnCC4+6A/cjoeUkGJW7wHtSY0+NGMOfj
ubRT9k1t0WBGmwQfkxRgEx6ShDaEv6j/hiS1mHeM3/Uj7xHWAJRQ1PqP6jOSgcpF5RtsjsUYYE99PMpwqvH9pBbkJJU2rTxs
gNYM4/vB58n1eJH3Onx0aZfSASlCtUEHEPc76TX4Y9AXuftChbRncLkOyYBXl2PfELblAv0DXA8K9A8+VeqlegOV2vxXoww/
mFwt1RqVEj6ZR4lJ/aBXHW0gMWhjq+4EKj6gX6ofJ5QIHEe/E/ajkmZX2wN6lqOHXoVtXjyWdUDcB5zzaPF5FB2FDd7M9C1R
Y6LeiPfiknKTwAdh8uBZI+nkT6qnpROFnlxudSCDdL8NMnm33Rq2jxsMZZOPgj/ek9qHTuelezo409G8BEe9lcdw8VG1HCFo
2QRwCUxNqFq/van1Z7z/S6TGrx//eb9WDcf/r+9VKt/u//709399Xb3vE+/PtKzZDLgN7JjZ/9Zti73Q3usUGgkDIzm7bOA/
79Ucsl/4o1455RYvekc33K+V2BMsO8b7Pf/KjgW0CF/jAu/8Ysi1hNwzNLx+MAhjOoWeXmsKcSfSL/iA2KjffP2wR8SiNTd6
SKw9+CWmzY3euIqpt+6dK3y9JwbRrZ/0WgVj/bNekbe3YnrykPe3Uq1mv99p94NvZSHwrR7XClVY/cBWQDsturLidadUCkll
MOwfpcWbUemEN7qYV3DVQ128RPCxrsqn6qfap7qSv3fCLs7Qt9J7tKs/6PfoQjKNSyGN339Rvw863X4wf9AZHT8/k9/pbREb
8AYiQ7sBesVp8nwe+xqYHJNNXwRT/Gq2ewlMkZ49hJU3wbLKo2A5lsuJU6ToCD465cws12HZcv6SAvPzU+vYmllmjke4o5Fu
UDm2f4SjmM2Xa/UnN7ldnniAib9k89W9JzfFikw9PMIBzeYre4UapfPocTSxAlpNVCwfiiJPGYLHkGi6w71aQssMhHN9NmHl
EuciMFsDZdjbwXGXt4E06sVicJRl9aCqYFALgeNFpC/sLhyUa8HFQLX219baj6l1sLbWQUytw7W1DoO1Qrc3g32FtPAL3uZV
arVQan6GXoz1RGLjBCdWFCe4Wh0IbrDPcpG3vQYHKvSDcJveSuTu8+nn7ZNOl7OQKXub/qFQRsU5AwJDigYAsJNXcvfpaDuH
ajuH4Xa8Fb6mHSRZ3tJhoCXpoUhNBQasFmhq5Yht1FNcERyDWqSvsB5GOPJHwafnVrDwcinMwkOhbyTISPCbPGdVOX+q1cJx
8Ws84/+1kewmftjMFL75cNx+hdYKeHvEryL4l7r3Zctoda+qwh+++uBodVt5xL/610XHQx82GfKFq+KjymVviNVwecpgIxA1
ve6lK5H0omHvfN2rB8v3CN0u+J3n0pIJO7cmTmWCb+ZDp1B1beVjCv1Qx+ijyLpnWWGNmEsTvV/0RoN2C43eCH6B4PP7luWC
PKzj4nrgS4hQMJcSQ8ihiHYFyBLCfnl+QS8uZkUqMAV6SAtYLSScdbo8Mytyf6DcHJSqU5mU5yM+9ALOkElBCk8P6TE3vEw3
MMySECjRLnAXM23N5RlCtBLJaHxAyaTFFol4AMHXVShDEJyXiVE0eY43ompe3curB/Nsx16MJpfzNEZQlXzoXmb9Blky5xc/
xzFMW+ZIti/rOIYCjotMPEufzKfaYjGqj/Y4MvLsIDDBNyZHtnYrMsUJSGTyaeZZcsburxl9wQm6n2M4cZiBlBfTg1t1pHfk
0TCd+hPof/B1uxEPH4tPti2+pA34Gv0PbK9h/U+t/k3/8x+g/xloUx2VQJP8Ob6uOODRiX9kr07psVuiMtQDeZGsL2eGOWH6
Bx0YKd6sWVOmECYQZC5ozW1da6zZpWDHRebc8oD/qMVONPGmcOAYJ67TPWmwC3nPFmwFrYod9j/EctB4OyKo8s1MM2GTgnrW
HSvlq6XD2v/AFx+77VftvkBdD8MT70rC9mo7LohnC3dJ7xG414bDxHLD/v5I0cGXi+++jqYKt7pyI09KqOBaN1AD9cFFo/GP
yu0qPsWLgWtgjcwX/A1ekso0Vw+Vem6Ymn3HmvzFB2NmuHd+eRTxLlHE86ZIBKoOjvClPXZnTL/kjjrBYI5+OO30zmU6Nrob
ZDRYF/bCF+cX3eN08CZLwdQ2Jlc6aSN1H0XeNkkg0Rt2PwTGXHPwIB0K0BhqweslyjK8iyVe3WsuuUhsz0LjVmJL03tbIx1q
XayHZus03MfNgoz7bSaUhrWxXCws29Unq+CS7/8qs4xV1SrJ1fyeYlT8rjCnFrxlwGnZ8Tu9HBt8YKXhdZyoik9IE4BPuLw/
cWueT/whk4zX+j1JWbCOvPe73zx5x/mbhfxNdEhZz452w40SeK1/Q/5/e3tbnMEY5VEXbYyLeNG+xKj9xRtDvy1yDTWI3BSA
vFg+GI0Xy8I/na33/3q1mrT/Vyv7of2/UqnU977t/3/ET2bpwFEOTajczNNUxta58QxqDeEE5jhq4hS/pW7guL+w9RtkLuyI
kToklZKvbrIF6iB7cELC/CyI1fQsEFaiZ9zZx/un/CswVUrAMrjEMplcwVnAxpHFx+RzUAq3jSwWNaBY6Sn8+SuvVZjp5pV7
DSlPnhB4AjiHUpT9xnhXmOMDvtnir1mg17eTx7m3zpPs28mTrf8WERF8mCn73TznRSZ7KppEy1FolfrcMd3s/E3l3S4wvRx2
qCRLmfioZaDUXkwp584JFqrGFDImsxCoWlwp3GrUQvW4QvZvwUL7cUhFSh3ElHItV5tBMRqOJ7y/T6hDTzjGTwilJ9TmEwL6
lB7PdN7M35TfvUOyoIINpfguB9sQ0JFs7lPiwU2kpad40+WTnW1dYfCtS83OLsbuLoO9UZ8RcYgq7WxmYtxkdqGpDCftBny4
NPJKVcjNuIY70yGPADA4Qj56pFZ13DvKztwaE/e6gbq9H37IFIBWgeSw6Ry7z+UIOdGwt5YK+gdXNydZwIkaabBRNtPqXbBT
S5tkcrv0VKw2aTDZK/6kluzA1Cmgz1s2Iww+YX3BkkGVStarQAImr0VEKxdqDhMkoI+0fhveKt6lmJiN0NIVoHDcvZqmfouP
/84NR/fb5LZZumj1kaO7KDKCuJsN9QN+NumDgwYpE6/KIwE/66Edg2Z8FySke1rE8HO/y6I4fUYDcow8+OIDtFOplfgXnhbT
shxTYqCi3D0SgY0P9doKGaDtO69EjAi/kgUWfiggXsFvBeB5OaUFIF99DtQL1HZBz8agREKhHNVZgObpBVyPs3vw5DJ/rxOL
Or/8J2oH8FvWKwO8GyTCbM5jCdTOEbZNH0PrjqfRwOGbijGMHsFH+TzHA0phNvD5pzJtrCL85r2fsZAZ2DPIwKEae7kT7Oi4
wFlMni34Jz/boGxiSpiLH3zIYxolF6TCEnvGzjT3GradD9nSrvhsmNkyPm+UzUKhPADLsccoERdIhzdxcznW4EyUb4jEcGBD
fI/SKwzWYpnJAWCYtiHhB6wig1WQa1iwH//gwNoRjOd9QRgAZ6neLm6nfHAf0VgXtAW+/9y6NmaTLE6KHZ4RG6Zjl70h+sUC
k3CBCZvpUxdBE+vDtL29H6gWZ7a7a+ti2QinzsTw0BzR77scXzs+D6S+0E6ApPPNfOsPlv8r+yNXny9QY7q09U3PAWvk/71S
PfT+X6VaqtS/yf//nvK/J3IhJbSsmWVnx8SccW8as5+O2AHwN7FeM99PDmt71SlU9PPrNSV/WtImVR3zvaTa+PKgNs5sLkMN
r3XgHDM4/ZuwCzkbiVKoqQMxxNN/K5ZWwLzeZDxrq+bwyS/D9lkv8y4sqMBaCW7lmMJfPHEK+Agg8fES8nDMKTjuBJWA/KwD
fDyTWS0ZiPxkuUCervjxyrrF3fnNO7kFrz9gbXPCSjxiveXD03jrPE6Tk9OTXBo+76rf+SmKKGAu5S6Ed0PHBpKpXsB88QOU
kKGwP4XF0rkGuQzVMQ2GZ4VdIjs4JzhdrQuoz3B0sRaMJ0ITEtg9bRtSYCJQvEcJcpGkIIcoiAQGVccm99LtJBtlfP/Jx/ef
ML4KMpjw5AhNeLwRtstQEou8+acvw9gVLxHORmVF6tHxRcmjLXftSo3v2na5gAO7wb4dU5sLvFAJNeHmVehwhJZGdiMD2Ppc
AprDLzlsmvZ89r//n5a368tcsfN79GLL0XlEneUUsXVPK7yngrQeDukBva6s7HVF9lrQLdNnwJC37TA07Cw0kxClDnPpTyyE
7SRAavWb4PVN/ouR//ZqnofAFkrgNfJffb9eDsl/e3vf4n/9O+t/nze7aB/cPWkPUHeXekTWn8i1ymjQvMtqh4fvkFnuwddy
BQ/B5cMqT6pBUoWe/a3URdIBJO1Va5C0ty8qVkuYdlCnxENZsIrg4SumVsu1g8N3JBo9QktW2Xq1goGvIX8PGil5WOzVy5S8
t1+XyYhJeX/vgNDbPzgQyYhN+aBW4lhXZOkKpdfKdUqvl+oinTCtIlBs9KAky+9j+XqFp9dre/DzjvinKkOTDIWhzF5YdtOe
js2shr89nTnKi0KmI0FAasXR4k6dhUK37yuICAQK2sECb+x3b0pkg8QL/DWuQPkd7b/QrpS9XH18DbtDtw/bxSVg2vC1wTap
gsXxH8qYuPXZXPa5T8IUSGUNqlBiDa6iRCKykL8e2+dBbMVGB8BCmmWsP9DtG8O8Ql8WxxO7uWyJX0Rdb55QToYMX0SWLggg
FNd393ZBLn5rvzXfifsFeb0QBoO6KxR6pdi+CxL8XFsoqlLAQ9by+ukUYDnPsznq7lPeP9Ll67qpXsB4wuM7lG0DR4F9fhRY
xF+08CkBuV0o4BB9Lo8L4oXDhjdtpeityRjmBRtOIn7vxoUKSsFdASPg4PxyNFie1bxzz2JseKllL3Wu2e/5ZQ1l7Icwh0qE
N1b+KyvJjz+hvm4/2AU6xXBo3+H5DqlU+V4Ofa+EMPcGeszPBGNoT+0opHhnLjoyY96b8bsC7y5AxA/qKeq9fodqSlmO6xGf
sAxJotgL+ZmGl4vANL5IEW+g9jtPF+6lAEC88xZ6bUUSlUpzvtK8RvGrkI4fIX6nfJEFkZIFAKcGIia/E14Njl5IkU6/yT5V
Odcpy5Uw21xTUDthRfRWCDmlbXP5kuTBFbnH8E7njzDgjbdO0SSwQIvVO5h/pLdLqa9jXBMsqysLGxYs5SUrCmhJr1IUGObU
Ui4Q8Cs2zD/BwcCk6B70RViN+gnC+tNPkPaSuYSzNMa9Q+MmJPTE0cIwd2hGRME9rclydIsdn1hXOfWsLVlUlAdzTHzLTqHg
eKpUHLi43Dnp8qWF+D4TKQE+Ot5lxuSDXAVS/fKD02A/OCzba3XYDxP2v/9f1uy/aHXhc847wEE1ruVhz1im12plUK8zaLVY
hu4+P8B5quCtB/yCZA9/fE4H81b4p2WYWbRjztCYNlg2MPR0B8DDpek2DFnWtFQLfJLfTBw5fjkw0DV7fI1TUGRdyxXBKrCm
OrZSX4QNvsErBTnx6G0FCwL7z7I/OEpfVfrA8VYbujCVZmA4sSwQCpXLZ3IkElE7zV4X2sDXAY65fU1iU0iXvLqAJ8cjAhOh
iTDmGLhcgiziFUkAJForB2GijXIUoKA14hOwyyJAQVJ+GfIUQ08syubwpRky+o1QQFTU/SEqk+fzICayJF0CQeNK24M82kOr
QLmp9CZAeckkoL8EgKKRdQzMCEgs50FMkXIGfheL7GcM0oB22OIEMbtjtROyhXoqnks0zBt8a1FD3dxSR8tM7iom915sQRh1
e5ikAso/gTy2Iqc1jKIAkHv3mUo6RQkaUNL5OtA/4CqN1HwGSr8b3qfJCkIY3vLObM35n6JFFJGBzXmo5W1tv9af/6u1cmkv
dP4v12rlb+f/f+H5Hyc/cvT3vi2Nb4qAL6MIwDGEIRsNLnq98/6wfcx35I/i7FpWTqtllq2gOe3Zy9/Zi+Nj9n/+1/8lApoX
X1kTbWqZeo6rqGXtPaX2HsuWD0K1/8uwiiIk+gJOjGi/DVkhINWSAqVaAiT2BJihD4ZdG1fX+bG20MZo+D3kUFLvRA+7/Q06
aIY6mNwZM9SZFRibYYxDZfcPlLL7Byy7Vwv1Dk4Mg2axO2jKMQr0DJ3Rt5y8EAY1pVSNZYHcYgopWD4HJA99SB4mzeGo128P
2sOBxMKrwSPlO+9Bxmr3ng/aL3OwnYznABejjfKkZ7JBWUuVgKBifXcvWMuPtBCuKQXJY93VjBlWLZcS6pZLkWbHGkZZGxhX
pgZ10Rc6UBcTwnUwLoOs0G6FKmBCBMPBL+RWHwAcLXZOhg4oHWAwhSAaGEsjXB7kZnaG175ZdCILYoERNCJoeM8ZZNtnZ62X
p62fg5VEYqTi0LfBgKmh69dARX5fHR7ZzpkMwZJt9TrdYH8g4VlsDfToz7bh41kz2IhIi9QCAQ+OKjh1/fZJaO54xO9g+Zos
T9GlgxVkmPJgjd6ANUWsdIo5HawjYnqHpoZi2XN/CIplH6zD49WHWjnusZZluvoHDEZ9gsE6+se9UFsiNVwXzzg928IwZTja
PNRHqKqM8RusifQzZx08oEO9s7Mi/OqHap6dyYXvKSk1t432DFBINXndxswBz6vwN9nIIcbGgRs04NHB/+bZoRXf2sWrXdXU
IarAUA0d7nNBvau9NP1QQNgzR7UkX87cgDX5+FozUCcprFML0qYThWGsiweGNpCMcuYXY/VIVqW/od4H9SzKKIfK0TBI7QEh
9wYHE6CSPtk3A82Jnnr6q/hGmW/njMC4Fvf+28XBt4uDbxcH3y4Ovl0cfMmLg+CCRbIiYTnguzQP2dH565OkZ9/47XEuvbvy
U9y6/ciunDkwFq4QOagAC1rOXcdLOSxDyszVvYRSTRQtQYZpx6STYz38nyEHjmA73I6Ot8A9lgg2d0tCaOh7hPXUwTEcHJmB
7mav9Q8D1+Zcsruc+xyNZ+AQiSwg0LLXyak2c3TBQS4N3J1kKVhtIh1j7ndQo84t6Kczy7KzWLjI9io5v3LHfA0lEQTk/QB5
Sn1kEBwTOUuFj+Xdg/viFa1T4pGIrmwL9hCq5rGLGHwVO0VklFT+jQCA/lD1HPvpp5/Ill+KSWibSIkeujn2Iw4HLsRycGx1
E61FJeVlHX1G4Vgxwdllc4Oq++LPXPvwnHMwbDBQOirmXCKnx/5eAk8SNXMKiEuF0ZvL+Wsxgp43g2wdx64sPBvGujHLShA0
NbnQBNAoewzrljOsW6AH2QR8Q2bFR574A7nLbNAZycM5CQni4Y0byYTzSMyZgQwq63/5xLJljKGSlZSUy/lzSQNzew1SvKgi
aARGMjguOWTdPlV45XAfEUbAEoXCwlpkFQGQJwY2Z8Wo95qw5QiBzGkN6KYnCwQHX06tW91uaQ6XciWi17Lxv7KDHAHIlJCH
Xz/1Be5r6py4dsrk4uQWOk9nx9bC6Wu3cPxwfuN/dfFBn8zLpX7UvRMYRe2kwVfPLsNbjgap9ZGz9B17Efj2m/9tYCDn4d+A
HWHRU8NxG0BKMkGUZp4cAsid4QAJLCPMmSJcAmt+O3myi/+niQend33PTtonCQxMoLe+KYWYJHo6AoMoExtzCtg3b4MTSDi/
cRxoXKIoDH5BDKjFXb9JqORPMhc7vMYhT7YtpQYUKITAgGLGEdsTCOH4QmURFhDyHrMKSaVSUpPY6QnotQV+UbmS6vpILugu
leP2+WIld070ltMRO+T3y1ykelN/RysKP3BRqFbzvkPvy5W6dzALTYpI47RGI0Px67CmZ1LsNbMvm9kPNbMvmtnno8xpFceR
B6ujAhjADRbhC+ODPsmWc1HoBxL6QQj6QRg60j5BFyHqqEgM/HvPoF12G+Epo1gLjGJVIlANIVAlBPaqyiCKFUZYiDB1VC4e
C6QvRCTABAJOBzLncz0O9HiXg8CxqFza9TwNdt/8uvvuyZrf2fwz37ebdyTglmBbdHmoo6D0NM5ZAcla95y9fcEYKxYMc6J/
OJ9m6TCZE9YB/ryQzwJ8JfkA6bMkv/2V5SslT6L2Z4UYoTyoYhMN+o3cFfmp4vbAxd6IrBvxlsaKvyw1jNKSvfEEuBskofyB
4p3T/oBism660n+HFzk88IucWNYkmFsuKdkvNMNWnXt6sDFnIsj8FkQGR3sadAy5kWxpKtqIx0Dk1rZCAF906kyyji/J0q7u
BDZSUd8RtgI+RKfgzIyxjm6fsKDgxPR//tf/HfsfbsKycL4acBHH6zbFXmmVIVJQLUZ3zL5Celd+5fpm/6vU1fopQuvvJygK
/ZjEcslPJR28/y3wRao1/ZTOWUf51uocZ9CEYBNn58Aej8lv/J6+W7/Ze2cvJZADqcakWv9IQH/G5IZPxjvSqKVQKGRkHW3s
tsihy6sSEhZk3IcGUJ+sBK2cSp9eCUAIE89I793to7mQl4ecYh+zuI0E5WWarSHZEolCigEP9iI4NHzWo0ND8bqVoQkNCLpM
Az31ARzvI4f8jP8Vw1I+zHgtO8b8TFuE2pYkFtM8z/LkIL9lAEQXDEceyGcsKz6+EaJzppwh26rrOwfDirILvJbIUrVyjsYo
XKFCFdrzS30y0SdM9ytUctw+Cz/TcvRqSvsWr4/awgzRnSTtGNITsbyhg2VPyAye+CVMAEmQn9EfMbZKs8bcMULt4gKKtHkJ
I/mxXN0t1+9zby/9JrD+K9qoOKRn/K9oyKPn8diYhJrBlRnTNUgm7cYzim/dzP+3lv8dN9pnCv0AMN4mB/uM//Xb9DRpeAd5
FNaz+CQkeNK7gBlfvP2fX0nhW+8UwrryqvGTTJh/7DI/BThY4Hs7lBBgg4qVkcMxei7UktwMk6u8otcNOXokya/wRjEM9LRm
MiICj/XyynAMbscklRHeHA8Wmsntm8jxaxca35UbmaCBXGCCVlUQE+hXwPTnrih/uXRdi2oQFw/ETpF5lOP5wc01+8ow82ii
1CiXFh+eigJj2PveZxrRGBxqV7/zvgi5SvS2gDdxdCFnIsPwqwDLkFQv7PiA7EJDIfz+xDisAiWJOQJKDhIHJUZoBaRRNvPS
mOieUea1dZtRnFN3/UR/yq2le+Zc8WH3Is4YExzTy3mem8+i1VhopGmQUZqeAib5W924unYbl9Zs8lTauIntaEDqFUEG9Dkm
Ho5hLpZu3sv22wcAvmEbQLAWOIkcAtn3Zfg+gQgKPQ6khHcXYumHxKK9Ukye7Hdp83uCVhfNpWuxbPkQrStXNljbpMFacoNk
4cEoQmUWJMd1zVU3aa66vn9oUpItV9e1B9IYW9veXoatag8NJHj/9nJkYazwMDhitPAFXc7AUBMT+IpaYiWBX0T4gvN74uN9
69bJzuCQwjnKS/0DhvnQpwb8dUDS0oPXqFgyqDcw3OABzNWIfRMItKOGbGKW/mGMXv3VUYHpK6a9tr3yOaXCJSd7om4+xvgE
LBE9wrq0PpAnLYeL4yxaeOYnesMq4FLf3nitIRcfX/pNXmoYaPIoyPWha+/4Ae+ZyoyVNcivYZzleKw7caud89UDZKs0wYN2
/1Wne8JNx9F4nG/zqmn+ahPVjW1UqyVuo/pmfLmLEed3meoJDT3LSaPVtVarfNT45Q4fKH4l++hdIGpSgNy0xWJ2N1A1xFlF
UwCEPCBZ+w3dYvifkYTlN4IdMLhboTH3lsabSz6/BUEIOdEYP5NfClKTZKFau62ALhdaFDghHw87aG+2Arq/bqPwxYDEtKCM
JcpmeBQIXk3wfsNRJ+fFIDDt+KLUi0BJbDe+rMAoUBof0DlSLNSO0iixkwxZuHLmeNIGIRvTPLh+kuyAnyLQxAQukT7im21o
B0cHBSQzNH2je1MutGa750C72gSTKRZtDug5x01mECaTh8X1piJ+1BCuMkJVntQYnf8MQFFVly97eiCBJjGBAkUYwGHxg6So
hSJ9ee53AVePoU9CeOd/YtCoUB6pwQeS2vXjuaxql5sx2fo/+buCInyvaJvUUb62SrEK0m1b9nuT5pNab3sBpAGgZYtmxd0J
tpHIYhzd7QF6sJkABZ3Sjmba+FegtQnrSGQbeN4SYL0pF8tPTvo2TCSJgWAzHOl1rdwLPw5hPMmdJjBMM9mDM8smzYzv54LU
IrxT/I+/iI/kB5IFwQb9P3L+OayvxqUR333XjpATDeTzOw3E1PNL8VKRYtHpRTqjcJaFywiLoEZczFOkHdWpBsuKC4JAM5kf
Jgg96InkF94NqE399FxOQSe57V+Cbf8Wbhv9WhKa/m03oCT108NNy5EQVwpeC1xaicErwa3Gh5HjkFXWQGcJ6Df3r8Oiqpra
97QDASecGRD6PiiXRdh+3Oh/KHBN9wdybQrOAE/LETVLDzp00hNOdI+EYmUNNYiebDp38p5ko8kThaOzJzJC03eferj3Yngs
HRyJqOOi7zi1wmtxjc8ii3NYhKHqek6JQuBl0lfQ1nm48Ix/7JgY2tX5UhxFQdAPRdLBMPhXtrWEPeP7crn8lPHQOt/rdfz3
lC20Ce7FXLvALolTwfl0YiydRhWT5tqH/DU/CFcqVMi60e3pzLptaHCwxAIkS7vWwhOlsSfoCIlaCqaZd4SkaTmuMWZc0cG0
SwCD4TN/W+r2Hb5nwx/UhS5LnTwcs/Axd9XStpBRdDFLODXMm27HTDyP4H5GZ5HoqVxmkYntNZzwdTuj2nzvRgLUVuol3r3g
2D93MUi64jUQJKlF8MQW0QKtUAOtUPM8ErMe2rEzPxHdLQoRYerRIyFHUV5EkvJDuCYA3kl6QTPQXvot2Z9mbTRkFpfVuCCy
+nzh3uUykeiuQmxZ8POLZ9iberQ21jAMckCFcl3hPtP/X3tftttGsiU4r6WviEuVSkmbpEiKWiyXXCNrcalLi68k31u3ZRVB
kSkpS9zMJC37VrsfBrOgHxvdGDQwg5ke9DLdQL/MPMwCDDBA+d0fMV8yZ4k9M0nKVtW9tyFWWUxmRp44EXHixIkTZ9E5TSmV
6YKdwlS6b5D3HdCRUhYkAxJLij7vwVh01ipVtUHUfojeEKaOoTCXxUaT9RG6dHJYxQ2IGL2bUrvXbFASCU4/Hyh3dqnnOgov
QKq6Uuh/5mx8s9WGatYvLy9zUzCCLbuNS5kOAxJvwe+A7WHQeQSDD0tRT0URLczITqM8gyDdpYxMzCH73R5rh5dht8VDtMlZ
sqFMQeCJwhdCu8gwm4vt5o3zOnX23Vk789v6jQKG2l9FunDnaX8+dhuuz8Jw2gVk16wOreAOkL6zof8YXCVu2pfkC7Hx/GAq
3NThEKJG6zrmpOKzsH73zhDb3QcBdEHs0vnHNGid0itrqP1QqumCwpCg0COlai4oXfrZ3XVlCtlNxFqKFHeGxCZrIdmvbCoM
4Dnu+edZ2PwTYf/RYone3hfkTh/39uoapCZ1CYJpPq81Rnc4y3krNP1MVgKjs3oOLCOOKVVwt/cTNx7iU/iIK48HrV+DBesu
u+2XI5SZeOscM/8hVzi7IyeuWMTyW1EMws3btYt2CL/wb/Fm0Oiv4Z/H4hKult2FzV3ZRLpgItJXL7PdP60U0MW0Vj4DuOq6
IFZWz3ApIz3rRrstjlXmGxE8rTx8uvgQXWIXRLfysLv4sFsrP+yurCqN/l1hptGykUGn28DU/xPWauqUJwmy2ruu0G8h2Udg
y+joYl7N9duRk00n+vyLddcpuMvZNFEuQgWhAjBO3JWHqWxUoasv0dnOY1UkS4l1HA4pjA5OJQJBAg9deTIypVWY7OjXvalD
R9fxFK9AcM7GCNRT6h3H4J+ONy/gQUABhgbagxBPWzFXl5a1Pb3gFIi5isksxJQS0KpHX77TSSKUFljKUZNJjw5e4+i3Icvd
vuDKgPFEuDFo3TQG4YLKW3XQQ9cLnM2jOIxpfslZjWI/zAHySn9aEVGsvf0jTjd1FQ7Cx+Lp0sLTVXrvC9GtruKcaWCIBpOk
CyMsUaK5w60X4kohcBENOniRL83f6UogmYRhlHRQM/2C6pwpOupWRwyYf8ouMawCvdMWMOPxGiAC7NyjHXERtTEDXOM8RoIC
xrCDmQXzH9lAW81rZJsCekSao9g7bd3iMwpacEcD5J5HuUIbDZE5h0q0IpOBo06Gp5HH0ZfHbGnFlFzbLETJ40RhT30TNkH3
DXOUOxwMKSV1xJbWNMVo8yB+FQ4iANwSxtZT/HIEN8M4P16mmk5+EllrpdINTV+FBtlog+xcxHPdeK0ZYkJwZ/k1iq9PWXod
lcTktRddJU3FvPJKDY9eANhjlFLoLHy3cbIQwZIRD4Nm3l500hVMeNbUJXaAVthRS8CAqlSVGFeIFnBM/gkPStbaJvcFZg2a
GVuNVJA1kwu/OmYcu5J/jHKseRvFWOYiejTqYpdscpf4K6nE61ZsgZS71mpbsVbblZUVrQumwv03Iu7hsMy2Wi2tNE7ofD8z
JwIgS6tTrQV9qAUkCGsCKnWlcaCI2z3Y5qwUHz02Ic1UAdtYUAQIFB3/7DfFEt3/JXD4nrgAdkox1PIlrVCioH6tELfLLQaL
6vtio9u86mH8P8vmsaTYgk4962iiATvUxy3QPKGTObncGwPsKxiZdnjceB0S35M+WPZ979YRyut87z4Y/D/z+O8c/w3psd1r
Xn9M8LeJ8d+q5eWVqh//rVK+z//zexf/bVzEN2HHexN+tDfhx3oTfqQ3kRLnTSSjvAkd5E2khXgTaQHeRFp4N5EW3E2khnYT
qYHdRFpYN+GFd78Py/P7EJZHpITkEb+jeDyF+1A896F47iAUT8GJwvMHFYQnNQZPwYu+U/ikuDsU3PxWoXZcBP/QQ+2ItCA7
Iju8jtCBdYQdUkd8fBj+T/doNdEPC1lOrp/isnobJ1SUfT1vR41cirujfJYSV0FD40iE6xLyV/yNXMJssl90r7u9m65x2fvZ
PWGLn+b+iuaYm/A06f46RXz/Cf59/WbTs44T0jQOlxwUD/0lTxI+BX6XND4/Lwl/nqIkOW5St/GRmugTVfVchgB7mpLsvINe
wGN8k1AXvSECPE6pTnROGlsR+RRPcBOieirGS8haMz7NYk3hKA9gEDPmMTId5jtrbKM7rwo5bKIi9qfTVojjFU9lrXhK+tcp
apbBVlzH0ilCwkiT2jhio08KAeMGpLFiwsBStFgls9NAhn1JL/YAA8h5BtPGrzaB6nY6runxYaTjh4yxYgf0sX7KqCZ2SB/1
WMe1MTFmeOhp93CHYWY4zswwzoo0A5sCFWuGLp04KXzHiTfzWSKwDBWy1msDeMUAXkkAtiLMJKLL8OO0+DJ+FaumitVEFat2
FYkQM1wgrZJ3ViQbycEBomq4tHuWlWTFngHoNYNbLYGbF4Hms7TwM1wsC8N3lgMjYubmvg1bnT2V/jbDjXtSSty2jFDTRvlS
wdPyX9sNU9PucMwbKnTa/ilD1UBV0Ilt2lOkhZrJWx3alwIhlSZmQM5RlC9XswbbE2Sz140xiUt3iJZN6BRyt04g6blTJOtL
T4GS5qkh79ncLdAt1vKAviOt1X/8n0Ixwnx6ZpQ0zwx5j+uyq3qFT9Wl9ZjAz8gctuzp53pjiHGeGLKwhHfmykrSantSBiPj
QpvITyT8BEVMFeQSZoz+2RwU3QdI/1SSGxSYjPybV26yEH38E5iJswjGp3W0HrrSEoVPqVJDKtpOnCUU/Y5c+51ESxQ/NK0M
7iVd0270Zb1Ls24K9b4gTjBiH4V8vytLbjHtiam4tf22uHPbbWWgLI231fZDGwbcgZG2NEulqPpfiNtac/40dtmEjEo0N4Wl
bGDtENcpfGOe40m86OITND4siyIFSOjgoY1O/LV3uPnN9hbbcRsYbMh99+bHyISmtj32t2m/Tx5MimfL0+lSs9dtsgfXJ5r2
TjbLRRteMZX1rmW3e5fzpde9iC5Hg9BiTSKwFBzG2kStP2Ygf1qb3hQmg3EAtVfXagaT2YmA1V4Meh07RR5yHG94VXvYB2/+
d8ohbHPpyeRAq+OdzWeeWAtimy6mwkAutneGgo7tRcvk7haJHvmpUKEV3XgCTLYO1pv5TBPyn8YKuIGRv2whRW9XcTdpCSap
5kkL38Eu4PMFtkxq5KWxknWv71grac3GZCtZUzQZCIEoAzXayIY7o3gozkOM4BwOouZU5kxeHAfJU9YrBelpZKQ8WKQKZbrd
oGtSi2uAY5A8Bl6Gy1F6NAbbRmqsA2F2nwWDjPgMXxlraOQg03etFXuB+sEf8QxjKuLNOEM0S/7s0+zYyfB+OgqeYgDsAS7T
COT9IXCIoDz/ezIcLla3HRWWybxx0VU5Dkq/j2ZXU9n/xJ34I01/psn/WK1Wy579T7lSuc//+Ptk/0MZH/WvQR8dQMzx+mU4
3AMaOg7jGH5+HTZa4SDQpg9xRAsAzkRKhC21IqjQ710gLJrC8yOY1Rcg4LXmUb9lnpYAuoQMkgFtiFTF7BTE8P2SATuVkAmL
sLJqv1MhfuEtU89eGg57pbD7Wl+UYgYdtfIzqlLvgRUUGH/YFgiNfrQTokaw3xheod/tkO1meqzypi/Alwxn8EepOQhbfCSK
z+fjRics9gYRiDDzqsgVdbR6Xf9UYEzfp4+PNFqQHfELG8bpPGwur6C635JWYJ5419gCiOPeSCqMqPUEnN4577XeplQhOXDx
BE92Umpwn2MFFMKIFRULlHLddPgFde78AvQziQ6ml9MXGXX2TMnIA79Qyzrb/8Wg1Lu2j/LDAR1rhDdiG6MLBQH1X6tEsYZw
HZKXFL7365OT53I94UUhL5cRKFJCzTSAkmHthleD3g1CN1p4iWXLMVVys7I8izsrAUxgPd0wNta6yP3LH//m8x//7v0/vP/H
9//7/T+9/+/v/93L7vu/ev+/Xg7e/5v3f/fhL+sf/v7DX3z4Dx/+8cNff/iHD3/z4a8+/Kf3//b937//z+//TPziZW72x7+d
+2I+yD94WCiWFsqV6mJtaXll9dHa4y/Xn3z143/ZeLq5tb3z7OvdP/pmb//g8Pkvj45PXvzq19/+5o/f/+v3//79n7//jz/+
1x//b+O8CRPq8ir6/rrd6fb6rwbxcPT65s3b377/2/f/4/1/e/9/3v/1dz+8e/ny9E/P/uT//at/yvmmLDJCPLQvacyCgwON
1eIAFmpeNQYbwyDKszK8mEw/Y2wW2HbCMeIKGzHshY87cYAigjEQ4l9KO1FGK7EB6SfK4nj/WAUfl4NBhY3xAOYPhPFwmlkQ
o25EE7+cFRQfoThtRnrgtx6CFIRPVcOpqNVyIxFVgQb1eXy/MaAqA4aCZ0PLZSxVgVImrws/XRCVpcW8lTJEVg20rBvPE20g
b0NHiODZ8X5xhZTC75ga22SvZDeG74+eK2ywBOCykoIKPloQyyuWfR7eSiAhgWksXnQjtJ0XLzaPi9W8F+39ojPEEBHB0Ir3
jtdqdOmUlMKkyFlO8SUA/AM0LSpbuLR0zAkVb8KtiSf8UwxuGMgIYmzIAZJszMazn7XCdvQ6HFBACyW+ohCJ3mV067xZRqd5
uPVqFI643EW50arxzYtG1OabUt4t0JBB973m2ysrK/MwGgZrS7UyYwftVUqaqEtqlnMUa02gnWr/jVhOxtpZHOOOcXFxAcVN
IB9yJeHGn8ZDPn9DzQ3t3OYfz5MlKuwxZeTdj7QmUpamjba0JdIr7zzKsQsyiC5L6t6zZq8LYxHTApNRpANraOMyjL9qR51o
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
sdBYF5bfrOzwx9rkZIqF3mDfsCylZEHEDAlOioT2CI4lVgPTEowBWGLMutjadvTbkHgiur/hC/BlbwDxp9Pl3+k+N2PwuaY0
lHRGnTUpeX13+vDsq9Ny8dEZ/hFzxblgLj9XOnvwOYyYf5aE70kvMlNSA3bIEYqmCBzYt3WV5DbAZbwg2VyBuE5BMzbg9SgX
MZsq2KuRRbqc4SbRTQzRMh591U4QkJRSdg+Ot49OxOGR2H12cHiEq8jJoV4jJEsLlMxRMBJGQfCKlMBasV4LeV69C2pZTrRG
iF9t7L3YPhbBHJQiwUTglf7X4m9roUdnp7mWXKuOt/e2N0/QKKmLC5tms3rPi7jnrd8yVar+zYlHzW+9uiBZkZ43b5YsuedG
q0l4bE08s8WWiwsTZcG8Y7fbc56R+wRnA6kkdEuWRYMnZDgapLwJ/9NJRSVBdI1Wq25WbGkFGyiiI/sNst6RRhxjqPD2hIdC
wTqXRjaxRtNfz1uoO59236PyLKeNqaj6aPv53samImtHcFFrs2W/wn0ynpi5g4wgkCRgItdWknz52qVZqp9izyEJip2jw30X
zV9/vQ2zEnBdh03x4dEWSBxPf0NC1cbxZoLQoVzea1QWzd+CxsldJZO6/VnklkaMpqNyXPzo+RNpATPBPl3a/wws+x9StVgx
YlJsqS0d3eC06p39KG0O2hP2yPPNUfuxrTQvCEpw24JxBDl53MCxds3uEKJ6R7bTx92jKEWBEnXX5mL1P6p+5G7AnkkFfwIV
0saR68paihisbn/mamRxbisBr78EckgRnx9dtDFyD8yqdmj4UtBpvKljImc7wOFo2Lu4sKc+ukHpgsQ/q2WH2Ti05XahnG9b
sIOBLfUJzTmeLXKikN6T+Rf/UG2Hn/u7B2a7JB8rppg59NZe4ct1mPji2dHhi+c4e6FeHHxuYN7MAEnR1zZJY6u8CA/XLhlf
D05V9BDXSFMP/zVRunJpNJoheZbowlp0YPFZp1ui5tYWe1UtnbkLo12lZB0+xOUz12Pq0h7I3O1ZpTfjeL4luWfOVoKN4zFu
eKrLmINZjecuMfW5y1myZncdgUSNtp7f1zjhxs9VtVqlcCiat2Om7MfzrhTOpYPYWXP81SgchfXeaHjZY/akXbNo7CbKESk+
WEkpwNrXxGHYCtCRUsyxtrus9d4wMoG7I1JlrGUpfVxQQTvXUv/HObm0jd1fUeUF8Yg+uDiaQxVagG8jvjii+EcL4a7snSJu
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
'@

function Test-TcpPort([string]$TargetIp, [int]$Port, [int]$TimeoutMs = 1500) {
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $ar = $client.BeginConnect($TargetIp, $Port, $null, $null)
        if (-not $ar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) { return $false }
        $client.EndConnect($ar) | Out-Null
        return $true
    } catch {
        return $false
    } finally {
        $client.Close()
    }
}

function New-TempAskpass([string]$Secret) {
    $td = Join-Path ([System.IO.Path]::GetTempPath()) ("odu_ap_" + [System.Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $td -Force | Out-Null
    $pwFile = Join-Path $td "pw.txt"
    $cmdFile = Join-Path $td "askpass.cmd"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($pwFile, ($Secret + "`n"), $utf8NoBom)
    [System.IO.File]::WriteAllText($cmdFile, "@echo off`r`ntype `"%~dp0pw.txt`"`r`n", [System.Text.Encoding]::ASCII)
    return @{ Dir = $td; Cmd = $cmdFile }
}

function Invoke-OduSsh {
    param(
        [string]$RemoteCmd,
        [byte[]]$StdinBytes = $null,
        [int]$TimeoutSec = 30,
        [int]$Retries = 1,
        [switch]$BatchMode
    )
    $sshExe = (Get-Command ssh -ErrorAction Stop).Source
    New-Item -ItemType Directory -Path (Split-Path $KnownHosts) -Force | Out-Null
    $argsList = @(
        "-p", "$SshPort",
        "-o", "StrictHostKeyChecking=accept-new",
        "-o", "ConnectTimeout=6",
        "-o", "ServerAliveInterval=20",
        "-o", "ServerAliveCountMax=6",
        "-o", "TCPKeepAlive=yes",
        "-o", "UserKnownHostsFile=$KnownHosts"
    )
    if ($BatchMode) {
        $argsList += @("-o", "BatchMode=yes")
    } elseif ($script:ActivePassword) {
        $argsList += @("-o", "NumberOfPasswordPrompts=1", "-o", "PubkeyAuthentication=no")
    }
    $argsList += "$User@$Ip"
    $argsList += $RemoteCmd

    for ($attempt = 0; $attempt -le $Retries; $attempt++) {
        $ap = $null
        try {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $sshExe
            $psi.Arguments = ($argsList | ForEach-Object {
                if ($_ -match '[\s"`\\$]' -or $_ -eq "") {
                    $q = [regex]::Replace($_, '(\\*)"', '$1$1\"')
                    $q = [regex]::Replace($q, '(\\*)$', '$1$1')
                    '"' + $q + '"'
                } else {
                    $_
                }
            }) -join " "
            $psi.UseShellExecute = $false
            $psi.RedirectStandardInput = $true
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError = $true
            $psi.CreateNoWindow = $true
            if (-not $BatchMode -and $script:ActivePassword) {
                $ap = New-TempAskpass $script:ActivePassword
                $psi.EnvironmentVariables["SSH_ASKPASS"] = $ap.Cmd
                $psi.EnvironmentVariables["SSH_ASKPASS_REQUIRE"] = "force"
                if (-not $psi.EnvironmentVariables["DISPLAY"]) { $psi.EnvironmentVariables["DISPLAY"] = "1" }
            }

            $proc = New-Object System.Diagnostics.Process
            $proc.StartInfo = $psi
            [void]$proc.Start()

            if ($null -ne $StdinBytes) {
                $proc.StandardInput.BaseStream.Write($StdinBytes, 0, $StdinBytes.Length)
                $proc.StandardInput.BaseStream.Flush()
            }
            $proc.StandardInput.BaseStream.Close()

            $msOut = New-Object System.IO.MemoryStream
            $tOut = $proc.StandardOutput.BaseStream.CopyToAsync($msOut)
            $tErr = $proc.StandardError.ReadToEndAsync()

            if (-not $proc.WaitForExit($TimeoutSec * 1000)) {
                try { $proc.Kill() } catch {}
                if ($attempt -lt $Retries) { Start-Sleep -Seconds 2; continue }
                throw "SSH command timed out after ${TimeoutSec}s"
            }
            $proc.WaitForExit()
            [void]$tOut.Wait()
            $errText = $tErr.Result
            $outBytes = $msOut.ToArray()
            $rc = $proc.ExitCode

            if ($rc -eq 255 -and $attempt -lt $Retries) {
                Start-Sleep -Seconds 2
                continue
            }
            return @{
                Code = $rc
                Bytes = $outBytes
                Stdout = [System.Text.Encoding]::UTF8.GetString($outBytes)
                Stderr = $errText
            }
        } finally {
            if ($ap -and (Test-Path $ap.Dir)) {
                Remove-Item -LiteralPath $ap.Dir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

function Invoke-WebHttp([string]$Method, [string]$Url, [System.Net.CookieContainer]$Cookies, [string]$Referer, [string]$Body = "", [string]$ContentType = "", [switch]$Ajax) {
    $req = [System.Net.HttpWebRequest]::Create($Url)
    $req.Method = $Method
    $req.Timeout = 10000
    $req.CookieContainer = $Cookies
    $req.UserAgent = "Mozilla/5.0"
    if ($Referer) { $req.Referer = $Referer }
    if ($Ajax) { $req.Headers.Add("X-Requested-With", "XMLHttpRequest") }
    if ($Method -eq "POST") {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Body)
        $req.ContentType = if ($ContentType) { $ContentType } else { "application/x-www-form-urlencoded; charset=UTF-8" }
        $req.ContentLength = $bytes.Length
        $stream = $req.GetRequestStream()
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Close()
    }
    $resp = $req.GetResponse()
    try {
        $sr = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
        return @{ Status = [int]$resp.StatusCode; Body = $sr.ReadToEnd() }
    } finally {
        $resp.Close()
    }
}

function Enable-LanSshViaWebUi([string]$Scheme) {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12 -bor [System.Net.SecurityProtocolType]::Tls11 -bor [System.Net.SecurityProtocolType]::Tls
    [System.Net.ServicePointManager]::ServerCertificateValidationCallback = { $true }
    $base = "$Scheme`://$Ip/cgi-bin"
    $cj = New-Object System.Net.CookieContainer
    $loginPage = Invoke-WebHttp "GET" "$base/login.cgi" $cj "$base/login.cgi"
    $mSid = [regex]::Match($loginPage.Body, 'id="id_SID_Reference"[^>]*value="([^"]+)"')
    if (-not $mSid.Success) { throw "Could not locate login SID on $base/login.cgi" }
    $sid = $mSid.Groups[1].Value

    $md5 = [System.Security.Cryptography.MD5]::Create()
    $pwHash = ($md5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes("$script:ActivePassword`:$sid")) | ForEach-Object { $_.ToString("x2") }) -join ""
    $postParams = "submitValue=2&LoginAccountValue=$([uri]::EscapeDataString($User))&LoginPasswordValue=$pwHash&LoginSidValue=$([uri]::EscapeDataString($sid))&AURL=login.cgi"
    $postResp = Invoke-WebHttp "POST" "$base/login.cgi" $cj "$base/login.cgi" $postParams "" -Ajax

    $cookieHeader = $cj.GetCookieHeader([Uri]"$Scheme`://$Ip/")
    if ($cookieHeader -notmatch 'COOKIE_SESSION_KEY=') {
        if ($postResp.Body -match 'id="id_Auth_Error"[^>]*value="ON"') { throw "WebUI login locked out temporarily." }
        throw "WebUI authentication failed (incorrect password or active session elsewhere)."
    }

    $sshPage = Invoke-WebHttp "GET" "$base/RemMagSSH.cgi" $cj "$base/RemMagSSH.cgi"
    $formM = [regex]::Match($sshPage.Body, '(?is)<form[^>]+name=["'']?RemMagSSH["'']?[^>]*>(.*?)</form>')
    if (-not $formM.Success) { throw "RemMagSSH form not found on $base/RemMagSSH.cgi" }
    $formHtml = $formM.Groups[1].Value
    $fields = [ordered]@{}
    foreach ($inp in [regex]::Matches($formHtml, '(?is)<input[^>]+>')) {
        $tag = $inp.Value
        $nm = [regex]::Match($tag, '(?i)name=["'']([^"'']+)["'']')
        if (-not $nm.Success) { continue }
        $tp = [regex]::Match($tag, '(?i)type=["'']([^"'']+)["'']')
        $tVal = if ($tp.Success) { $tp.Groups[1].Value.ToLowerInvariant() } else { "text" }
        if ($tVal -in @("submit","button","image","reset")) { continue }
        if ($tVal -in @("checkbox","radio") -and $tag -notmatch '(?i)\bchecked\b') { continue }
        $vm = [regex]::Match($tag, '(?i)value=["'']([^"'']*)["'']')
        $fields[$nm.Groups[1].Value] = if ($vm.Success) { $vm.Groups[1].Value } else { "" }
    }
    foreach ($sel in [regex]::Matches($formHtml, '(?is)<select[^>]+name=["'']([^"'']+)["''][^>]*>(.*?)</select>')) {
        $sName = $sel.Groups[1].Value
        $sBody = $sel.Groups[2].Value
        $selOpt = [regex]::Match($sBody, '(?is)<option[^>]*selected[^>]*value=["'']([^"'']*)["'']')
        if ($selOpt.Success) {
            $fields[$sName] = $selOpt.Groups[1].Value
        } else {
            $firstOpt = [regex]::Match($sBody, '(?is)<option[^>]*value=["'']([^"'']*)["'']')
            if ($firstOpt.Success) { $fields[$sName] = $firstOpt.Groups[1].Value }
        }
    }
    $fields["SSHAccessInterface"] = "LAN"
    $fields["SSHservicePort"] = "$SshPort"
    $fields["RemMagSSH_H"] = "1"
    $encoded = ($fields.GetEnumerator() | ForEach-Object { "$([uri]::EscapeDataString($_.Key))=$([uri]::EscapeDataString([string]$_.Value))" }) -join "&"
    [void](Invoke-WebHttp "POST" "$base/RemMagSSH.cgi" $cj "$base/RemMagSSH.cgi" $encoded "" -Ajax)
}

function Invoke-HttpProbe([string]$Path, [bool]$UseHttps = $false) {
    try {
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12 -bor [System.Net.SecurityProtocolType]::Tls11 -bor [System.Net.SecurityProtocolType]::Tls
        [System.Net.ServicePointManager]::ServerCertificateValidationCallback = { $true }
        $scheme = if ($UseHttps) { "https" } else { "http" }
        $req = [System.Net.HttpWebRequest]::Create("$scheme`://$Ip$Path")
        $req.Timeout = 5000
        $req.AllowAutoRedirect = $false
        try {
            $r = $req.GetResponse()
            $sr = New-Object System.IO.StreamReader($r.GetResponseStream())
            $txt = $sr.ReadToEnd()
            $code = [int]$r.StatusCode
            $r.Close()
            return @{ Code = $code; Body = $txt }
        } catch [System.Net.WebException] {
            if ($_.Exception.Response) {
                $hr = [System.Net.HttpWebResponse]$_.Exception.Response
                $sr = New-Object System.IO.StreamReader($hr.GetResponseStream())
                $txt = $sr.ReadToEnd()
                $code = [int]$hr.StatusCode
                $hr.Close()
                return @{ Code = $code; Body = $txt }
            }
            return @{ Code = 0; Body = "" }
        }
    } catch {
        return @{ Code = 0; Body = "" }
    }
}

function Install-LuciViaPcRelay {
    $chkLuci = Invoke-OduSsh "[ -x /usr/sbin/uhttpd ] && [ -f /usr/lib/uhttpd_ubus.so ] && [ -f /www/luci-static/bootstrap/cascade.css ] && [ -f /usr/lib/lua/luci/view/themes/bootstrap/header.htm ] && [ -f /www/luci-static/resources/view/status/include/10_system.js ] && [ -f /www/luci-static/resources/view/network/interfaces.js ] && [ -f /www/luci-static/resources/view/system/system.js ] && [ -e /usr/lib/rpcd/luci.so -o -e /usr/libexec/rpcd/luci ] && echo LUCI_COMPLETE || echo LUCI_INCOMPLETE" -TimeoutSec 10 -Retries 1
    if ($chkLuci.Stdout -match "LUCI_COMPLETE") {
        Write-Host "  [+] Full OpenWrt LuCI stack already present on ODU."
        return
    }

    Write-Host "  [+] Resolving missing OpenWrt 21.02.7 aarch64_generic LuCI/uhttpd/theme packages via this PC..."
    $feeds = @(
        @{ Name = "base"; Url = "https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/base" },
        @{ Name = "luci"; Url = "https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/luci" },
        @{ Name = "packages"; Url = "https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/packages" }
    )
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12 -bor [System.Net.SecurityProtocolType]::Tls11 -bor [System.Net.SecurityProtocolType]::Tls
    $wc = New-Object System.Net.WebClient
    $wc.Headers.Add("User-Agent", "AOD4101ZY-Installer/1.0")
    $pkgMeta = @{}
    try {
        foreach ($f in $feeds) {
            $txt = $wc.DownloadString("$($f.Url)/Packages")
            foreach ($blk in ($txt -split '(?:\r?\n){2,}')) {
                $mName = [regex]::Match($blk, '(?m)^Package:\s*(\S+)')
                $mFile = [regex]::Match($blk, '(?m)^Filename:\s*(\S+)')
                $mSha  = [regex]::Match($blk, '(?m)^SHA256sum:\s*([0-9a-fA-F]{64})')
                $mDep  = [regex]::Match($blk, '(?m)^Depends:\s*(.+)$')
                if ($mName.Success -and $mFile.Success -and $mSha.Success) {
                    $deps = @()
                    if ($mDep.Success) {
                        foreach ($d in ($mDep.Groups[1].Value -split ',')) {
                            $dn = ($d.Trim() -split '\s+')[0]
                            if ($dn) { $deps += $dn }
                        }
                    }
                    $pkgMeta[$mName.Groups[1].Value] = @{
                        FeedUrl = $f.Url
                        File = $mFile.Groups[1].Value
                        Sha  = $mSha.Groups[1].Value.ToLowerInvariant()
                        Deps = $deps
                    }
                }
            }
        }
    } catch {
        Write-Host "      [!] PC cannot reach downloads.openwrt.org ($($_.Exception.Message)); watchdog will auto-install LuCI once SIM connects."
        return
    }

    $instRes = Invoke-OduSsh "opkg list-installed 2>/dev/null | cut -d' ' -f1; ls /lib/*.so* /usr/lib/*.so* /www/cgi-bin/luci /usr/sbin/uhttpd /usr/lib/uhttpd_ubus.so /www/luci-static/bootstrap/cascade.css /usr/lib/lua/luci/view/themes/bootstrap/header.htm /www/luci-static/resources/view/status/include/10_system.js /www/luci-static/resources/view/network/interfaces.js /www/luci-static/resources/view/system/system.js /usr/lib/rpcd/luci.so /usr/libexec/rpcd/luci /usr/sbin/rpcd 2>/dev/null" -TimeoutSec 15 -Retries 1
    $haveText = $instRes.Stdout
    $skip = @{}
    foreach ($ln in ($haveText -split "`r?`n")) {
        $n = $ln.Trim()
        if ($n -and $n -notmatch '^/') { $skip[$n] = $true }
    }
    if ($haveText -notmatch '/usr/sbin/uhttpd') { $skip.Remove("uhttpd") }
    if ($haveText -notmatch '/usr/lib/uhttpd_ubus\.so') { $skip.Remove("uhttpd-mod-ubus") }
    if ($haveText -notmatch '/www/luci-static/bootstrap/cascade\.css' -or $haveText -notmatch '/themes/bootstrap/header\.htm') { $skip.Remove("luci-theme-bootstrap") }
    if ($haveText -notmatch '10_system\.js') { $skip.Remove("luci-mod-status") }
    if ($haveText -notmatch 'interfaces\.js') { $skip.Remove("luci-mod-network") }
    if ($haveText -notmatch 'system\.js') { $skip.Remove("luci-mod-system") }
    if ($haveText -notmatch 'rpcd/luci') { $skip.Remove("rpcd-mod-luci") }
    # Always allow libubus20210630 alongside vendor libubus.so.20210603 (uhttpd_ubus.so requires .20210630)
    $skip.Remove("libubus20210630")
    foreach ($core in @("libc", "kernel", "firewall", "libopenssl1.1", "libubox20210516", "libuci20130104", "libjson-c5", "libblobmsg-json20210516", "liblua5.1.5", "lua", "rpcd", "libustream-openssl20201210")) {
        if ($core -eq "libopenssl1.1" -and $haveText -match 'libssl\.so') { $skip[$core] = $true }
        elseif ($core -eq "libubox20210516" -and $haveText -match 'libubox\.so') { $skip[$core] = $true }
        elseif ($core -eq "libuci20130104" -and $haveText -match 'libuci\.so') { $skip[$core] = $true }
        elseif ($core -eq "libjson-c5" -and $haveText -match 'libjson-c\.so') { $skip[$core] = $true }
        elseif ($core -eq "libblobmsg-json20210516" -and $haveText -match 'libblobmsg_json\.so') { $skip[$core] = $true }
        elseif ($core -eq "libustream-openssl20201210" -and $haveText -match 'libustream-ssl\.so') { $skip[$core] = $true }
        elseif ($core -in @("libc", "kernel", "firewall", "lua", "liblua5.1.5", "rpcd")) { $skip[$core] = $true }
    }
    if ($haveText -match '/www/cgi-bin/luci') { $skip["luci-base"] = $true }

    $roots = @(
        "libubus20210630", "uhttpd", "uhttpd-mod-ubus", "uhttpd-mod-lua",
        "cgi-io", "rpcd-mod-file", "rpcd-mod-iwinfo", "rpcd-mod-luci", "rpcd-mod-rrdns",
        "luci-theme-bootstrap", "luci-mod-status", "luci-mod-network", "luci-mod-system",
        "luci-mod-admin-full", "luci-proto-ipv6", "luci-app-firewall"
    )
    $visited = @{}
    $order = New-Object System.Collections.Generic.List[string]
    function Visit-Pkg([string]$p) {
        if ($visited.ContainsKey($p) -or $skip.ContainsKey($p) -or $p -like 'kmod-*') { return }
        if (-not $pkgMeta.ContainsKey($p)) { return }
        $visited[$p] = $true
        foreach ($d in $pkgMeta[$p].Deps) { Visit-Pkg $d }
        [void]$order.Add($p)
    }
    foreach ($r in $roots) { Visit-Pkg $r }

    if ($order.Count -eq 0) { return }
    Write-Host ("      Downloading & SHA-256 verifying {0} OpenWrt packages: {1}" -f $order.Count, ($order -join ", "))
    [void](Invoke-OduSsh "rm -rf /tmp/.odu_ipks && mkdir -p /tmp/.odu_ipks" -TimeoutSec 10 -Retries 1)
    $fileOrder = New-Object System.Collections.Generic.List[string]
    foreach ($p in $order) {
        $meta = $pkgMeta[$p]
        $rawIpk = $wc.DownloadData("$($meta.FeedUrl)/$($meta.File)")
        $sha = (([System.Security.Cryptography.SHA256]::Create()).ComputeHash($rawIpk) | ForEach-Object { $_.ToString("x2") }) -join ""
        if ($sha -ne $meta.Sha) { throw "SHA-256 mismatch downloading $($meta.File)" }
        $fname = Split-Path $meta.File -Leaf
        $upIpk = Invoke-OduSsh "cat > '/tmp/.odu_ipks/$fname'" -StdinBytes $rawIpk -TimeoutSec 30 -Retries 1
        if ($upIpk.Code -ne 0) { throw "Failed uploading $fname to ODU" }
        [void]$fileOrder.Add($fname)
    }
    $orderBytes = [System.Text.Encoding]::UTF8.GetBytes((($fileOrder -join "`n") + "`n"))
    [void](Invoke-OduSsh "cat > /tmp/.odu_ipks/order.txt" -StdinBytes $orderBytes -TimeoutSec 10 -Retries 1)

    $instCmd = @'
: > /tmp/.odu_opkg.log
for f in $(cat /tmp/.odu_ipks/order.txt); do
    [ -f "/tmp/.odu_ipks/$f" ] || continue
    if opkg install "/tmp/.odu_ipks/$f" >>/tmp/.odu_opkg.log 2>&1; then
        :
    else
        # Fallback when vendor /usr/lib/opkg/status lacks libc: extract verified OpenWrt data.tar.gz directly
        tar -xzOf "/tmp/.odu_ipks/$f" ./data.tar.gz 2>>/tmp/.odu_opkg.log | tar -xzf - -C / 2>>/tmp/.odu_opkg.log || true
    fi
done
for d in /etc/uci-defaults/00_uhttpd_ubus /etc/uci-defaults/30_luci-* /etc/uci-defaults/50_luci-*; do
    [ -e "$d" ] && /bin/sh "$d" >/dev/null 2>&1 && rm -f "$d" || true
done
rm -rf /tmp/.odu_ipks
if [ -x /usr/sbin/uhttpd ] && [ -f /usr/lib/uhttpd_ubus.so ] && [ -f /www/luci-static/bootstrap/cascade.css ]; then
    echo LUCI_STACK_OK
else
    echo LUCI_STACK_PARTIAL
    tail -n 20 /tmp/.odu_opkg.log 2>/dev/null || true
fi
'@ -replace "`r`n", "`n"
    $instRes = Invoke-OduSsh $instCmd -TimeoutSec 90 -Retries 1
    Write-Host ("      " + ($instRes.Stdout.Trim() -replace "`r?`n", "`n      "))
}

function Invoke-StandaloneMain {
    Write-Host "============================================================================"
    Write-Host " Airtel Zyxel NR7002 / AOD4101ZYR - Standalone Customisation, LuCI & SMS"
    Write-Host " NOTE: Standalone single-file installer (educational & research purposes)."
    Write-Host " Target IP: $Ip   User: $User   SIM Mode: $Sim (1=Physical USIM)"
    Write-Host "============================================================================"
    Write-Host ""

    Write-Host "[Step 1/6] Running host & ODU preflight checks..."
    $sshCmd = Get-Command ssh -ErrorAction SilentlyContinue
    if (-not $sshCmd) {
        Write-Host "[ERROR] Windows OpenSSH Client (ssh.exe) not found. Enable it in Windows Optional Features." -ForegroundColor Red
        return 1
    }
    $sshOpen = Test-TcpPort $Ip $SshPort
    $webOpen = (Test-TcpPort $Ip 80) -or (Test-TcpPort $Ip 443)
    $sshTxt = if ($sshOpen) { "OPEN" } else { "CLOSED" }
    $webTxt = if ($webOpen) { "OPEN" } else { "CLOSED" }
    Write-Host "  TCP $SshPort (SSH): $sshTxt | HTTP 80/443: $webTxt"
    if (-not $sshOpen -and -not $webOpen) {
        Write-Host "[ERROR] ODU at $Ip is unreachable on SSH ($SshPort) and WebUI (80/443)." -ForegroundColor Red
        return 2
    }

    $script:ActivePassword = $Password
    if (-not $script:ActivePassword) {
        $needPw = -not $sshOpen
        if ($sshOpen) {
            $chk = Invoke-OduSsh "echo SSH_OK" -TimeoutSec 6 -Retries 0 -BatchMode
            $needPw = -not ($chk.Code -eq 0 -and $chk.Stdout -match "SSH_OK")
        }
        if ($needPw) {
            $sec = Read-Host -Prompt "`nEnter ODU admin password ONCE for $User@$Ip" -AsSecureString
            $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
            try {
                $script:ActivePassword = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
            } finally {
                [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
            }
        }
    }

    Write-Host "`n[Step 2/6] Checking SSH port $SshPort on $Ip..."
    if (-not $sshOpen) {
        if ($DryRun) {
            Write-Host "[DRY-RUN] Would unlock LAN SSH via RemMagSSH.cgi."
        } else {
            Write-Host "Unlocking LAN SSH via stock WebUI (RemMagSSH.cgi)..."
            try {
                Enable-LanSshViaWebUi "http"
            } catch {
                Enable-LanSshViaWebUi "https"
            }
            for ($i = 0; $i -lt 5; $i++) {
                if (Test-TcpPort $Ip $SshPort) { $sshOpen = $true; break }
                Start-Sleep -Seconds 1
            }
            if (-not $sshOpen) {
                Write-Host "[ERROR] SSH port did not open after RemMagSSH.cgi submit." -ForegroundColor Red
                return 1
            }
        }
    }

    $authTest = Invoke-OduSsh "echo SSH_OK" -TimeoutSec 10 -Retries 1
    if ($authTest.Code -ne 0 -or $authTest.Stdout -notmatch "SSH_OK") {
        Write-Host "[ERROR] SSH authentication failed: $($authTest.Stderr.Trim())" -ForegroundColor Red
        return 1
    }

    Write-Host "`n[Step 3/6] Verifying exact NR7002 / AOD4101ZYR hardware & firmware compatibility..."
    $probeCmd = @'
echo "ARCH=$(uname -m)"
echo "KERNEL=$(uname -r)"
echo "MODEL=$(cat /tmp/sysinfo/model 2>/dev/null | head -n 1)"
echo "BOARD_NAME=$(cat /tmp/sysinfo/board_name 2>/dev/null | head -n 1)"
echo "RELEASE_VER=$(grep -m1 '^FIRMWARE_VER=' /etc/device_info /etc/releaseVersion* 2>/dev/null | head -n 1 | cut -d= -f2)"
. /etc/openwrt_release 2>/dev/null || true
echo "OPENWRT_RELEASE=${DISTRIB_RELEASE:-}"
echo "OPENWRT_REVISION=${DISTRIB_REVISION:-}"
echo "OPENWRT_TARGET=${DISTRIB_TARGET:-}"
echo "HAS_CCCI=$([ -e /dev/ttyCMIPC0 ] && echo 1 || echo 0)"
echo "HAS_MIPC=$(command -v mipc_wan_cli >/dev/null 2>&1 && echo 1 || echo 0)"
echo "HAS_UHTTPD=$([ -x /usr/sbin/uhttpd ] && echo 1 || echo 0)"
'@ -replace "`r`n", "`n"

    $probeRes = Invoke-OduSsh $probeCmd -TimeoutSec 15 -Retries 1
    if ($probeRes.Code -ne 0) {
        Write-Host "[ERROR] Hardware probe failed: $($probeRes.Stderr)" -ForegroundColor Red
        return 1
    }
    $det = @{}
    foreach ($line in ($probeRes.Stdout -split "`r?`n")) {
        if ($line -match '^([A-Z0-9_]+)=(.*)$') { $det[$matches[1]] = $matches[2].Trim() }
    }
    Write-Host ("  ARCH={0} | KERNEL={1} | MODEL={2} | OPENWRT={3} ({4}) | UHTTPD={5}" -f $det["ARCH"], $det["KERNEL"], $det["MODEL"], $det["OPENWRT_RELEASE"], $det["OPENWRT_REVISION"], $det["HAS_UHTTPD"])

    $combined = ($det.Values -join " ").ToUpperInvariant()
    if ($combined -match 'JRDU4311|RMDU|JODU51741|JODU52041|AOD311NK') {
        Write-Host "[REFUSED] Incompatible ODU model detected." -ForegroundColor Red
        return 3
    }
    if ($det["ARCH"] -ne "aarch64" -or $det["HAS_CCCI"] -ne "1" -or $det["HAS_MIPC"] -ne "1") {
        Write-Host "[REFUSED] Hardware mismatch (requires aarch64 + CCCI + MIPC)." -ForegroundColor Red
        return 3
    }
    $isKnown = ($combined -match 'AOD4101ZY|NR7002|F4101|MT6890|T750|EVB6890V1_64_CPE|GEM6XXX')
    if (-not $isKnown -and -not $ForceUntested) {
        Write-Host "[REFUSED] Unverified model/firmware token. Pass --force-untested if verified manually." -ForegroundColor Red
        return 3
    }

    if ($DryRun) {
        Write-Host "`n[DRY-RUN] Verified hardware compatibility. Re-run without --dry-run to back up and deploy."
        return 0
    }

    if (-not $Yes) {
        $ans = Read-Host "`nProceed with verified backup, Physical SIM lock (USE_USIM=$Sim), OpenWrt customisation, LuCI & SMS setup on ${Ip}? [y/N]"
        if ($ans.Trim().ToLowerInvariant() -notin @("y", "yes")) {
            Write-Host "Cancelled by user. No device changes were made."
            return 0
        }
    }

    Write-Host "`n[Step 4/6] Creating mandatory local SHA-256 verified backup..."
    $ts = Get-Date -Format "yyyyMMdd_HHmmss"
    $bDir = Join-Path $BackupRoot "odu_backup_$ts"
    New-Item -ItemType Directory -Path $bDir -Force | Out-Null
    $bkpScriptBytes = [System.Text.Encoding]::UTF8.GetBytes(($BackupScriptSh -replace "`r`n", "`n") + "`n")
    $bkpRun = Invoke-OduSsh "sh -s /tmp/odu_bkp_stage" -StdinBytes $bkpScriptBytes -TimeoutSec 60 -Retries 1
    if ($bkpRun.Code -ne 0) {
        Write-Host "[ERROR] Remote backup script failed: $($bkpRun.Stderr)" -ForegroundColor Red
        return 1
    }
    $mArch = [regex]::Match($bkpRun.Stdout, 'BACKUP_ARCHIVE=(/\S+)')
    if (-not $mArch.Success) {
        Write-Host "[ERROR] Could not locate remote backup archive path." -ForegroundColor Red
        return 1
    }
    $remoteArch = $mArch.Groups[1].Value
    $dl = Invoke-OduSsh "cat '$remoteArch' && rm -rf '$remoteArch' /tmp/odu_bkp_stage" -TimeoutSec 60 -Retries 1
    if ($dl.Code -ne 0 -or $dl.Bytes.Length -lt 200 -or $dl.Bytes[0] -ne 0x1F -or $dl.Bytes[1] -ne 0x8B) {
        Write-Host "[ERROR] Backup download or gzip header validation failed." -ForegroundColor Red
        return 1
    }
    $localArch = Join-Path $bDir "odu_backup_$ts.tar.gz"
    [System.IO.File]::WriteAllBytes($localArch, $dl.Bytes)
    $sha = (Get-FileHash -LiteralPath $localArch -Algorithm SHA256).Hash.ToLowerInvariant()
    $manifest = @{
        timestamp = $ts
        device_ip = $Ip
        archive_path = $localArch
        archive_size = $dl.Bytes.Length
        archive_sha256 = $sha
        status = "VERIFIED"
    } | ConvertTo-Json -Depth 3
    [System.IO.File]::WriteAllText((Join-Path $bDir "manifest.json"), $manifest, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "  Backup verified: $localArch ($($dl.Bytes.Length) bytes, SHA256: $sha)"

    Write-Host "`n[Step 5/6] Deploying OpenWrt scripts, Physical SIM config, LuCI & SMS Gateway..."
    $dfRes = Invoke-OduSsh "df -Pk /overlay | awk 'NR==2{print `$4}'" -TimeoutSec 10 -Retries 1
    $freeKb = 0
    [void][int]::TryParse($dfRes.Stdout.Trim(), [ref]$freeKb)
    if ($freeKb -lt 1024) {
        Write-Host "[ERROR] Insufficient /overlay space ($freeKb KB < 1024 KB)." -ForegroundColor Red
        return 4
    }

    Write-Host "  [1/4] Writing permanent SIM config (/etc/universal_cpe.conf: USE_USIM=$Sim)..."
    $confLines = @(
        "# Generated by standalone AOD4101ZY installer",
        "USE_USIM=$Sim",
        "APN_OVERRIDE=$Apn",
        "ENABLE_ADB_LAN=0",
        "DISABLE_SCD_REBOOT=1",
        "START_WATCHDOG=1"
    ) -join "`n"
    $confBytes = [System.Text.Encoding]::UTF8.GetBytes($confLines + "`n")
    $resConf = Invoke-OduSsh "cat > /etc/universal_cpe.conf && chmod 644 /etc/universal_cpe.conf" -StdinBytes $confBytes -TimeoutSec 15 -Retries 1
    if ($resConf.Code -ne 0) {
        Write-Host "[ERROR] Failed to write /etc/universal_cpe.conf: $($resConf.Stderr)" -ForegroundColor Red
        return 5
    }

    Write-Host "  [2/4] Capturing read-only AN8855 switch inspection..."
    New-Item -ItemType Directory -Path $DiagRoot -Force | Out-Null
    $swBytes = [System.Text.Encoding]::UTF8.GetBytes(($SwitchInspectSh -replace "`r`n", "`n") + "`n")
    $swRes = Invoke-OduSsh "sh -s /tmp/.odu_sw_inspect.txt >/dev/null 2>&1 && cat /tmp/.odu_sw_inspect.txt; rm -f /tmp/.odu_sw_inspect.txt" -StdinBytes $swBytes -TimeoutSec 25 -Retries 1
    [System.IO.File]::WriteAllText((Join-Path $DiagRoot "switch_inspect_$ts.txt"), $swRes.Stdout, (New-Object System.Text.UTF8Encoding($false)))

    Write-Host "  [3/4] Uploading embedded 26-file OpenWrt/LuCI/SMS bundle with MD5 verification..."
    $payloadBytes = [Convert]::FromBase64String(($PayloadTarGzB64 -replace '\s+', ''))
    $actualSha = (([System.Security.Cryptography.SHA256]::Create()).ComputeHash($payloadBytes) | ForEach-Object { $_.ToString("x2") }) -join ""
    if ($actualSha -ne $PayloadSha256) {
        Write-Host "[ERROR] Internal payload integrity mismatch!" -ForegroundColor Red
        return 5
    }
    $upRes = Invoke-OduSsh "tar -xzf - -C / && $Md5CheckCmd" -StdinBytes $payloadBytes -TimeoutSec 60 -Retries 1
    if ($upRes.Code -ne 0) {
        Write-Host "[ERROR] Bundle extraction or MD5 verification failed: $($upRes.Stderr)" -ForegroundColor Red
        return 5
    }

    try {
        Install-LuciViaPcRelay
    } catch {
        Write-Host "      [!] PC LuCI relay skipped: $($_.Exception.Message)"
    }

    Write-Host "  [4/4] Enabling Physical SIM, 464XLAT, LuCI (uhttpd) & SMS via detached runner..."
    $runnerSh = @'
#!/bin/sh
trap '' HUP
export PATH="/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
RC=0

/etc/init.d/universal-cpe enable >/dev/null 2>&1 || true
if ! sh -n /usr/bin/universal_cpe_unlock.sh || ! /usr/bin/universal_cpe_unlock.sh; then
    RC=1
fi

if [ "$RC" = "0" ]; then
    echo "[+] Checking WAN connectivity before LuCI/uhttpd setup..."
    WAN_UP=0
    if ip addr show 2>/dev/null | grep -A4 'ccmni' | grep -q 'scope global'; then
        for _w in 1 2 3; do
            if ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 || ping -6 -c 1 -W 2 2606:4700:4700::1111 >/dev/null 2>&1; then
                WAN_UP=1
                break
            fi
            sleep 3
        done
    fi

    NEED_OPKG=""
    [ ! -x /usr/sbin/uhttpd ] && NEED_OPKG="$NEED_OPKG uhttpd"
    [ ! -f /usr/lib/uhttpd_ubus.so ] && NEED_OPKG="$NEED_OPKG uhttpd-mod-ubus"
    [ ! -f /www/luci-static/bootstrap/cascade.css ] && NEED_OPKG="$NEED_OPKG luci-theme-bootstrap"
    [ ! -f /www/luci-static/resources/view/status/include/10_system.js ] && NEED_OPKG="$NEED_OPKG luci-mod-status"
    [ ! -f /www/luci-static/resources/view/network/interfaces.js ] && NEED_OPKG="$NEED_OPKG luci-mod-network"
    [ ! -f /www/luci-static/resources/view/system/system.js ] && NEED_OPKG="$NEED_OPKG luci-mod-system luci-mod-admin-full"
    [ ! -e /usr/lib/rpcd/luci.so -a ! -e /usr/libexec/rpcd/luci ] && NEED_OPKG="$NEED_OPKG rpcd-mod-luci"
    [ ! -f /www/cgi-bin/luci ] && NEED_OPKG="$NEED_OPKG luci"
    command -v sqlite3 >/dev/null 2>&1 || NEED_OPKG="$NEED_OPKG sqlite3-cli"
    command -v lua >/dev/null 2>&1 || NEED_OPKG="$NEED_OPKG lua"
    lua -e 'require("nixio")' 2>/dev/null || NEED_OPKG="$NEED_OPKG luci-lib-nixio"
    lua -e 'require("socket"); require("socket.unix")' 2>/dev/null || NEED_OPKG="$NEED_OPKG luasocket"
    lua -e 'require("ubus")' 2>/dev/null || NEED_OPKG="$NEED_OPKG libubus-lua"

    if [ -n "$NEED_OPKG" ] && command -v opkg >/dev/null 2>&1; then
        if [ "$WAN_UP" = "1" ] && nslookup downloads.openwrt.org >/dev/null 2>&1; then
            if [ -f /etc/opkg.conf ]; then
                grep -q '^arch all ' /etc/opkg.conf 2>/dev/null || echo 'arch all 1' >> /etc/opkg.conf
                grep -q '^arch noarch ' /etc/opkg.conf 2>/dev/null || echo 'arch noarch 1' >> /etc/opkg.conf
                grep -q 'arch aarch64_generic' /etc/opkg.conf 2>/dev/null || echo 'arch aarch64_generic 15' >> /etc/opkg.conf
            fi
            if [ -f /etc/opkg/distfeeds.conf ] && ! grep -q 'downloads\.openwrt\.org' /etc/opkg/distfeeds.conf 2>/dev/null; then
                cat << 'FEEDEOF' >> /etc/opkg/distfeeds.conf
src/gz openwrt_base https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/base
src/gz openwrt_luci https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/luci
src/gz openwrt_packages https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/packages
FEEDEOF
            fi
            opkg update >/dev/null 2>&1 || true
            for pkg in $NEED_OPKG; do
                opkg install "$pkg" >/dev/null 2>&1 || opkg install --force-depends "$pkg" >/dev/null 2>&1 || true
            done
            for d in /etc/uci-defaults/30_luci-* /etc/uci-defaults/50_luci-*; do
                [ -e "$d" ] && /bin/sh "$d" >/dev/null 2>&1 && rm -f "$d" || true
            done
        else
            echo "[!] INFO: No active SIM/WAN internet yet; watchdog will auto-install ($NEED_OPKG) once SIM connects."
        fi
    fi

    if [ -x /usr/sbin/uhttpd ] && command -v uci >/dev/null 2>&1; then
        if ! uci -q get uhttpd.main >/dev/null 2>&1; then
            cat << 'UHEOF' > /etc/config/uhttpd
config uhttpd 'main'
	list listen_http '0.0.0.0:80'
	list listen_http '[::]:80'
	list listen_https '0.0.0.0:443'
	list listen_https '[::]:443'
	option redirect_https '0'
	option home '/www'
	option rfc1918_filter '1'
	option max_requests '3'
	option max_connections '100'
	option cert '/etc/uhttpd.crt'
	option key '/etc/uhttpd.key'
	option cgi_prefix '/cgi-bin'
	list lua_prefix '/cgi-bin/luci=/usr/lib/lua/luci/sgi/uhttpd.lua'
	option script_timeout '60'
	option network_timeout '30'
	option http_keepalive '20'
	option tcp_keepalive '1'
	option ubus_prefix '/ubus'
	option error_page '/cgi-bin/api'
UHEOF
        fi
        uci set uhttpd.main.error_page='/cgi-bin/api'
        uci set uhttpd.main.rfc1918_filter='1'
        uci commit uhttpd
        [ -x /usr/bin/web_ports_setup.sh ] && /usr/bin/web_ports_setup.sh </dev/null >/dev/null 2>&1 || true
        rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null || true
        [ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart </dev/null >/dev/null 2>&1 || true
        [ -x /etc/init.d/uhttpd ] && /etc/init.d/uhttpd restart </dev/null >/dev/null 2>&1 || true
    else
        echo "[!] INFO: uhttpd not installed; preserving stock mini_httpd WebUI."
        [ -x /usr/bin/web_ports_setup.sh ] && /usr/bin/web_ports_setup.sh </dev/null >/dev/null 2>&1 || true
    fi

    if command -v lua >/dev/null 2>&1 && command -v sqlite3 >/dev/null 2>&1 && \
       lua -e 'require("nixio"); require("socket.unix"); require("luci.jsonc"); require("ubus")' 2>/dev/null && \
       [ -S /dev/adb_atci_socket ]; then
        lua -e 'package.path="/usr/lib/lua/?.lua;"..package.path; local db=require("odu_sms.db"); db.init(); db.ensure_token()' || true
        /etc/init.d/odu-smsd enable </dev/null >/dev/null 2>&1 || true
        /etc/init.d/odu-smsd restart </dev/null >/dev/null 2>&1 || /etc/init.d/odu-smsd start </dev/null >/dev/null 2>&1 || true
    fi
fi

printf 'DONE:%s\n' "$RC" > /tmp/.odu_deploy.done.tmp && mv /tmp/.odu_deploy.done.tmp /tmp/.odu_deploy.done
'@ -replace "`r`n", "`n"

    $runnerBytes = [System.Text.Encoding]::UTF8.GetBytes($runnerSh + "`n")
    $launch = Invoke-OduSsh "rm -f /tmp/.odu_deploy.done /tmp/.odu_deploy.done.tmp /tmp/.odu_deploy.log /tmp/.odu_deploy_runner.sh && cat > /tmp/.odu_deploy_runner.sh && chmod 700 /tmp/.odu_deploy_runner.sh && sh -n /tmp/.odu_deploy_runner.sh && (/tmp/.odu_deploy_runner.sh </dev/null >/tmp/.odu_deploy.log 2>&1 &) && echo STARTED" -StdinBytes $runnerBytes -TimeoutSec 30 -Retries 1
    if ($launch.Code -ne 0 -or $launch.Stdout -notmatch "STARTED") {
        Write-Host "[ERROR] Failed to launch detached setup runner: $($launch.Stderr)" -ForegroundColor Red
        return 6
    }

    $finalRc = $null
    $bounceNoted = $false
    for ($p = 0; $p -lt 90; $p++) {
        Start-Sleep -Seconds 2
        try {
            $poll = Invoke-OduSsh "cat /tmp/.odu_deploy.done 2>/dev/null || echo RUNNING" -TimeoutSec 10 -Retries 1
        } catch {
            if (-not $bounceNoted) { Write-Host "      [~] Waiting for SSH recovery after link/switch update..."; $bounceNoted = $true }
            [void](Test-TcpPort $Ip $SshPort 2000)
            continue
        }
        if ($poll.Code -eq 255) {
            if (-not $bounceNoted) { Write-Host "      [~] Reconnecting after transient SSH/switch reset..."; $bounceNoted = $true }
            [void](Test-TcpPort $Ip $SshPort 2000)
            continue
        }
        if ($poll.Code -eq 0 -and $poll.Stdout -match 'DONE:(\d+)') {
            $finalRc = [int]$matches[1]
            break
        }
    }

    $logRes = Invoke-OduSsh "cat /tmp/.odu_deploy.log 2>/dev/null || true; rm -f /tmp/.odu_deploy.done /tmp/.odu_deploy.done.tmp /tmp/.odu_deploy_runner.sh" -TimeoutSec 15 -Retries 1
    if ($logRes.Stdout.Trim()) { Write-Host $logRes.Stdout.Trim() }
    if ($null -eq $finalRc -or $finalRc -ne 0) {
        Write-Host "[ERROR] Detached setup runner failed (rc=$finalRc)." -ForegroundColor Red
        return 6
    }

    Write-Host "`n[Step 6/6] Verifying Physical SIM, Cellular WAN, LuCI, ACS safety & SMS..."
    $verifyCmd = @'
echo "ESIMMAP=$(mipc_wan_cli --at_cmd 'AT+ESIMMAP?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+ESIMMAP: *\([0-9]*\).*/\1/p' | head -n 1)"
echo "CONF_USIM=$(grep -E '^USE_USIM=' /etc/universal_cpe.conf 2>/dev/null | cut -d= -f2)"
echo "UHTTPD_RUNNING=$(pidof uhttpd >/dev/null 2>&1 && echo 1 || echo 0)"
echo "RPCD_RUNNING=$(pidof rpcd >/dev/null 2>&1 && echo 1 || echo 0)"
echo "AT_SOCK=$([ -S /dev/adb_atci_socket ] && echo 1 || echo 0)"
echo "SMSD_RUNNING=$(ps | grep '/usr/bin/odu-smsd' | grep -v grep | wc -l)"
echo "CM_EXEC=$([ -x /usr/sbin/cm ] && echo 1 || echo 0)"
echo "ZTR69_EXEC=$([ -x /usr/bin/ztr69 ] && echo 1 || echo 0)"
echo "HACHI_EXEC=$([ -x /usr/bin/hachi ] && echo 1 || echo 0)"
echo "CGI_AUTH=$([ -x /www/cgi-bin/api ] && REQUEST_METHOD=GET REMOTE_ADDR=127.0.0.1 PATH_INFO=/api/sms/status /www/cgi-bin/api 2>/dev/null | grep -q '401 Unauthorized' && echo 1 || echo 0)"
/usr/bin/verify_odu.sh 2>/dev/null || true
'@ -replace "`r`n", "`n"
    $verRes = Invoke-OduSsh $verifyCmd -TimeoutSec 25 -Retries 1
    if ($verRes.Stdout.Trim()) { Write-Host $verRes.Stdout.Trim() }

    $luciHtmlProbe = Invoke-HttpProbe "/cgi-bin/luci/" $false
    $themeCssProbe = Invoke-HttpProbe "/luci-static/bootstrap/cascade.css" $false
    $ubusProbe = Invoke-HttpProbe "/ubus" $false
    $smsHttp = Invoke-HttpProbe "/api/sms/status" $false
    $uhttpdUp = ($verRes.Stdout -match 'UHTTPD_RUNNING=1')
    $atSockUp = ($verRes.Stdout -match 'AT_SOCK=1')
    $smsdUp = ($verRes.Stdout -match 'SMSD_RUNNING=[1-9]')
    $cgiOk = ($verRes.Stdout -match 'CGI_AUTH=1') -or ($smsHttp.Code -eq 401)
    $smsOk = (-not $atSockUp) -or ($smsdUp -and $cgiOk)
    $vendorSafe = ($verRes.Stdout -match 'CM_EXEC=1') -and ($verRes.Stdout -match 'ZTR69_EXEC=1') -and ($verRes.Stdout -match 'HACHI_EXEC=1')
    $luciRenderedOk = (-not $uhttpdUp) -or ($luciHtmlProbe.Code -in @(200, 403) -and $luciHtmlProbe.Body -notmatch 'dispatcher\.lua:' -and $themeCssProbe.Code -eq 200 -and $ubusProbe.Code -notin @(0, 404))

    Write-Host ("  HTTP /cgi-bin/luci/={0} | bootstrap/cascade.css={1} | /ubus={2} | /api/sms/status={3}" -f $luciHtmlProbe.Code, $themeCssProbe.Code, $ubusProbe.Code, $smsHttp.Code)
    Write-Host ""
    if ($vendorSafe -and $smsOk -and $luciRenderedOk) {
        Write-Host "============================================================================"
        Write-Host " SUCCESS: Standalone customisation deployed on $Ip (USE_USIM=$Sim)"
        if ($uhttpdUp) {
            Write-Host " OpenWrt LuCI : http://$Ip/   (or https://$Ip/)"
            Write-Host " SMS Gateway  : http://$Ip/cgi-bin/luci/admin/modem/sms"
            Write-Host " Airtel WebUI : https://$Ip`:8443/"
        } else {
            Write-Host " Plug & Play  : Ready! Insert physical SIM anytime (WAN, 464XLAT, SMS & LuCI auto-activate)"
            Write-Host " Stock WebUI  : http://$Ip/ (LuCI auto-installs once inserted SIM gets internet)"
        }
        Write-Host " Backup Saved : $localArch"
        Write-Host "============================================================================"
        return 0
    } else {
        Write-Host "[ERROR] Verification failed (vendorSafe=$vendorSafe, smsOk=$smsOk, uhttpdUp=$uhttpdUp, luciRenderedOk=$luciRenderedOk, luciHttp=$($luciHtmlProbe.Code), cssHttp=$($themeCssProbe.Code))." -ForegroundColor Red
        return 1
    }
}

$rc = Invoke-StandaloneMain
if (-not $Yes -and -not $Help) {
    Write-Host ""
    [void](Read-Host "Press Enter to exit")
}
exit $rc
