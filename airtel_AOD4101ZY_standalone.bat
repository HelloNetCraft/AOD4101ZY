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
$PayloadSha256 = "916f6a9c56dd345dd03f62a813a086452000a138dd1cf70435130b6aa158e213"
$Md5CheckCmd = @'
[ "$(md5sum '/usr/bin/universal_cpe_unlock.sh' | awk '{print $1}')" = "dc4a6ed3591d491357ec3df628524300" ] && [ "$(md5sum '/usr/bin/set_led.sh' | awk '{print $1}')" = "da575166fb04930199fefd5b70fbde0b" ] && [ "$(md5sum '/usr/bin/odu_watchdog.sh' | awk '{print $1}')" = "3bcd727c581878ba4e62bb8ac892f2d3" ] && [ "$(md5sum '/usr/bin/verify_odu.sh' | awk '{print $1}')" = "be3c52daab579d700fbd8f0c07f4b0db" ] && [ "$(md5sum '/usr/bin/web_ports_setup.sh' | awk '{print $1}')" = "2df510e0128c183eaee517383e7657b4" ] && [ "$(md5sum '/usr/bin/signal' | awk '{print $1}')" = "b777fd1651a915c12d7c34011e22f22d" ] && [ "$(md5sum '/etc/init.d/universal-cpe' | awk '{print $1}')" = "78f2c5008746a2ae0579373b351c2bca" ] && [ "$(md5sum '/lib/netifd/proto/464xlat.sh' | awk '{print $1}')" = "dd69d9d5d4391229bc3e596217c7f04e" ] && [ "$(md5sum '/usr/bin/clat_hotplug.sh' | awk '{print $1}')" = "1f384866d2cbe3cc8803a0872b1d515e" ] && [ "$(md5sum '/usr/bin/modem_reconnect.sh' | awk '{print $1}')" = "e4726324aa1834b48b7ddd33f6aeecf3" ] && [ "$(md5sum '/usr/bin/update_cellular_status.sh' | awk '{print $1}')" = "7af61a3759cfd3780a1d49e7a597f7cf" ] && [ "$(md5sum '/usr/bin/mstc_switch_inspect.sh' | awk '{print $1}')" = "8e146d42a9f5e960309aa972c66ca0a2" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/18_cpu.js' | awk '{print $1}')" = "bf7fa10d8d5b36bca7fe0893d0b86944" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/27_temperature.js' | awk '{print $1}')" = "dc7a55883c668f09206a636e7da259aa" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/35_cellular.js' | awk '{print $1}')" = "9cb82886f085f0737fa0c7fc240a7315" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/bandmanager.js' | awk '{print $1}')" = "81dbe309b1f39dd24ad936fab4aad73c" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/celllock.js' | awk '{print $1}')" = "dac0f8b4d896d43fe56f68f9e452d061" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/sms.js' | awk '{print $1}')" = "47e72bc0d6712f626393932f6b0891a1" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-bandmanager.json' | awk '{print $1}')" = "80c850138eb9061a61fa9bef2398112a" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-odu-sms.json' | awk '{print $1}')" = "264baf3979c23a583dde02fc79607f66" ] && [ "$(md5sum '/usr/share/luci/menu.d/luci-mod-modem.json' | awk '{print $1}')" = "c382a0a119ac8bfbf70ecc169fd7c2fc" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/pdu.lua' | awk '{print $1}')" = "8e8cd19c3935e08ca6e62d758990ce75" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/db.lua' | awk '{print $1}')" = "c5dd86a5396c838f3dcaed337222eb2b" ] && [ "$(md5sum '/usr/bin/odu-smsd' | awk '{print $1}')" = "9174eed2b87815da2427cc179199e90e" ] && [ "$(md5sum '/etc/init.d/odu-smsd' | awk '{print $1}')" = "c513a2cc38fe1651d7784063fb8c45c6" ] && [ "$(md5sum '/www/cgi-bin/api' | awk '{print $1}')" = "2899a0ebf7536aa1ef63022694ba7cd4" ]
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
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
1R/2wZv/rXII21x6MjnQ7vjR1jMvrAWxTQ9TYSA324+Ggo7tRdvk7haJHvmpUKEd3XgCTLYO1of5TBPyH8cKuIGRv2whRR9X
8TRpCSap5kkL38Ip4PMFtkxq5KWxkvWu71grac3GZCtZUzQZCIEoAzXayIY7o3goLkOM4BwOouZU5kxeHAfJU9YrBelpZKQ8
2KQKZXrdoGdSi2uAY5A8AV6G21F6NAbbRmqsA2H2mAWDjPgMXxpraOQg0w+tFXuBxsGf8QxjKuLNuEI0S/7sw+zYyfB+Ogqe
YgLsCS7TDOT9KXCIoDz/OzIdLlb3nRWWybx50U05Dkq/i2ZXU9n/xJ34PU1/psn/WK1Wy579T7lS+ZT/8XfJ/ocyPupfgz46
gJjr9etwuAc0dBLGMfz8Kmy0wkGgTR/iiDYAXImUCFtqRVCh37tCWLSE50ewqq9AwGvNo37LfC0BdAkZJAM6EKmG2SmI4fsl
A3YqIRMWYWXVfqNC/EIt085eGg57pbD7Uj+UYgYdtfIzqlHvgxUUGH/YFgiNfrQTokaw3xjeoN/tkO1meqzypj+ALxnO4I9S
cxC2+EoUv8/HjU5Y7A0iEGHmVZEbGmhVXf9UYMzYp8+PNFqQA/EzG8b5PBwub6C535BWYJ5419gCiOPeSCqMqPcEnOpc9lqv
U5qQHLh4ijc7KS2437EBCmHEiooFSrluBvyKBnd+AcaZRAczyumbjLp7pmTkgV+oZd3t/2xQ6t3aV/nhgK41wjuxjdGFgoDG
r1WiWEO4D8lHCt/71enpkdxPeFPIy20EipRQMw2gZFi74c2gd4fQjRZeYtlyTJXcrCzP4s5KAAtYLzeMjbUucv/2h7/7/Id/
ePtPb//57f9++y9v//vbP33effvXb//X88Hb//D2H979Zf3dP777i3d/8+6f3/3tu39693fv/vrdf3r7J2//8e1/fvtn4mfP
c7M//P3cz+eD/IOHhWJpoVypLtaWlldWH609/mL9yZc//JeNp5tb2zvPvtr9g6/39g8Oj35xfHJ69stfffPrP3z779/+1ds/
f/sff/ivP/zfxmUTFtT1TfTdbbvT7fVfDOLh6OXdq9e/efv3b//H2//29v+8/dtvv3/z/Pn5H1/80f/7d/+S801ZZIR46F/S
mAUnBzqrxQEs1LxpDDaGQZRnZXgxmX7G2Cyw7YRjxBU2YjgLn3TiAEUEYyDEv5R2ooxWYgPST5TFyf6JCj4uJ4MKG+MBzB8I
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
ScZCxY7antyeiChzz6sryHLNJiVSB++gJ5BaBUM2+RyTy6BS9dZBlUm1alaCXEPM76vLKSy/Opbqq76rfRrZV6Zh/pjnvvKh
pC2bH9yTtL1qv0XSHkzB+geTeb8uJo8ZzMtVhAMqnE/DwSJgq5XDrzO4uxWs025tjtjp2lz8IIDzTT6XYuBj6aDRSIuvut2c
0anUH/jtqH3Kit7g9X3O2vHcUorxC2lhlndCUW62MedNo/sa8Iij1oglmys4E5nkd85yK5fKlLInZYErmq0uLcv1bcu7cKJi
C0l4sCKoFJR8V7A3wIwWPAn33vKtEaYRCT3HKQKsFlYlxpnyqmvRZZ1GUG8FB6wenibVfiePIHSp1onrzZuwecvGT2X/222U
+ql5dV2PX3eb6lNGphw8etVH3YiC9MbWOSJOjwuUlcEWCFKFNUoKLByTva+zp1r5P1d2nHbsWEKqtOQapkZ2lfKrTTSvt8LO
QK0Fscz5eFbJ9B7ezOGbVOA6HWk69O006LXyo2ULfkrj3OA4FNKb20lrrrpcrdRqYxokfPwm74OVo6uwMqR01XYEA2byLlLw
WGLnz5+PcpyrRKdZrHKBJa3h+RYDSeH/Oc7MTm5izQpTwFBQKS/n7bKVLXhiouKPjbeT4HhazO+b2Tgjt7Gd0Zi9S6o1em1l
NbZg+Hb1/qpMH1Uv+no2GDutcUbo9slV7fzHmVS2kBuXMTi3kHvs50MeB607Hhp8vxe4wQRwg3uAm3/+PDc/Dtx8bv5eyAG8
8dg9T8Uuo7iVe9XUqnxYBuqogyG+669ajWGjTpe7mYEx2jFmRVygogsn+ycLlNUP4//VH5SGr4ZOkAxbQ43bW9/h8owomsdc
0X1ThIEwKLBh4JmvX6HWEbdpLKeYQ3D+7cLFw/znTuAujNp4G/XFTYQXCxHhPwiL1/Ke7iW0CYWHYQwy+GAYXTUwCuoVnGJE
tVxdLlaqxUpNcVtulU1NKewi9IDeafaEvcZ69Uq1XqnV05irraol9PWYqFbSGBtnW7tKD06W1MxazWFX1lPlDIApEZ/P7UCx
HMjGKB/jQOYuHuRz83kf2hDvhwZTwDsF8fMEbYOmAErinIRrwzjB9yn1vZ6np4nR8YJbr+rSOb9O3prYwrVq4qg12uQ7Hz4U
pDRmBU7TiVosUxWAzieFi4xR4ZbzqdHPHP/kRIowJH8vYwqVPZ+lGnL53zoQeXljLk12EPapYUQ3aF5T6Fqc4llMpc9nqY6K
psb991KTmQDWvmM81nW2WyJHs4KojrugNDWoRXWyfXCay2d/3zre2Dn1xQHPgTNH7InDSdCKtbfaK7xxSfelRXRV2kCZLcnx
eqLlUDA20yh50/Al0LFus6AXUTPMFXxT811iuiHeajESZFFAI+azVwHkyhHQ0QR9llIs2eKDPTvJ/Cb2ttAfe1XVH/SaYRzj
EY9cVeF/BQ55W++EHStlIhE+eqCGzTprNaGKl3VE8nxZ1r6flAPDoRy9UcFMI1xFnojZO7UddtfnWvk1Qf63Juarxg2GhbDV
nyRq+fyYsyHSAqNX4jjbiawXVrT3y3QPNgUAPdnUs+PRxq8cz7YpqGOLy+PBHxEhV8KWcVJbp3Gw27Y77rWYTw3RIMOz+/1X
gcZNz61SMgZ4YpeDIzssnBam9lS6A02QMHCpsWeM4ZuCrlzZ3dZKFJvGe0dBALx3bFOegMrLWf0yvqH6uzGt1og0hyrmkbVT
S91Ex9+wHXLObT01PvSC2YykZP+iDYfLWsYehbpreSK9HMuQSFbjyE7mWgtANgEwmD5ad66zE8vUg+kjm+km5+daGxu/xDjS
Z828NSe8rOE/7GZYrWkkNOmhMEwDzZn7EuTnMXtDItKNPguJ9yOcgg5UmqSdaCLt6M1gLOmo7k5LPpjJQ41QOgZZdHWCHNbb
o2R0I6GyMIQdj67MWM26g5nCuPP5ZFjXdCdMk3pwEs5wAugjst1etyj5GeYXFkFnGLFjtkY5wTahSH4coikbSWqc7Waji0YO
6B0SUGJkDcnSqQJydTLcsx1TQPZHN1v5bK5Dn+05t6VKQnLKnNpFkoHryp41DJ22bEeFdtcTmlNCEpvo6u3uVJH2OH2dnU2a
2kVPp67xxBumWOtIgYTWta34lEGP7UTCDMtBEcR1Dnwh4wxjkg+jWuIRVRcE8LfgXRaoSNbDOmezzwACQ26Xp6RInBoukOV1
oqaskJcyJRrH9ufqJi5hufhoo7jTKF5dPPxcCsazupEnMBDl5H4ct3uO/bVMx24fwuoqeqLSnsE4WY4VdJQ+7LZfqzkwLMCE
IimvH29virOD4+2NLSA7+oXPBEd6g7D8Ej+WRqfsZSBaAyD7WIy6bQQt155hVgo9jNNBoNRPL/ch3qd5MqsaGltw9aVzTVbn
s4bClH4Fhm6MMC3SNT+GSj7GJGb3KQf0lstnYuJ9SKqFSJaTPMeyC5PhjZBqrGy2amisU7Gy9pHXVlvr7r6EEIB7Luaz9FFm
vDPj5jdfN9shyBtk/0n2db69mLpzyrqa0loUtHWwMM5pzBSrLXM4NHyadM84zvQq2/gq3fxq4xQaFdCUs+E5947J5vR26Lbl
vfYNZW3O1LtLGhRygIcuTby+EcvrDYiB4o3XILxG43c8T8ivBK2Ycl8G9LxYdnVhKXdqDMC9aY8GlD7dobLd4+1nX9LUOZog
OcXhdZ3DC1NdvRFiJeTt1QIa31bybIuqlRNp3SLDb4TmSm2yBXLbTvZZ3QMmu6z7tOR3aOlZeo90jZpfYzurAnKeJRVQ47yy
dMGKwmbNe+fxP+5+N4Tpxk6EXVTi2LSUrUiYRDL2ANm3oRk04V6YOiThsZqd9bJZv97Xk62vxn3dPxnz9Rl+ro6pfLRee1RY
qRTKhWwgB/u760BqUKZil7IHzBuv5J7dBJHRn/iTzY1M0kfTejJhQEUd1FWK1Dmq5ug1beFm3jqVkHW+QxtMGdJqPwiGMoxF
pbYkL+vgCx3EKmpV5R7K/QwepIxD3ohQMLl1OpfuFrUlRfrcPrpI0HFDKe+xdkRujbAUUZxHLwolrNlDLfcOu2fjicmKl0jO
CTJMXr3ZoLu/glj2ckR3nJzh34vcyT7hvJ0Tb9KSh/dhlXWsyXUPLPOI1BGQYQ4Pxfo/89SO+U8+k2OMCDi3YpmcAMikAQyv
Xi32QVWW+vLaFCmhVYXjgIO9HMS99Rp0etlWRPqnnrpCX2/VrhVnmnxlhsxq0gwRyD8F/Z/5jLWhJ1EOS8agpAj9nJc09s/J
hjZsmXkUy92w7BVkwjFxV3ssWmsyck7mFuzEFNjXQZOGX+7yaO7XpPx9/gmUhi1rKpBFcdVMOsCRrL7PpFgTU5UzUp1MpzwV
0vYvYwKqPPwTNOCar7kOSAZmaiknDTdOaVKiky5KrkBFOqf08LaVqjYOyLhztTgZjxhH/WM/ES8CIcdKlgW8WRvP8BQbi68t
NsaAUtgXJUZnFT9pdsI67ACdaIhOTCWOPIlPHH2SXkYtMSeqS0t5PIT4lMZAG+02S26O0GHHfLOurSwTK75uSLBADlBLidyl
w7h8LiXD4Pk3WXKeKQG8f1MWh/YQYQnvjtAkH0MtPGNn24oDgJKxF8df8n7EInJp1u3cH8EYnM/iQCj1iImAx/zavv9xjUWE
GVz7JGKJXYymbUVHo0M+o5YhYlZKp6wbJ3NLQkEZmRIKEhsvRC1FasR4cCpKLSucFXr5hIpS9olEDSkmENKkO3WEW0cZeCij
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
    foreach ($core in @("libc", "kernel", "firewall", "libopenssl1.1", "libubox20210516", "libubus20210630", "libuci20130104", "libjson-c5", "libblobmsg-json20210516", "liblua5.1.5", "lua", "rpcd")) {
        if ($core -eq "libopenssl1.1" -and $haveText -match 'libssl\.so') { $skip[$core] = $true }
        elseif ($core -eq "libubox20210516" -and $haveText -match 'libubox\.so') { $skip[$core] = $true }
        elseif ($core -eq "libubus20210630" -and $haveText -match 'libubus\.so') { $skip[$core] = $true }
        elseif ($core -eq "libuci20130104" -and $haveText -match 'libuci\.so') { $skip[$core] = $true }
        elseif ($core -eq "libjson-c5" -and $haveText -match 'libjson-c\.so') { $skip[$core] = $true }
        elseif ($core -eq "libblobmsg-json20210516" -and $haveText -match 'libblobmsg_json\.so') { $skip[$core] = $true }
        elseif ($core -in @("libc", "kernel", "firewall", "lua", "liblua5.1.5", "rpcd")) { $skip[$core] = $true }
    }
    if ($haveText -match '/www/cgi-bin/luci') { $skip["luci-base"] = $true }

    $roots = @(
        "uhttpd", "uhttpd-mod-ubus", "uhttpd-mod-lua", "libustream-openssl20201210",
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
grep -q '^arch all ' /etc/opkg.conf 2>/dev/null || echo 'arch all 1' >> /etc/opkg.conf
grep -q '^arch noarch ' /etc/opkg.conf 2>/dev/null || echo 'arch noarch 1' >> /etc/opkg.conf
grep -q 'arch aarch64_generic' /etc/opkg.conf 2>/dev/null || echo 'arch aarch64_generic 15' >> /etc/opkg.conf
: > /tmp/.odu_opkg.log
for f in $(cat /tmp/.odu_ipks/order.txt); do
    [ -f "/tmp/.odu_ipks/$f" ] || continue
    opkg install "/tmp/.odu_ipks/$f" >>/tmp/.odu_opkg.log 2>&1 || \
    opkg install --force-depends --force-overwrite "/tmp/.odu_ipks/$f" >>/tmp/.odu_opkg.log 2>&1 || true
done
for d in /etc/uci-defaults/30_luci-* /etc/uci-defaults/50_luci-*; do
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
