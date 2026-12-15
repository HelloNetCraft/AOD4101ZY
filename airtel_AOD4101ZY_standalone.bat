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
$PayloadSha256 = "ccbcb460a3fa5e8f369ab23ea6c38a50cf79b6ab46a70983ef5ddb6862103250"
$Md5CheckCmd = @'
[ "$(md5sum '/usr/bin/universal_cpe_unlock.sh' | awk '{print $1}')" = "dc4a6ed3591d491357ec3df628524300" ] && [ "$(md5sum '/usr/bin/set_led.sh' | awk '{print $1}')" = "da575166fb04930199fefd5b70fbde0b" ] && [ "$(md5sum '/usr/bin/odu_watchdog.sh' | awk '{print $1}')" = "7d1003e2928f8f9bbefb2dcfb3cfb68d" ] && [ "$(md5sum '/usr/bin/verify_odu.sh' | awk '{print $1}')" = "be3c52daab579d700fbd8f0c07f4b0db" ] && [ "$(md5sum '/usr/bin/web_ports_setup.sh' | awk '{print $1}')" = "b3d4e0496bab92c3acdfe9b812080b4f" ] && [ "$(md5sum '/usr/bin/signal' | awk '{print $1}')" = "b777fd1651a915c12d7c34011e22f22d" ] && [ "$(md5sum '/etc/init.d/universal-cpe' | awk '{print $1}')" = "78f2c5008746a2ae0579373b351c2bca" ] && [ "$(md5sum '/lib/netifd/proto/464xlat.sh' | awk '{print $1}')" = "dd69d9d5d4391229bc3e596217c7f04e" ] && [ "$(md5sum '/usr/bin/clat_hotplug.sh' | awk '{print $1}')" = "1f384866d2cbe3cc8803a0872b1d515e" ] && [ "$(md5sum '/usr/bin/modem_reconnect.sh' | awk '{print $1}')" = "e4726324aa1834b48b7ddd33f6aeecf3" ] && [ "$(md5sum '/usr/bin/update_cellular_status.sh' | awk '{print $1}')" = "7af61a3759cfd3780a1d49e7a597f7cf" ] && [ "$(md5sum '/usr/bin/mstc_switch_inspect.sh' | awk '{print $1}')" = "8e146d42a9f5e960309aa972c66ca0a2" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/18_cpu.js' | awk '{print $1}')" = "bf7fa10d8d5b36bca7fe0893d0b86944" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/27_temperature.js' | awk '{print $1}')" = "dc7a55883c668f09206a636e7da259aa" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/35_cellular.js' | awk '{print $1}')" = "9cb82886f085f0737fa0c7fc240a7315" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/bandmanager.js' | awk '{print $1}')" = "81dbe309b1f39dd24ad936fab4aad73c" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/celllock.js' | awk '{print $1}')" = "dac0f8b4d896d43fe56f68f9e452d061" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/sms.js' | awk '{print $1}')" = "47e72bc0d6712f626393932f6b0891a1" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-bandmanager.json' | awk '{print $1}')" = "80c850138eb9061a61fa9bef2398112a" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-odu-sms.json' | awk '{print $1}')" = "264baf3979c23a583dde02fc79607f66" ] && [ "$(md5sum '/usr/share/luci/menu.d/luci-mod-modem.json' | awk '{print $1}')" = "c382a0a119ac8bfbf70ecc169fd7c2fc" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/pdu.lua' | awk '{print $1}')" = "8e8cd19c3935e08ca6e62d758990ce75" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/db.lua' | awk '{print $1}')" = "c5dd86a5396c838f3dcaed337222eb2b" ] && [ "$(md5sum '/usr/bin/odu-smsd' | awk '{print $1}')" = "9174eed2b87815da2427cc179199e90e" ] && [ "$(md5sum '/etc/init.d/odu-smsd' | awk '{print $1}')" = "c513a2cc38fe1651d7784063fb8c45c6" ] && [ "$(md5sum '/www/cgi-bin/api' | awk '{print $1}')" = "2899a0ebf7536aa1ef63022694ba7cd4" ]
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
s4SppJxQdmgbQwmdGohuYw7w9AKs09Ic8CssQIwsXOvnpekTEHamzmVpmvHqBvYrPL9oeIR5zKhg/Hbk8ce97NLxlg2sGl/u
+KxKG5/97fwz37ozXq0r/vcz064/sMwn2n/hBHGb8eVWfqh6HFnLHkJcmAgJjdUm6+MisK9QZHwFB0iYJ9MB6QkERd10Vjam
wxGVH8yHw5eoWVi1uyAYa1MQjb1T/0Qn6dE/stv6XNcc/TUWsExOl4ur2LyYtKJYOtPYvrxl37HChFGG694MywL8BxPkjMKC
NUCSUjInrMYatY2QZM8TYMnsCavjjhc35x638OTJqW0tz3XN9oRGMTqLm4luuyXHuSzCkS9AmgDkO7Y0ptaMebXXr8eY5gp2
bDsFmPIqK/SZpwyQNYrQorowv2fDG3PC+IpDsfzasqcgSwG5z2xrwaFT+hSI3LV4gqAKQTs6s5cTkLXmc+vaEaCAAA3T0zOo
UEIjJECpI9M6Pu32xi9bw5ewqeFSKDxvssxe5egoTcDTcmVUbzMqaL6fDV+2js/e7FSd4xDWZvhoeGeBYOJ3wIr3lObWsJ5f
qeUm8hqlxYikzUv94DQrhwfVWrPcfIw/zYNms4kyd7D5n36KhcWlcCLnmNzILkdTR92LpALHcEGAZn/3qXLd1s0pKrhbx2xL
2BQmw+mZxBNoqfgf+Ptt+f36Lew7viPhUZ3wiz+Sp1fA50xtoR/x4cykY7Y1OPRzGESn4WYjOyBHksq+LVTeF8NNbKwgV9ZR
Zm+5F1MHVT1cVAlVtHUNKj3csvS1DSJPpLjYkqNjFpK7vjptbEccuMyCilNP6FFmUo70yjkvatPzIm1uE30Mn8f8JHeUqWQS
+7uuujtZjvGkeJSpw892MFAZbVwUF8ZygpIRikVr64k5gaqJxSLTAbgVALfojMgMOSlJUmVIKthvsqGvcBl2T6E3c33iwr6c
Z6iXKdB9ia1PrCsdTsEgcOrz+WoO+w6IMqitcVdLEgc6/zUatMavG+Pj3vAonQ7NMw7K+Fozx5P5OiG1/WowBiTGp60+MO5A
pUJBc8cghLFMa/SoA4WgzNPQAEM3WQFKvLNRoCLOa7KMUyo+lDWa7OG7LD/DvMsVH5beVUpLLHsJawwLV3KqplSq9wMSN2Yo
ePI9oBJl/MpI8yEF8ap/eeMYqLd9RUM9B7E363fnqJKjoZQQYvt/lFErZLY88Kt1Akd82qLmqKOrCr1tXN/L6/pe3a7vncW5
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
+eGAjjXCW7GN0YWCgPqvVaJYQ7gOyUsK3/vV6emRXE94UcjLZQSKlFAzDaBkWLvh9aB3i9CNFl5i2XJMldysLM/izkoAE1hP
N4yNtS5y//aHv/v8h39490/v/vndv777l3f//d1/etF99+fv/teLwbv/8O4f3v9p/f0/vv+T93/x/p/f/837f3r/d+///P1f
vfuP7/7x3V+/+8/iZy9ysz/8/dzP54P8g4eFYmmhXKku1paWV1YfrT3+Yv3Jlz/87cbTza3tnWdf7f7B13v7B4dHvzg+OX3+
y1998+s/fPfv3/3Zu//y7i9/+K8//J/GRRMm1NV19N1Nu9Pt9V8O4uHo1e3rN7959/fv/se7//buf7/7m2+/f/vixdkfn//R
//13/5LzTVlkhHhoX9KYBQcHGqvFASzUvG4MNoZBlGdleDGZfsbYLLDthGPEFTZi2AufdOIARQRjIMR3SjtRRiuxAeknyuJk
/0QFH5eDQYWN8QDmD4TxcJpZEKNuRBO/nBUUH6E4bUZ64K8eghSEb1XDqajVciMRVYEG9Xl8vzGgKgOGgmdDy2UsVYFSJq8L
v10QlaXFvJUyRFYNtKwbzxNtIB9DR4jg2cl+cYWUwm+ZGttkr2Q3hp+PjhQ2WAJwWUlBBV8tiOUVyz4PHyWQkMA0Fs+7EdrO
i+ebJ8Vq3ov2ftkZYoiIYGjFe8drNbp0SkphUuQsp/gSAP4BmhaVLVxaOuaEijfh1sQT/ikGNwxkBDE25ABJNmbj2c9aYTt6
FQ4ooIUSX1GIRO8yenTRLKPTPDx6OQpHXO6y3GjV+OFlI2rzQynvFmjIoPte8eOVlZV5GA2DtaVambGD9iolTdQlNcsFirUm
0E61/1osJ2PtLI5xx7i8vITiJpAPuZJw48/iIZ+/oeaGdm7zj+fJEhX2mDLy7gdaEylL00Zb2hLplXce5dgFGUSXJXXvXbPX
hbGIaYHJKNKBNbRxFcZftqNONFyvlsvz+fGmRBFMnAhzPnyvzQ4waik/RWsVtV5L4ui+2uJlQRWpeEU68ZVXoqpLWJYNoaQw
TFqPW0CnbdQ0ZQdyFIYDvdnAxxgAX+vEuMPWACbdOnDWNL4l5zkn2qLyqsPWFN4l9cQqBPvU4fPuIMRhhakCwEbdIR0765vS
iN4jk/CfAc8oE5hh7ybsygjMKgWRed5ALSDafbn9NIq3225g7HS/3kUdRkmaP/SG0eUb9W22l1y31w3dgFWiUstwwUuLZGWH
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

function Install-UhttpdViaPcRelay {
    Write-Host "  [+] ODU lacks uhttpd; trying official OpenWrt 21.02.7 aarch64_generic feed via this PC..."
    $baseUrl = "https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/base"
    try {
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12 -bor [System.Net.SecurityProtocolType]::Tls11 -bor [System.Net.SecurityProtocolType]::Tls
        $wc = New-Object System.Net.WebClient
        $wc.Headers.Add("User-Agent", "AOD4101ZY-Installer/1.0")
        $pkgIndex = $wc.DownloadString("$baseUrl/Packages")
    } catch {
        Write-Host "      [!] PC cannot reach downloads.openwrt.org; watchdog will auto-install uhttpd once SIM WAN connects."
        return
    }
    $pkgMeta = @{}
    foreach ($blk in ($pkgIndex -split '(?:\r?\n){2,}')) {
        $mName = [regex]::Match($blk, '(?m)^Package:\s*(\S+)')
        $mFile = [regex]::Match($blk, '(?m)^Filename:\s*(\S+)')
        $mSha  = [regex]::Match($blk, '(?m)^SHA256sum:\s*([0-9a-fA-F]{64})')
        if ($mName.Success -and $mFile.Success -and $mSha.Success) {
            $pkgMeta[$mName.Groups[1].Value] = @{ File = $mFile.Groups[1].Value; Sha = $mSha.Groups[1].Value.ToLowerInvariant() }
        }
    }
    $wanted = @("uhttpd", "uhttpd-mod-ubus", "uhttpd-mod-lua", "libustream-openssl20201210", "libubox20210516", "libjson-c5", "libblobmsg-json20210516", "libjson-script20210516", "libubus20210630")
    $installedRes = Invoke-OduSsh "opkg list-installed 2>/dev/null | cut -d' ' -f1" -TimeoutSec 15 -Retries 1
    $installedSet = @{}
    foreach ($ln in ($installedRes.Stdout -split "`r?`n")) {
        $n = $ln.Trim()
        if ($n) { $installedSet[$n] = $true }
    }
    $toInstall = @()
    foreach ($p in $wanted) {
        if (-not $installedSet.ContainsKey($p) -and $pkgMeta.ContainsKey($p)) { $toInstall += $p }
    }
    if ($toInstall.Count -eq 0) { return }
    [void](Invoke-OduSsh "rm -rf /tmp/.odu_ipks && mkdir -p /tmp/.odu_ipks" -TimeoutSec 10 -Retries 1)
    foreach ($p in $toInstall) {
        $meta = $pkgMeta[$p]
        $rawIpk = $wc.DownloadData("$baseUrl/$($meta.File)")
        $sha = (([System.Security.Cryptography.SHA256]::Create()).ComputeHash($rawIpk) | ForEach-Object { $_.ToString("x2") }) -join ""
        if ($sha -ne $meta.Sha) { throw "SHA-256 mismatch downloading $($meta.File)" }
        $fname = Split-Path $meta.File -Leaf
        $upIpk = Invoke-OduSsh "cat > '/tmp/.odu_ipks/$fname'" -StdinBytes $rawIpk -TimeoutSec 30 -Retries 1
        if ($upIpk.Code -ne 0) { throw "Failed uploading $fname to ODU" }
    }
    $instCmd = "grep -q 'arch aarch64_generic' /etc/opkg.conf 2>/dev/null || echo 'arch aarch64_generic 15' >> /etc/opkg.conf; opkg install /tmp/.odu_ipks/*.ipk >/tmp/.odu_opkg.log 2>&1 || opkg install --nodeps /tmp/.odu_ipks/*.ipk >>/tmp/.odu_opkg.log 2>&1 || true; rm -rf /tmp/.odu_ipks; [ -x /usr/sbin/uhttpd ] && echo UHTTPD_INSTALLED || cat /tmp/.odu_opkg.log"
    $instRes = Invoke-OduSsh $instCmd -TimeoutSec 45 -Retries 1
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

    if ($det["HAS_UHTTPD"] -ne "1") {
        try {
            Install-UhttpdViaPcRelay
        } catch {
            Write-Host "      [!] PC uhttpd relay skipped: $($_.Exception.Message)"
        }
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
    [ ! -f /www/cgi-bin/luci ] && NEED_OPKG="$NEED_OPKG luci"
    command -v sqlite3 >/dev/null 2>&1 || NEED_OPKG="$NEED_OPKG sqlite3-cli"
    command -v lua >/dev/null 2>&1 || NEED_OPKG="$NEED_OPKG lua"
    lua -e 'require("nixio")' 2>/dev/null || NEED_OPKG="$NEED_OPKG luci-lib-nixio"
    lua -e 'require("socket"); require("socket.unix")' 2>/dev/null || NEED_OPKG="$NEED_OPKG luasocket"
    lua -e 'require("ubus")' 2>/dev/null || NEED_OPKG="$NEED_OPKG libubus-lua"

    if [ -n "$NEED_OPKG" ] && command -v opkg >/dev/null 2>&1; then
        if [ "$WAN_UP" = "1" ] && nslookup downloads.openwrt.org >/dev/null 2>&1; then
            if [ -f /etc/opkg.conf ] && ! grep -q 'arch aarch64_generic' /etc/opkg.conf 2>/dev/null; then
                echo 'arch aarch64_generic 15' >> /etc/opkg.conf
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
                opkg install "$pkg" >/dev/null 2>&1 || true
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

    $smsHttp = Invoke-HttpProbe "/api/sms/status" $false
    $uhttpdUp = ($verRes.Stdout -match 'UHTTPD_RUNNING=1')
    $atSockUp = ($verRes.Stdout -match 'AT_SOCK=1')
    $smsdUp = ($verRes.Stdout -match 'SMSD_RUNNING=[1-9]')
    $cgiOk = ($verRes.Stdout -match 'CGI_AUTH=1') -or ($smsHttp.Code -eq 401)
    $smsOk = (-not $atSockUp) -or ($smsdUp -and $cgiOk)
    $vendorSafe = ($verRes.Stdout -match 'CM_EXEC=1') -and ($verRes.Stdout -match 'ZTR69_EXEC=1') -and ($verRes.Stdout -match 'HACHI_EXEC=1')

    Write-Host ""
    if ($vendorSafe -and $smsOk) {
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
        Write-Host "[ERROR] Verification failed (vendorSafe=$vendorSafe, smsdUp=$smsdUp, cgiOk=$cgiOk, uhttpdUp=$uhttpdUp)." -ForegroundColor Red
        return 1
    }
}

$rc = Invoke-StandaloneMain
if (-not $Yes -and -not $Help) {
    Write-Host ""
    [void](Read-Host "Press Enter to exit")
}
exit $rc
