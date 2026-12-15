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
$PayloadSha256 = "7a69d671018c58bfec0dc02b1697d0efa944f3681133d15c2e9a91d8a0b23d79"
$Md5CheckCmd = @'
[ "$(md5sum '/usr/bin/universal_cpe_unlock.sh' | awk '{print $1}')" = "c9fc820e0dfa77630b5207969e927854" ] && [ "$(md5sum '/usr/bin/set_led.sh' | awk '{print $1}')" = "da575166fb04930199fefd5b70fbde0b" ] && [ "$(md5sum '/usr/bin/odu_watchdog.sh' | awk '{print $1}')" = "487d5b57329a0d7ef689ed00498ff6f3" ] && [ "$(md5sum '/usr/bin/verify_odu.sh' | awk '{print $1}')" = "be3c52daab579d700fbd8f0c07f4b0db" ] && [ "$(md5sum '/usr/bin/web_ports_setup.sh' | awk '{print $1}')" = "b3d4e0496bab92c3acdfe9b812080b4f" ] && [ "$(md5sum '/usr/bin/signal' | awk '{print $1}')" = "b777fd1651a915c12d7c34011e22f22d" ] && [ "$(md5sum '/etc/init.d/universal-cpe' | awk '{print $1}')" = "78f2c5008746a2ae0579373b351c2bca" ] && [ "$(md5sum '/lib/netifd/proto/464xlat.sh' | awk '{print $1}')" = "dd69d9d5d4391229bc3e596217c7f04e" ] && [ "$(md5sum '/usr/bin/clat_hotplug.sh' | awk '{print $1}')" = "1f384866d2cbe3cc8803a0872b1d515e" ] && [ "$(md5sum '/usr/bin/modem_reconnect.sh' | awk '{print $1}')" = "e4726324aa1834b48b7ddd33f6aeecf3" ] && [ "$(md5sum '/usr/bin/update_cellular_status.sh' | awk '{print $1}')" = "7af61a3759cfd3780a1d49e7a597f7cf" ] && [ "$(md5sum '/usr/bin/mstc_switch_inspect.sh' | awk '{print $1}')" = "8e146d42a9f5e960309aa972c66ca0a2" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/18_cpu.js' | awk '{print $1}')" = "bf7fa10d8d5b36bca7fe0893d0b86944" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/27_temperature.js' | awk '{print $1}')" = "dc7a55883c668f09206a636e7da259aa" ] && [ "$(md5sum '/www/luci-static/resources/view/status/include/35_cellular.js' | awk '{print $1}')" = "9cb82886f085f0737fa0c7fc240a7315" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/bandmanager.js' | awk '{print $1}')" = "81dbe309b1f39dd24ad936fab4aad73c" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/celllock.js' | awk '{print $1}')" = "dac0f8b4d896d43fe56f68f9e452d061" ] && [ "$(md5sum '/www/luci-static/resources/view/modem/sms.js' | awk '{print $1}')" = "47e72bc0d6712f626393932f6b0891a1" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-bandmanager.json' | awk '{print $1}')" = "80c850138eb9061a61fa9bef2398112a" ] && [ "$(md5sum '/usr/share/rpcd/acl.d/luci-app-odu-sms.json' | awk '{print $1}')" = "264baf3979c23a583dde02fc79607f66" ] && [ "$(md5sum '/usr/share/luci/menu.d/luci-mod-modem.json' | awk '{print $1}')" = "c382a0a119ac8bfbf70ecc169fd7c2fc" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/pdu.lua' | awk '{print $1}')" = "8e8cd19c3935e08ca6e62d758990ce75" ] && [ "$(md5sum '/usr/lib/lua/odu_sms/db.lua' | awk '{print $1}')" = "c5dd86a5396c838f3dcaed337222eb2b" ] && [ "$(md5sum '/usr/bin/odu-smsd' | awk '{print $1}')" = "9174eed2b87815da2427cc179199e90e" ] && [ "$(md5sum '/etc/init.d/odu-smsd' | awk '{print $1}')" = "c513a2cc38fe1651d7784063fb8c45c6" ] && [ "$(md5sum '/www/cgi-bin/api' | awk '{print $1}')" = "2899a0ebf7536aa1ef63022694ba7cd4" ]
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
3v39u3989w/v/ue7f/ei++4v3v2fF4N3/+bd37z/D/X3f/v+37//T+///v1fvv+793/1/i/e/5d3//bd3777r+/+LPjFi9zs
D38998v5MP/gYaFYWihXqou1peWV1Udrj79Yf/LlD/9t4+nm1vbOs692/+jrvf2Dw6NfHZ+cPv/1b7757R+/+9fv/uO7P3/3
n3/47z/8c+OiCRPq6jr+7qbd6fb6LwfJcPTq9vWb373763f/693/ePdP7/7y2+/fvnhx9qfnf/J//9U/5FxTFhEhHtqXNmbB
wYHGKnEACzWvG4ONYRjnWRleTKef0TYLbDthGXFFjQT2wiedJEQRQRsI8S+pnSijldiA9BPl4GT/RAYfF4NBhbXxAOYPhPGw
mlkIRt2YJn45Kyg+QrHajPTAbz0EKQifyoZTUaPlWiKqAg2q8/h+Y0BVhgwFz4aWy1iqAqV0Xhd+uhBUlhbzRsoQUTXQsmo8
T7SBuA0dEYTPTvaLK6QUfsvU2CZ7JbMxfH90JLHBEoDLigcVfLQQLK8Y9nl4K4WEAKaweN6N0XY+eL55UqzmnWjvl50hhogI
h0a8d7yWo0unpBQmRcxyii8B4B+gaVHZwKWlYk7IeBN2TTzhn2Jww1BEEGNDDpBkEzae/awVteNX0YACWkjxFYVI9C6jWxfN
MjrNw62Xo2jE5S7LjVaNb1424jbfFPJugYYMuu8V315ZWZmH0dBYG6qVGTNor1TSxF1Ss1ygWKsD7VT7r4PldKydxTHuGJeX
l1BcB/IhVxJu/Fky5PM31NzQzm3+8TxZosIeU0Te/UBrImlp2mgLWyK18s6jHLsgguiypO48a/a6MBYJLTAZRTqwhjauouTL
dtyJh+vVcnk+P96UKIaJE2POh++V2QFGLeW7aK0i12tBHN1XW7wsyCIVp0gnuXJKVFUJw7IhEhSGSetxC2i1jZom7UCOomig
Nht4GwPgK50Yd9gawKSfFpw1hW/Jus+Jtqi87LA1iXdJ3jEKwT51+Lw7iHBYYaoAsFF3SMfO6kdpRM+RSbj3gGeUCcywdxN1
RQRmmYJI32+gFhDtvux+GiXbbTswtt+vd1GFURLmD71hfPlGvpvtJdftdSM7YFVQqWW44PkiWZmhsGAVjlbK9gwbG/OZO+ip
CEQ7+eiGlKrmnF9NY2WYwhgezyk0LMSZOdmIWx1kIt1kwc/sWm2zQ8SZsg8iyz7bRCgdrNy0EqKndhQt0mUgdFRxXUSDAFZl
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
/9x/7j8//+f/AbqrwdQAIAMA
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
