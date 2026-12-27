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
$PayloadSha256 = "23857fd9ee56df24830128f663b73f2dd4708aa7f06c25d45439015d88b8955b"
$Md5CheckCmd = @'
[ "$(md5sum '/usr/bin/universal_cpe_unlock.sh' | awk '{print $1}')" = "2ade877f47f587a9427d72b19d47b85b" ] && [ "$(md5sum '/usr/bin/set_led.sh' | awk '{print $1}')" = "da575166fb04930199fefd5b70fbde0b" ] && [ "$(md5sum '/usr/bin/odu_watchdog.sh' | awk '{print $1}')" = "04699a1006d5ff440b167ad284595f02" ] && [ "$(md5sum '/usr/bin/verify_odu.sh' | awk '{print $1}')" = "be3c52daab579d700fbd8f0c07f4b0db" ] && [ "$(md5sum '/usr/bin/web_ports_setup.sh' | awk '{print $1}')" = "2df510e0128c183eaee517383e7657b4" ] && [ "$(md5sum '/usr/bin/signal' | awk '{print $1}')" = "b777fd1651a915c12d7c34011e22f22d" ] && [ "$(md5sum '/etc/init.d/universal-cpe' | awk '{print $1}')" = "78f2c5008746a2ae0579373b351c2bca" ] && [ "$(md5sum '/lib/netifd/proto/464xlat.sh' | awk '{print $1}')" = "dd69d9d5d4391229bc3e596217c7f04e" ] && [ "$(md5sum '/usr/bin/clat_hotplug.sh' | awk '{print $1}')" = "cc74eb038319bc983a000063da3ad96a" ] && [ "$(md5sum '/usr/bin/modem_reconnect.sh' | awk '{print $1}')" = "212576991f0b43a050a0fe0cc6775932" ] && [ "$(md5sum '/usr/bin/update_cellular_status.sh' | awk '{print $1}')" = "7af61a3759cfd3780a1d49e7a597f7cf" ] && [ "$(md5sum '/usr/bin/mstc_switch_inspect.sh' | awk '{print $1}')" = "8e146d42a9f5e960309aa972c66ca0a2" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/18_cpu.js' | awk '{print $1}')" = "bf7fa10d8d5b36bca7fe0893d0b86944" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/27_temperature.js' | awk '{print $1}')" = "dc7a55883c668f09206a636e7da259aa" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/35_cellular.js' | awk '{print $1}')" = "9cb82886f085f0737fa0c7fc240a7315" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/bandmanager.js' | awk '{print $1}')" = "81dbe309b1f39dd24ad936fab4aad73c" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/celllock.js' | awk '{print $1}')" = "dac0f8b4d896d43fe56f68f9e452d061" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/sms.js' | awk '{print $1}')" = "47e72bc0d6712f626393932f6b0891a1" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-bandmanager.json' | awk '{print $1}')" = "80c850138eb9061a61fa9bef2398112a" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-odu-sms.json' | awk '{print $1}')" = "264baf3979c23a583dde02fc79607f66" ] && [ "$(md5sum '/usr/share/luci/menu.d/luci-mod-modem.json' | awk '{print $1}')" = "c382a0a119ac8bfbf70ecc169fd7c2fc" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/pdu.lua' | awk '{print $1}')" = "8e8cd19c3935e08ca6e62d758990ce75" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/db.lua' | awk '{print $1}')" = "c5dd86a5396c838f3dcaed337222eb2b" ] && [ "$(md5sum '/usr/bin/odu-smsd' | awk '{print $1}')" = "9174eed2b87815da2427cc179199e90e" ] && [ "$(md5sum '/etc/init.d/odu-smsd' | awk '{print $1}')" = "c513a2cc38fe1651d7784063fb8c45c6" ] && [ "$(md5sum '/www/cgi-bin/api' | awk '{print $1}')" = "2899a0ebf7536aa1ef63022694ba7cd4" ]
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
D+PQ5BOjONqjzvHfFQT5aJOGzEQNWeEpjTl7+jZLNmhP3+Z2C0+Lb8vFBaDYHww6R+lusUnGdCYHgBAVrw4vhaIoodeJygmg
EAeyk82yfLm8x54xUYM9ZRWWy7HJi3nAom7tm4g+3+WhJRQLtfOFbmuuZcO4NNjOx/NeI39hvjetW/OeZXdgnDyTsWavK+U+
tBeT43NynDDZVZhsWbevX7Fs9aRYO8lhK5wp5H+8h5rwrUafvbLNIT7+jLaiWJY4lpL9AjVKZ5rz3uHZvRdqLvaU0Yt+lIv8
Qs3Gm2jciERvkSGo2cc6mZ+GukjrPs1JMfPWzBAxetjCXLEsTFAOq/BvOMNeAVzTrK/diiZpiVOT6gTyqLQYrKrjRRzjs+Q5
55PvS4n/KfM/Ff5nz4+NqT6iZiy4F43v4BXjVh8S6JvHx/0BD3Ibcg4jp3slgm0ofq06NOrtGAU5R6CBd5oZ25nAYPCMgFuH
Mig/6XdsqM+JPpe2HqDanSArQn7mWOPRXPvwaY5PZePv6tUn015oI9Mdf5q5uvi0mBvjdEasaFjOgokVi1eZ/7+eNpIsof9A
+R9E/+j7v/Wv/h9/rPzvmcujEsQyv8RxQBrq0BO/ZBhkjPUGu5B0x2CrbvXakIBnBjTrF3bkULenudeNZMN9eUhAx8he/7x1
fFRGhSRvyVkusC3MD5nDM/Eg7Xima+imIoxIANqlPLZE3pzFB1/xzggz0crnykZNJjCU8bUxm9i6+SWsbHgk+cND+ADiVrmU
UjqaSpE2ZeTwAfVOH9T5EV6rjMgIyhzrSjr6MNO9iXdTU0x4C1wMUmxdYM0L7dZke3gZUS6xmlJqPLMc3W/6HvG0FhE0vQu7
ZNeDmOD03o1dYq3Nr+2EbjcJktyj7v8T9wgMoAA7ujGdFCmgWxHEiQ8gTTymAega/l+v1qph/l+rfeX/f7j+x596lmfHOq7S
fHOiLfAJb5GHji5D1kNKGVsz9gr4xky3oe4LDWUqy/SYPCcqFeYz39kG3XCQfz5jZ8MLVq7iTSb50ZT3qiWGzzLIE1Sn2zq9
OG6P8OFccS3wMfWkwCjyx3Rp8rBAAD6aKAP5isxCQRA6j1xIqcjPR/QVmvpbGnkUfRsJtLkxNLGqJxzz8fSKFDjyu0EvaKR3
Kl4Kyt1wJgWpfAcKg6gvSy7qJFbDXxGlx12aJKT/jsLvE3QLGV0BZwU+5KwrnXqCh0n8yN8LFxI2JuBrSqknWcY7gjedaHs0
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
AEEN2UViqU0LA+SLE3gyhQCerotqzVlj8W7Kedh+ifOBZTbNe2wLDlpiyOHfOMYTHjQDx5M+qN3qTced6pqUj1gy6E9upBYz
oGm8yBpxwwif1OgvVZulj9N12oZl9a36lzPGxPkMsdBYF5bfruzwx9rkZIqF3mDfsCylZEHEDAlOioT2CI4lVgPTEowBWGLM
utjadvS7kHgiur/hC/BlbwDxp9Pl3+k+N2PwhaY0lHRGnTUpeX13+ujsq9Ny8fEZ/hFzxblgLj9XOnv4BYyYf5aE70kvMlNS
A3bIEYqmCBzYt3WV5DbAZbwg2VyBuE5BMzbg9SgXMZsq2KuRRbqc4SbRTQzRMh593U4QkJRSdg+Ot49OxOGR2H1+cHiEq8jJ
oV4jJEsLlMxRMBJGQfCKlMBasV4LeV69C2pZTrRGiF9v7L3cPhbBHJQiwUTglf7X4m9roUdnp7mWXKuOt/e2N0/QKKmLC5tm
s3rPi7jnrd8yVar+zYlHzW+9uiBZkZ43b5YsuedGq0l4bE08s8WWiwsTZcG8Y7fbc56R+wRnA6kkdEuWRYMnZDgapLwJ/9NJ
RSVBdI1Wq25WbGkFGyiiI/sNst6RRhxjqPD2hIdCwTqXRjaxRtNfz1uoO59236PyLKeNqaj6aPvF3samImtHcFFrs2W/wn0y
npi5g4wgkCRgItdWknz52qVZqp9izyEJip2jw30Xzd98vQ2zEnBdh03x4dEWSBzPfktC1cbxZoLQoVzea1QWzd+CxsldJZO6
/VnklkaMpqNyXPzo+VNpATPBPl3a/wws+x9StVgxYlJsqS0d3eC06p39KG0O2hP2yPPNUfuxrTQvCEpw24JxBDl53MCxds3u
EKJ6R7bTx92jKEWBEnXX5mL1P6p+5G7AnkkFfwIV0saR68paihisbn/mamRxbisBr78EckgRnx9dtDFyD8yqdmj4UtBpvK1j
Imc7wOFo2Lu4sKc+ukHpgsQ/q2WH2Ti05XahnG9bsIOBLfUJzTmeLXKikN6T+Rf/UG2Hn/u7B2a7JB8rppg59NZe4ct1mPji
+dHhyxc4e6FeHHxuYN7MAEnR1zZJY6u8CA/XLhlfD05V9BDXSFMP/zVRunJpNJoheZbowlp0YPFZp1ui5tYWe1UtnbkLo12l
ZB0+xOUz12Pq0h7I3O1ZpTfjeL4luWfOVoKN4zFueKrLmINZjecuMfW5y1myZncdgUSNtp7f1zjhxs9VtVqlcCiat2Om7Kfz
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

$script:UseTtyShell = $false
$script:UseDataOpenwrt = $false

function Invoke-OduSshTty {
    param(
        [string]$RemoteCmd,
        [byte[]]$StdinBytes = $null,
        [int]$TimeoutSec = 30,
        [switch]$BatchMode,
        [switch]$RawBytes
    )
    $sshExe = (Get-Command ssh -ErrorAction Stop).Source
    New-Item -ItemType Directory -Path (Split-Path $KnownHosts) -Force | Out-Null
    $argsList = @(
        "-T",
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

    $tok = "{0}_{1}" -f $PID, ([DateTime]::UtcNow.Ticks % 1000000)
    $sMark = "__ODU_S_${tok}__"
    $eMark = "__ODU_E_${tok}__"
    $cmdBody = ($RemoteCmd -replace "`r`n", "`n")
    if ($RawBytes) {
        $cmdBody = "( $cmdBody ) | (command -v base64 >/dev/null 2>&1 && base64 || openssl base64)"
    }
    if ($null -ne $StdinBytes -and $StdinBytes.Length -gt 0) {
        $b64 = [Convert]::ToBase64String($StdinBytes, [Base64FormattingOptions]::InsertLineBreaks) -replace "`r`n", "`n"
        $eof = "EOF_IN_$tok"
        $scriptTxt = "printf '$sMark\n'`ncat << '$eof' | (command -v base64 >/dev/null 2>&1 && base64 -d || openssl base64 -d) | ( $cmdBody`n )`n$b64`n$eof`n__RC__=`$?`nprintf '\n${eMark}:%s\n' `"`$__RC__`"`nexit 0`n"
    } else {
        $scriptTxt = "printf '$sMark\n'`n$cmdBody`n__RC__=`$?`nprintf '\n${eMark}:%s\n' `"`$__RC__`"`nexit 0`n"
    }
    $scriptBytes = [System.Text.Encoding]::UTF8.GetBytes(($scriptTxt -replace "`r`n", "`n"))

    $ap = $null
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $sshExe
        $psi.Arguments = ($argsList | ForEach-Object {
            if ($_ -match '[\s"`\\$]' -or $_ -eq "") {
                $q = [regex]::Replace($_, '(\\*)"', '$1$1\"')
                $q = [regex]::Replace($q, '(\\*)$', '$1$1')
                '"' + $q + '"'
            } else { $_ }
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
        $proc.StandardInput.BaseStream.Write($scriptBytes, 0, $scriptBytes.Length)
        $proc.StandardInput.BaseStream.Flush()
        $proc.StandardInput.BaseStream.Close()
        $tOut = $proc.StandardOutput.ReadToEndAsync()
        $tErr = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($TimeoutSec * 1000)) {
            try { $proc.Kill() } catch {}
            throw "SSH command timed out after ${TimeoutSec}s"
        }
        $proc.WaitForExit()
        $rawOut = $tOut.Result
        $rawErr = $tErr.Result
        $rc = $proc.ExitCode
        $body = $rawOut
        $sIdx = $rawOut.IndexOf($sMark)
        $eIdx = $rawOut.LastIndexOf("${eMark}:")
        if ($sIdx -ge 0 -and $eIdx -gt $sIdx) {
            $body = $rawOut.Substring($sIdx + $sMark.Length, $eIdx - ($sIdx + $sMark.Length)).TrimStart("`r", "`n")
            $tail = $rawOut.Substring($eIdx + $eMark.Length + 1).Trim()
            $rcLine = ($tail -split "`r?`n")[0].Trim()
            [void][int]::TryParse($rcLine, [ref]$rc)
        }
        $outB = if ($RawBytes -and $rc -eq 0) { [Convert]::FromBase64String(($body -replace '\s+', '')) } else { [System.Text.Encoding]::UTF8.GetBytes($body) }
        return @{ Code = $rc; Bytes = $outB; Stdout = $body; Stderr = $rawErr }
    } finally {
        if ($ap -and (Test-Path $ap.Dir)) {
            Remove-Item -LiteralPath $ap.Dir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-OduSsh {
    param(
        [string]$RemoteCmd,
        [byte[]]$StdinBytes = $null,
        [int]$TimeoutSec = 30,
        [int]$Retries = 1,
        [switch]$BatchMode,
        [switch]$RawBytes
    )
    if ($script:UseTtyShell) {
        return Invoke-OduSshTty -RemoteCmd $RemoteCmd -StdinBytes $StdinBytes -TimeoutSec $TimeoutSec -BatchMode:$BatchMode -RawBytes:$RawBytes
    }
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

            if ($rc -eq 255 -and $errText -match 'exec request failed on channel 0') {
                $script:UseTtyShell = $true
                return Invoke-OduSshTty -RemoteCmd $RemoteCmd -StdinBytes $StdinBytes -TimeoutSec $TimeoutSec -BatchMode:$BatchMode -RawBytes:$RawBytes
            }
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

function Decode-ChunkedBody([byte[]]$RawBytes) {
    $ms = New-Object System.IO.MemoryStream
    $pos = 0
    while ($pos -lt $RawBytes.Length) {
        $lineEnd = -1
        for ($i = $pos; $i -lt $RawBytes.Length - 1; $i++) {
            if ($RawBytes[$i] -eq 13 -and $RawBytes[$i + 1] -eq 10) { $lineEnd = $i; break }
        }
        if ($lineEnd -lt 0) { break }
        $szHex = ([System.Text.Encoding]::ASCII.GetString($RawBytes, $pos, $lineEnd - $pos) -split ';')[0].Trim()
        $chunkLen = 0
        try { $chunkLen = [Convert]::ToInt32($szHex, 16) } catch { break }
        $pos = $lineEnd + 2
        if ($chunkLen -eq 0) { break }
        $take = [Math]::Min($chunkLen, $RawBytes.Length - $pos)
        $ms.Write($RawBytes, $pos, $take)
        $pos += $take + 2
    }
    return $ms.ToArray()
}

function Invoke-WebHttp([string]$Method, [string]$Url, [System.Net.CookieContainer]$Cookies, [string]$Referer, [string]$Body = "", [string]$ContentType = "", [switch]$Ajax) {
    # Tolerant raw HTTP/1.1 client avoids .NET HttpWebRequest strict header parser crashes on Zyxel mini_httpd CGI headers
    $uri = [Uri]$Url
    $useTls = ($uri.Scheme -eq "https")
    $port = if ($uri.Port -gt 0) { $uri.Port } elseif ($useTls) { 443 } else { 80 }
    $tcp = New-Object System.Net.Sockets.TcpClient
    try {
        $ar = $tcp.BeginConnect($uri.Host, $port, $null, $null)
        if (-not $ar.AsyncWaitHandle.WaitOne(10000, $false)) { throw "HTTP connect timeout to $Url" }
        $tcp.EndConnect($ar) | Out-Null
        $tcp.ReceiveTimeout = 10000
        $tcp.SendTimeout = 10000
        $stream = $tcp.GetStream()
        if ($useTls) {
            [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12 -bor [System.Net.SecurityProtocolType]::Tls11 -bor [System.Net.SecurityProtocolType]::Tls
            $ssl = New-Object System.Net.Security.SslStream($stream, $false, ({ $true }))
            $ssl.AuthenticateAsClient($uri.Host)
            $stream = $ssl
        }
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.Append("$Method $($uri.PathAndQuery) HTTP/1.1`r`n")
        [void]$sb.Append("Host: $($uri.Authority)`r`n")
        [void]$sb.Append("User-Agent: Mozilla/5.0`r`n")
        [void]$sb.Append("Connection: close`r`n")
        if ($Referer) { [void]$sb.Append("Referer: $Referer`r`n") }
        if ($Ajax) { [void]$sb.Append("X-Requested-With: XMLHttpRequest`r`n") }
        if ($null -ne $Cookies) {
            $ch = $Cookies.GetCookieHeader($uri)
            if ($ch) { [void]$sb.Append("Cookie: $ch`r`n") }
        }
        $bodyBytes = if ($Method -eq "POST") { [System.Text.Encoding]::UTF8.GetBytes($Body) } else { @() }
        if ($Method -eq "POST") {
            $ct = if ($ContentType) { $ContentType } else { "application/x-www-form-urlencoded; charset=UTF-8" }
            [void]$sb.Append("Content-Type: $ct`r`n")
            [void]$sb.Append("Content-Length: $($bodyBytes.Length)`r`n")
        }
        [void]$sb.Append("`r`n")
        $hdrBytes = [System.Text.Encoding]::ASCII.GetBytes($sb.ToString())
        $stream.Write($hdrBytes, 0, $hdrBytes.Length)
        if ($bodyBytes.Length -gt 0) { $stream.Write($bodyBytes, 0, $bodyBytes.Length) }
        $stream.Flush()

        $ms = New-Object System.IO.MemoryStream
        $buf = New-Object byte[] 8192
        $hdrEnd = -1
        $sepLen = 4
        $contentLen = -1
        $isChunked = $false
        while ($true) {
            try {
                $n = $stream.Read($buf, 0, $buf.Length)
            } catch [System.IO.IOException] {
                if ($ms.Length -gt 0) { break }
                throw
            }
            if ($n -le 0) { break }
            $ms.Write($buf, 0, $n)
            $cur = $ms.GetBuffer()
            $curLen = [int]$ms.Length
            if ($hdrEnd -lt 0 -and $curLen -ge 4) {
                for ($i = 0; $i -le $curLen - 4; $i++) {
                    if ($cur[$i] -eq 13 -and $cur[$i+1] -eq 10 -and $cur[$i+2] -eq 13 -and $cur[$i+3] -eq 10) {
                        $hdrEnd = $i; $sepLen = 4; break
                    }
                }
                if ($hdrEnd -lt 0 -and $curLen -ge 2) {
                    for ($i = 0; $i -le $curLen - 2; $i++) {
                        if ($cur[$i] -eq 10 -and $cur[$i+1] -eq 10) {
                            $hdrEnd = $i; $sepLen = 2; break
                        }
                    }
                }
                if ($hdrEnd -ge 0) {
                    $preHdr = [System.Text.Encoding]::ASCII.GetString($cur, 0, $hdrEnd)
                    if ($preHdr -match '(?im)^transfer-encoding:\s*[^\r\n]*chunked') {
                        $isChunked = $true
                    } elseif ($preHdr -match '(?im)^content-length:\s*(\d+)') {
                        $contentLen = [int]$matches[1]
                    }
                }
            }
            if ($hdrEnd -ge 0) {
                $bodyHave = $curLen - ($hdrEnd + $sepLen)
                if (-not $isChunked -and $contentLen -ge 0 -and $bodyHave -ge $contentLen) { break }
                if ($isChunked -and $curLen -ge 5) {
                    $tail = [System.Text.Encoding]::ASCII.GetString($cur, [Math]::Max($hdrEnd + $sepLen, $curLen - 7), [Math]::Min(7, $bodyHave))
                    if ($tail -match '(?:^|\r?\n)0\r?\n\r?\n$') { break }
                }
            }
        }
        $all = $ms.ToArray()
        $sepIdx = $hdrEnd
        if ($sepIdx -lt 0) {
            return @{ Status = 0; Body = [System.Text.Encoding]::UTF8.GetString($all); Headers = @{} }
        }
        $hdrText = [System.Text.Encoding]::ASCII.GetString($all, 0, $sepIdx)
        $bodyLen = $all.Length - ($sepIdx + $sepLen)
        if (-not $isChunked -and $contentLen -ge 0 -and $bodyLen -gt $contentLen) { $bodyLen = $contentLen }
        $bodyRaw = New-Object byte[] ([Math]::Max(0, $bodyLen))
        if ($bodyRaw.Length -gt 0) { [Array]::Copy($all, $sepIdx + $sepLen, $bodyRaw, 0, $bodyRaw.Length) }

        $hdrLines = $hdrText -split "`r?`n"
        $statusCode = 0
        if ($hdrLines.Count -gt 0 -and $hdrLines[0] -match '^HTTP/\S+\s+(\d{3})') {
            $statusCode = [int]$matches[1]
        }
        $hdrMap = @{}
        for ($k = 1; $k -lt $hdrLines.Count; $k++) {
            $ln = $hdrLines[$k]
            $col = $ln.IndexOf(":")
            if ($col -le 0) { continue }
            $hn = $ln.Substring(0, $col).Trim().ToLowerInvariant()
            $hv = $ln.Substring($col + 1).Trim()
            if ($hn -eq "set-cookie" -and $null -ne $Cookies) {
                try {
                    $Cookies.SetCookies($uri, $hv)
                } catch {
                    try {
                        $rootUri = [Uri]"$($uri.Scheme)://$($uri.Authority)/"
                        $Cookies.SetCookies($rootUri, ($hv -split ';')[0].Trim())
                    } catch {}
                }
            }
            $hdrMap[$hn] = $hv
        }
        if ($hdrMap["transfer-encoding"] -match 'chunked') {
            $bodyRaw = Decode-ChunkedBody $bodyRaw
        }
        return @{ Status = $statusCode; Body = [System.Text.Encoding]::UTF8.GetString($bodyRaw); Headers = $hdrMap }
    } finally {
        $tcp.Close()
    }
}

function Invoke-WebHttpFollow([string]$Method, [string]$Url, [System.Net.CookieContainer]$Cookies, [string]$Referer, [string]$Body = "", [string]$ContentType = "", [switch]$Ajax) {
    $curUrl = $Url
    $curMethod = $Method
    $curBody = $Body
    for ($hop = 0; $hop -lt 4; $hop++) {
        $resp = Invoke-WebHttp $curMethod $curUrl $Cookies $Referer $curBody $ContentType -Ajax:$Ajax
        if ($resp.Status -in @(301, 302, 303, 307, 308) -and $resp.Headers["location"]) {
            $baseUri = [Uri]$curUrl
            $nextUri = New-Object System.Uri($baseUri, $resp.Headers["location"])
            $curUrl = $nextUri.AbsoluteUri
            if ($resp.Status -in @(301, 302, 303) -and $curMethod -eq "POST") {
                $curMethod = "GET"
                $curBody = ""
            }
            continue
        }
        return $resp
    }
    return $resp
}

function Enable-LanSshViaWebUi([string]$Scheme) {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12 -bor [System.Net.SecurityProtocolType]::Tls11 -bor [System.Net.SecurityProtocolType]::Tls
    [System.Net.ServicePointManager]::ServerCertificateValidationCallback = { $true }
    $base = "$Scheme`://$Ip/cgi-bin"
    $cj = New-Object System.Net.CookieContainer
    $loginPage = Invoke-WebHttpFollow "GET" "$base/login.cgi" $cj "$base/login.cgi"
    $mSid = [regex]::Match($loginPage.Body, 'id="id_SID_Reference"[^>]*value="([^"]+)"')
    if (-not $mSid.Success) { throw "Could not locate login SID on $base/login.cgi" }
    $sid = $mSid.Groups[1].Value

    $md5 = [System.Security.Cryptography.MD5]::Create()
    $pwHash = ($md5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes("$script:ActivePassword`:$sid")) | ForEach-Object { $_.ToString("x2") }) -join ""
    $postParams = "submitValue=2&LoginAccountValue=$([uri]::EscapeDataString($User))&LoginPasswordValue=$pwHash&LoginSidValue=$([uri]::EscapeDataString($sid))&AURL=login.cgi"
    $postResp = Invoke-WebHttpFollow "POST" "$base/login.cgi" $cj "$base/login.cgi" $postParams "" -Ajax

    $cookieHeader = $cj.GetCookieHeader([Uri]"$base/RemMagSSH.cgi")
    if ($cookieHeader -notmatch 'COOKIE_SESSION_KEY=') {
        if ($postResp.Body -match 'id="id_Auth_Error"[^>]*value="ON"') { throw "WebUI login locked out temporarily." }
        throw "WebUI authentication failed (incorrect password or active session elsewhere)."
    }

    $sshPage = Invoke-WebHttpFollow "GET" "$base/RemMagSSH.cgi" $cj "$base/RemMagSSH.cgi"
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
        $scheme = if ($UseHttps) { "https" } else { "http" }
        $r = Invoke-WebHttp "GET" "$scheme`://$Ip$Path" $null ""
        return @{ Code = $r.Status; Body = $r.Body }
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

    $instCmd = if ($script:UseDataOpenwrt) {
@'
: > /tmp/.odu_opkg.log
mkdir -p /data/openwrt /data/odu_sms
chmod 700 /data/odu_sms
ln -sfn /data/odu_sms /etc/odu_sms
for f in $(cat /tmp/.odu_ipks/order.txt); do
    [ -f "/tmp/.odu_ipks/$f" ] || continue
    mkdir -p /tmp/.odu_ext
    tar -xzOf "/tmp/.odu_ipks/$f" ./data.tar.gz 2>>/tmp/.odu_opkg.log | tar -xzf - -C /tmp/.odu_ext 2>>/tmp/.odu_opkg.log || true
    [ -d /tmp/.odu_ext/etc ] && cp -af /tmp/.odu_ext/etc/. /etc/ 2>/dev/null || true
    rm -rf /tmp/.odu_ext/etc
    cp -af /tmp/.odu_ext/. /data/openwrt/ 2>/dev/null || true
    rm -rf /tmp/.odu_ext
done
cat << 'EOF_OPENWRT_INIT' > /etc/init.d/odu-openwrt
#!/bin/sh /etc/rc.common
START=11
STOP=90
link_tree() {
    for d in /data/openwrt/usr/lib/lua /data/openwrt/usr/share/luci /data/openwrt/usr/share/libiwinfo /data/openwrt/usr/libexec/rpcd /data/openwrt/www/luci-static; do
        dst="/${d#/data/openwrt/}"
        if [ -e "$d" ] && [ ! -e "$dst" ]; then
            mkdir -p "$(dirname "$dst")"
            ln -sfn "$d" "$dst"
        fi
    done
    for src_dir in /data/openwrt/lib /data/openwrt/sbin /data/openwrt/usr/bin /data/openwrt/usr/sbin /data/openwrt/usr/lib /data/openwrt/usr/lib/rpcd /data/openwrt/usr/libexec /data/openwrt/usr/share/rpcd/acl.d /data/openwrt/usr/share/acl.d /data/openwrt/www /data/openwrt/www/cgi-bin; do
        [ -d "$src_dir" ] || continue
        dst_dir="/${src_dir#/data/openwrt/}"
        mkdir -p "$dst_dir"
        for f in "$src_dir"/*; do
            [ -e "$f" ] || [ -L "$f" ] || continue
            base=$(basename "$f")
            [ -d "$f" ] && [ ! -L "$f" ] && continue
            if [ ! -e "$dst_dir/$base" ] || [ -L "$dst_dir/$base" ]; then
                ln -sfn "$f" "$dst_dir/$base"
            fi
        done
    done
    mkdir -p /data/odu_sms
    chmod 700 /data/odu_sms
    [ ! -e /etc/odu_sms ] || [ -L /etc/odu_sms ] && ln -sfn /data/odu_sms /etc/odu_sms
}
start() {
    link_tree
    mkdir -p /tmp/luci-modulecache
}
EOF_OPENWRT_INIT
chmod 755 /etc/init.d/odu-openwrt
/etc/init.d/odu-openwrt enable
/etc/init.d/odu-openwrt start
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
    } else {
@'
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
    }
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
            $schemes = New-Object System.Collections.Generic.List[string]
            if (Test-TcpPort $Ip 80 1500) { [void]$schemes.Add("http") }
            if (Test-TcpPort $Ip 443 1500) { [void]$schemes.Add("https") }
            if ($schemes.Count -eq 0) { $schemes.Add("http"); $schemes.Add("https") }
            $webOk = $false
            $lastWebErr = ""
            foreach ($sch in $schemes) {
                try {
                    Enable-LanSshViaWebUi $sch
                    $webOk = $true
                    break
                } catch {
                    $lastWebErr = $_.Exception.Message
                }
            }
            if (-not $webOk) {
                Write-Host "[ERROR] WebUI LAN SSH unlock failed: $lastWebErr" -ForegroundColor Red
                return 4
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
    $dl = Invoke-OduSsh "cat '$remoteArch' && rm -rf '$remoteArch' /tmp/odu_bkp_stage" -TimeoutSec 60 -Retries 1 -RawBytes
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
    $dfRes = Invoke-OduSsh "echo OVL=`$(df -Pk /overlay | awk 'NR==2{print `$4}'); echo DATA=`$(df -Pk /data 2>/dev/null | awk 'NR==2{print `$4}'); echo TMPFS=`$(mount | grep -c 'tmpfs on /tmp/root' || true)" -TimeoutSec 10 -Retries 1
    $freeKb = 0; $dataKb = 0; $isTmpRoot = $false
    foreach ($ln in ($dfRes.Stdout -split "`r?`n")) {
        if ($ln -match '^OVL=(\d+)') { $freeKb = [int]$matches[1] }
        elseif ($ln -match '^DATA=(\d+)') { $dataKb = [int]$matches[1] }
        elseif ($ln -match '^TMPFS=([1-9]\d*)') { $isTmpRoot = $true }
    }
    if ($isTmpRoot -and $dataKb -gt 51200) {
        $script:UseDataOpenwrt = $true
        Write-Host "  [~] Detected 5MB RAM /tmp/root overlay + /data ext4 ($dataKb KB free); using /data/openwrt + 1restore persistence."
    } elseif ($freeKb -lt 1024) {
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

# Persist configuration across reboots on firmware builds using /etc/init.d/1restore + tmpfs /tmp/root
if [ -x /etc/init.d/1restore ] && mount | grep -q 'tmpfs on /tmp/root'; then
    PFILES=""
    for pf in \
        etc/config/uhttpd etc/config/luci etc/config/ucitrack etc/config/rpcd etc/config/dhcp \
        etc/uhttpd.crt etc/uhttpd.key etc/mini_httpd1.conf etc/mini_httpd2.conf \
        etc/shadow etc/universal_cpe.conf etc/odu_sms etc/firewall.user \
        etc/init.d/uhttpd etc/init.d/ucitrack etc/init.d/odu-openwrt etc/init.d/odu-smsd etc/init.d/universal-cpe \
        usr/bin/set_led.sh usr/bin/verify_odu.sh usr/bin/web_ports_setup.sh usr/bin/signal \
        usr/bin/universal_cpe_unlock.sh usr/bin/odu_watchdog.sh usr/bin/clat_hotplug.sh \
        usr/bin/modem_reconnect.sh usr/bin/update_cellular_status.sh usr/bin/mstc_switch_inspect.sh; do
        [ -e "/$pf" ] && PFILES="$PFILES $pf"
    done
    for pf in /etc/rc.d/S*odu* /etc/rc.d/S*uhttpd* /etc/rc.d/S*universal-cpe*; do
        [ -e "$pf" ] && PFILES="$PFILES ${pf#/}"
    done
    [ -n "$PFILES" ] && tar -czf /data/custom_backup.tgz.tmp -C / $PFILES && mv /data/custom_backup.tgz.tmp /data/custom_backup.tgz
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
