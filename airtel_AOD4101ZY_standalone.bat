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
$PayloadSha256 = "f1dfc3cebe44fc2ae9b2b66a6cb5e5d659e13dc9542d375a887c418b4b7d4d13"
$Md5CheckCmd = @'
[ "$(md5sum '/usr/bin/universal_cpe_unlock.sh' | awk '{print $1}')" = "e00fabbc79954db26f7e79c0f2304d8a" ] && [ "$(md5sum '/usr/bin/set_led.sh' | awk '{print $1}')" = "da575166fb04930199fefd5b70fbde0b" ] && [ "$(md5sum '/usr/bin/odu_watchdog.sh' | awk '{print $1}')" = "5bb05e232831ce9e3b66ce8f21edccf0" ] && [ "$(md5sum '/usr/bin/verify_odu.sh' | awk '{print $1}')" = "be3c52daab579d700fbd8f0c07f4b0db" ] && [ "$(md5sum '/usr/bin/web_ports_setup.sh' | awk '{print $1}')" = "2df510e0128c183eaee517383e7657b4" ] && [ "$(md5sum '/usr/bin/signal' | awk '{print $1}')" = "b777fd1651a915c12d7c34011e22f22d" ] && [ "$(md5sum '/etc/init.d/universal-cpe' | awk '{print $1}')" = "78f2c5008746a2ae0579373b351c2bca" ] && [ "$(md5sum '/lib/netifd/proto/464xlat.sh' | awk '{print $1}')" = "dd69d9d5d4391229bc3e596217c7f04e" ] && [ "$(md5sum '/usr/bin/clat_hotplug.sh' | awk '{print $1}')" = "1f384866d2cbe3cc8803a0872b1d515e" ] && [ "$(md5sum '/usr/bin/modem_reconnect.sh' | awk '{print $1}')" = "212576991f0b43a050a0fe0cc6775932" ] && [ "$(md5sum '/usr/bin/update_cellular_status.sh' | awk '{print $1}')" = "7af61a3759cfd3780a1d49e7a597f7cf" ] && [ "$(md5sum '/usr/bin/mstc_switch_inspect.sh' | awk '{print $1}')" = "8e146d42a9f5e960309aa972c66ca0a2" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/18_cpu.js' | awk '{print $1}')" = "bf7fa10d8d5b36bca7fe0893d0b86944" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/27_temperature.js' | awk '{print $1}')" = "dc7a55883c668f09206a636e7da259aa" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/35_cellular.js' | awk '{print $1}')" = "9cb82886f085f0737fa0c7fc240a7315" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/bandmanager.js' | awk '{print $1}')" = "81dbe309b1f39dd24ad936fab4aad73c" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/celllock.js' | awk '{print $1}')" = "dac0f8b4d896d43fe56f68f9e452d061" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/sms.js' | awk '{print $1}')" = "47e72bc0d6712f626393932f6b0891a1" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-bandmanager.json' | awk '{print $1}')" = "80c850138eb9061a61fa9bef2398112a" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-odu-sms.json' | awk '{print $1}')" = "264baf3979c23a583dde02fc79607f66" ] && [ "$(md5sum '/usr/share/luci/menu.d/luci-mod-modem.json' | awk '{print $1}')" = "c382a0a119ac8bfbf70ecc169fd7c2fc" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/pdu.lua' | awk '{print $1}')" = "8e8cd19c3935e08ca6e62d758990ce75" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/db.lua' | awk '{print $1}')" = "c5dd86a5396c838f3dcaed337222eb2b" ] && [ "$(md5sum '/usr/bin/odu-smsd' | awk '{print $1}')" = "9174eed2b87815da2427cc179199e90e" ] && [ "$(md5sum '/etc/init.d/odu-smsd' | awk '{print $1}')" = "c513a2cc38fe1651d7784063fb8c45c6" ] && [ "$(md5sum '/www/cgi-bin/api' | awk '{print $1}')" = "2899a0ebf7536aa1ef63022694ba7cd4" ]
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
