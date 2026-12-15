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
$PayloadSha256 = "f60d58de25966dc2083ddfb97140fd4cdac6b3c2f0fb16efb5315637c0841605"
$Md5CheckCmd = @'
[ "$(md5sum '/usr/bin/universal_cpe_unlock.sh' | awk '{print $1}')" = "c9fc820e0dfa77630b5207969e927854" ] && [ "$(md5sum '/usr/bin/set_led.sh' | awk '{print $1}')" = "da575166fb04930199fefd5b70fbde0b" ] && [ "$(md5sum '/usr/bin/odu_watchdog.sh' | awk '{print $1}')" = "74d32e30b0bff43812e536a511c8ac44" ] && [ "$(md5sum '/usr/bin/verify_odu.sh' | awk '{print $1}')" = "be3c52daab579d700fbd8f0c07f4b0db" ] && [ "$(md5sum '/usr/bin/web_ports_setup.sh' | awk '{print $1}')" = "b3d4e0496bab92c3acdfe9b812080b4f" ] && [ "$(md5sum '/usr/bin/signal' | awk '{print $1}')" = "b777fd1651a915c12d7c34011e22f22d" ] && [ "$(md5sum '/etc/init.d/universal-cpe' | awk '{print $1}')" = "78f2c5008746a2ae0579373b351c2bca" ] && [ "$(md5sum '/lib/netifd/proto/464xlat.sh' | awk '{print $1}')" = "dd69d9d5d4391229bc3e596217c7f04e" ] && [ "$(md5sum '/usr/bin/clat_hotplug.sh' | awk '{print $1}')" = "1f384866d2cbe3cc8803a0872b1d515e" ] && [ "$(md5sum '/usr/bin/modem_reconnect.sh' | awk '{print $1}')" = "e4726324aa1834b48b7ddd33f6aeecf3" ] && [ "$(md5sum '/usr/bin/update_cellular_status.sh' | awk '{print $1}')" = "7af61a3759cfd3780a1d49e7a597f7cf" ] && [ "$(md5sum '/usr/bin/mstc_switch_inspect.sh' | awk '{print $1}')" = "8e146d42a9f5e960309aa972c66ca0a2" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/18_cpu.js' | awk '{print $1}')" = "bf7fa10d8d5b36bca7fe0893d0b86944" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/27_temperature.js' | awk '{print $1}')" = "dc7a55883c668f09206a636e7da259aa" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/35_cellular.js' | awk '{print $1}')" = "9cb82886f085f0737fa0c7fc240a7315" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/bandmanager.js' | awk '{print $1}')" = "81dbe309b1f39dd24ad936fab4aad73c" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/celllock.js' | awk '{print $1}')" = "dac0f8b4d896d43fe56f68f9e452d061" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/sms.js' | awk '{print $1}')" = "47e72bc0d6712f626393932f6b0891a1" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-bandmanager.json' | awk '{print $1}')" = "80c850138eb9061a61fa9bef2398112a" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-odu-sms.json' | awk '{print $1}')" = "264baf3979c23a583dde02fc79607f66" ] && [ "$(md5sum '/usr/share/luci/menu.d/luci-mod-modem.json' | awk '{print $1}')" = "c382a0a119ac8bfbf70ecc169fd7c2fc" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/pdu.lua' | awk '{print $1}')" = "8e8cd19c3935e08ca6e62d758990ce75" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/db.lua' | awk '{print $1}')" = "c5dd86a5396c838f3dcaed337222eb2b" ] && [ "$(md5sum '/usr/bin/odu-smsd' | awk '{print $1}')" = "9174eed2b87815da2427cc179199e90e" ] && [ "$(md5sum '/etc/init.d/odu-smsd' | awk '{print $1}')" = "c513a2cc38fe1651d7784063fb8c45c6" ] && [ "$(md5sum '/www/cgi-bin/api' | awk '{print $1}')" = "2899a0ebf7536aa1ef63022694ba7cd4" ]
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
    echo "[+] Checking WAN connectivity after SIM activation before configuring LuCI/uhttpd..."
    WAN_UP=0
    for _w in 1 2 3 4 5; do
        if ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 || ping -6 -c 1 -W 2 2606:4700:4700::1111 >/dev/null 2>&1; then
            WAN_UP=1
            break
        fi
        sleep 3
    done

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
src/gz openwrt_base https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_cortex-a55/base
src/gz openwrt_luci https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_cortex-a55/luci
src/gz openwrt_packages https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_cortex-a55/packages
FEEDEOF
            fi
            opkg update >/dev/null 2>&1 || true
            for pkg in $NEED_OPKG; do
                opkg install "$pkg" >/dev/null 2>&1 || true
            done
        else
            echo "[!] INFO: Cellular/WAN feed offline; skipped opkg install for:$NEED_OPKG"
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
            Write-Host " Stock WebUI  : http://$Ip/ (uhttpd offline; re-run once SIM internet is active for LuCI)"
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
