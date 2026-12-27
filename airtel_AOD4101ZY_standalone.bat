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
$PayloadSha256 = "02a2d39f04aa0a21e2ce085de0f58261b51ca414685e1b9a252b0247c12080d4"
$Md5CheckCmd = @'
[ "$(md5sum '/usr/bin/universal_cpe_unlock.sh' | awk '{print $1}')" = "4c5b158e8178d38f13aabe0aff94d06a" ] && [ "$(md5sum '/usr/bin/set_led.sh' | awk '{print $1}')" = "da575166fb04930199fefd5b70fbde0b" ] && [ "$(md5sum '/usr/bin/odu_watchdog.sh' | awk '{print $1}')" = "f32a6e1c6769c5326a8c095750ebbdf1" ] && [ "$(md5sum '/usr/bin/verify_odu.sh' | awk '{print $1}')" = "be3c52daab579d700fbd8f0c07f4b0db" ] && [ "$(md5sum '/usr/bin/web_ports_setup.sh' | awk '{print $1}')" = "2df510e0128c183eaee517383e7657b4" ] && [ "$(md5sum '/usr/bin/signal' | awk '{print $1}')" = "b777fd1651a915c12d7c34011e22f22d" ] && [ "$(md5sum '/etc/init.d/universal-cpe' | awk '{print $1}')" = "78f2c5008746a2ae0579373b351c2bca" ] && [ "$(md5sum '/lib/netifd/proto/464xlat.sh' | awk '{print $1}')" = "dd69d9d5d4391229bc3e596217c7f04e" ] && [ "$(md5sum '/usr/bin/clat_hotplug.sh' | awk '{print $1}')" = "cc74eb038319bc983a000063da3ad96a" ] && [ "$(md5sum '/usr/bin/modem_reconnect.sh' | awk '{print $1}')" = "212576991f0b43a050a0fe0cc6775932" ] && [ "$(md5sum '/usr/bin/update_cellular_status.sh' | awk '{print $1}')" = "7af61a3759cfd3780a1d49e7a597f7cf" ] && [ "$(md5sum '/usr/bin/mstc_switch_inspect.sh' | awk '{print $1}')" = "8e146d42a9f5e960309aa972c66ca0a2" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/18_cpu.js' | awk '{print $1}')" = "bf7fa10d8d5b36bca7fe0893d0b86944" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/27_temperature.js' | awk '{print $1}')" = "dc7a55883c668f09206a636e7da259aa" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/35_cellular.js' | awk '{print $1}')" = "9cb82886f085f0737fa0c7fc240a7315" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/bandmanager.js' | awk '{print $1}')" = "81dbe309b1f39dd24ad936fab4aad73c" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/celllock.js' | awk '{print $1}')" = "dac0f8b4d896d43fe56f68f9e452d061" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/sms.js' | awk '{print $1}')" = "47e72bc0d6712f626393932f6b0891a1" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-bandmanager.json' | awk '{print $1}')" = "80c850138eb9061a61fa9bef2398112a" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-odu-sms.json' | awk '{print $1}')" = "264baf3979c23a583dde02fc79607f66" ] && [ "$(md5sum '/usr/share/luci/menu.d/luci-mod-modem.json' | awk '{print $1}')" = "c382a0a119ac8bfbf70ecc169fd7c2fc" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/pdu.lua' | awk '{print $1}')" = "8e8cd19c3935e08ca6e62d758990ce75" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/db.lua' | awk '{print $1}')" = "c5dd86a5396c838f3dcaed337222eb2b" ] && [ "$(md5sum '/usr/bin/odu-smsd' | awk '{print $1}')" = "9174eed2b87815da2427cc179199e90e" ] && [ "$(md5sum '/etc/init.d/odu-smsd' | awk '{print $1}')" = "c513a2cc38fe1651d7784063fb8c45c6" ] && [ "$(md5sum '/www/cgi-bin/api' | awk '{print $1}')" = "2899a0ebf7536aa1ef63022694ba7cd4" ]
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
Ly9zUzCCLbuNS5kOAxJvwX3A9jDoPILBh6Wop6KIFmZkp1GeQZDuUkYm5pD9bo+1w8uw2+Ih2uQs2VCmIPBE4ZdCu8gwm4vt
5o3zOnX23Vk787v6jQKG2l9FunDnaX8+dhuuz8Jw2gVk16wOreAJkL6zof8YXCVu2pfkl2LjxcFUuKnDIUSN1nXMScVnYf3u
vSG2uw8C6ILYpfOPadA6pU/WUPuhVNMFhSFBoVdK1VxQuvSz++vKFLKbiLUUKe4NiU3WQrJf2VQYwHvc88+zsPlnwv5HiyV6
e1+QO33c26trkJrUJQim+bzWGN3jLOet0PQzWQmMzuo5sIw4plTB3d1P3HiIT+EjrjwetH4NFqz77LZvRygz8dY5Zv5DrnB2
R05csYjlt6IYhJu3axftEO7w3+LNoNFfw3+eiEu4WnYXNndlE+mCiUhfvcx2/7RSQBfTWvkM4KrrglhZPcOljPSsG+22OFaZ
b0TwrPLo2eIjdIldEN3Ko+7io26t/Ki7sqo0+veFmUbLRgadbgNT/89Yq6lTniTIau+7Qr+FZB+BLaOji3k11+9GTjad6PMv
1l2n4C5n00S5CBWECsA4cVceprJRha6+RGc7T1SRLCXWcTikMDo4lQgECTx05cnIlFZhsqNf96YOHV3HU7wCwTkbI1BPqXcc
g3863ryABwEFGBpoD0I8bcVcXVrW9vSCUyDmKiazEFNKQKsefflOJ4lQWmApR00mPTp4jaPfhix3+4IrA8YT4cagddMYhAsq
b9VBD10vcDaP4jCm+SVnNYr9MAfIK/1ZRUSx9vaPON3UVTgIn4hnSwvPVum7X4pudRXnTANDNJgkXRhhiRLNHW69FFcKgYto
0MGLfGn+XlcCySQMo6SDmukXVOdM0VG3OmLA/DN2iWEV6L22gBmP1wARYOce7YiLqI0Z4BrnMRIUMIYdzCyY/8gG2mpeI9sU
0CPSHMXea+sWn1PQgnsaIPc8yhXaaIjMOVSiFZkMHHUyPI08jr48ZksrpuTaZiFKHicKe+qbsAm6b5ij3ONgSCmpI7a0pilG
mwfxq3AQAeCWMLae4tsRPAzj/HiZajr5SWStlUo3NH0VGmSjDbJzEc9147VmiAnBneXXKL4+Zel1VBKT1150lTQV88orNTx6
AWCPUUqhs/D9xslCBEtGPAyaeXvRSVcw4VlTl9gBWmFHLQEDqlJVYlwhWsAx+Se8KFlrm9wXmDVoZmw1UkHWTC786phx7Er+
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
