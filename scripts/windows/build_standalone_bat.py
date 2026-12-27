#!/usr/bin/env python3
"""Generate standalone zero-dependency Windows installer (`airtel_AOD4101ZY_standalone.bat`).

Embeds all verified device scripts, LuCI views, RPCD/menu JSONs, 464XLAT helper,
SMS Gateway files, and backup/switch-inspection helpers as a single gzipped POSIX tar
(with LF normalization and exact permissions) inside a self-contained Batch + PowerShell script.
"""

from __future__ import annotations

import base64
import gzip
import hashlib
import io
import pathlib
import tarfile
import textwrap
from typing import Dict, List, Tuple

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT_BAT = REPO_ROOT / "airtel_AOD4101ZY_standalone.bat"

# Complete target device manifest (repository source -> device path -> octal mode)
PAYLOAD_MANIFEST: List[Tuple[str, str, str]] = [
    ("scripts/device/core/universal_cpe_unlock.sh", "usr/bin/universal_cpe_unlock.sh", "0755"),
    ("scripts/device/core/set_led.sh", "usr/bin/set_led.sh", "0755"),
    ("scripts/device/core/odu_watchdog.sh", "usr/bin/odu_watchdog.sh", "0755"),
    ("scripts/device/core/verify_odu.sh", "usr/bin/verify_odu.sh", "0755"),
    ("scripts/device/core/web_ports_setup.sh", "usr/bin/web_ports_setup.sh", "0755"),
    ("scripts/device/core/signal", "usr/bin/signal", "0755"),
    ("scripts/device/core/universal-cpe", "etc/init.d/universal-cpe", "0755"),
    ("scripts/device/network/464xlat.sh", "lib/netifd/proto/464xlat.sh", "0755"),
    ("scripts/device/network/clat_hotplug.sh", "usr/bin/clat_hotplug.sh", "0755"),
    ("scripts/device/network/modem_reconnect.sh", "usr/bin/modem_reconnect.sh", "0755"),
    ("scripts/device/network/update_cellular_status.sh", "usr/bin/update_cellular_status.sh", "0755"),
    ("scripts/device/network/mstc_switch_inspect.sh", "usr/bin/mstc_switch_inspect.sh", "0755"),
    ("scripts/device/luci/18_cpu.js", "www/luci-static/resources/view/status/include/18_cpu.js", "0644"),
    ("scripts/device/luci/27_temperature.js", "www/luci-static/resources/view/status/include/27_temperature.js", "0644"),
    ("scripts/device/luci/35_cellular.js", "www/luci-static/resources/view/status/include/35_cellular.js", "0644"),
    ("scripts/device/luci/bandmanager.js", "www/luci-static/resources/view/modem/bandmanager.js", "0644"),
    ("scripts/device/luci/celllock.js", "www/luci-static/resources/view/modem/celllock.js", "0644"),
    ("scripts/device/luci/sms.js", "www/luci-static/resources/view/modem/sms.js", "0644"),
    ("scripts/device/luci/luci-app-bandmanager.json", "usr/share/rpcd/acl.d/luci-app-bandmanager.json", "0644"),
    ("scripts/device/luci/luci-app-odu-sms.json", "usr/share/rpcd/acl.d/luci-app-odu-sms.json", "0644"),
    ("scripts/device/luci/luci-mod-modem.json", "usr/share/luci/menu.d/luci-mod-modem.json", "0644"),
    ("scripts/device/sms_gateway/pdu.lua", "usr/lib/lua/odu_sms/pdu.lua", "0644"),
    ("scripts/device/sms_gateway/db.lua", "usr/lib/lua/odu_sms/db.lua", "0644"),
    ("scripts/device/sms_gateway/odu-smsd", "usr/bin/odu-smsd", "0755"),
    ("scripts/device/sms_gateway/odu-smsd.init", "etc/init.d/odu-smsd", "0755"),
    ("scripts/device/sms_gateway/api.lua", "www/cgi-bin/api", "0755"),
]

BAT_TEMPLATE = r"""@echo off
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
$PayloadSha256 = "__PAYLOAD_SHA256__"
$Md5CheckCmd = @'
__MD5_CHECK_CMD__
'@

$BackupScriptSh = @'
__BACKUP_SCRIPT_SH__
'@

$SwitchInspectSh = @'
__SWITCH_INSPECT_SH__
'@

$PayloadTarGzB64 = @'
__PAYLOAD_B64__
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
"""


def build_payload_tgz() -> Tuple[bytes, Dict[str, str]]:
    buf = io.BytesIO()
    md5s: Dict[str, str] = {}
    with gzip.GzipFile(fileobj=buf, mode="wb", mtime=1700000000) as gz:
        with tarfile.open(fileobj=gz, mode="w") as tf:
            for rel_src, rel_dst, mode_str in PAYLOAD_MANIFEST:
                src_path = REPO_ROOT / rel_src
                data = src_path.read_bytes().replace(b"\r\n", b"\n")
                md5s["/" + rel_dst] = hashlib.md5(data).hexdigest()
                ti = tarfile.TarInfo(name=rel_dst)
                ti.size = len(data)
                ti.mode = int(mode_str, 8)
                ti.uid = 0
                ti.gid = 0
                ti.uname = "root"
                ti.gname = "root"
                ti.mtime = 1700000000
                tf.addfile(ti, io.BytesIO(data))
    return buf.getvalue(), md5s


def render_standalone_bat() -> str:
    tgz_bytes, md5s = build_payload_tgz()
    tgz_sha256 = hashlib.sha256(tgz_bytes).hexdigest()
    b64_wrapped = "\n".join(textwrap.wrap(base64.b64encode(tgz_bytes).decode("ascii"), width=96))

    backup_sh = (REPO_ROOT / "scripts" / "recovery" / "backup_odu.sh").read_text(encoding="utf-8").replace("\r\n", "\n")
    switch_sh = (REPO_ROOT / "scripts" / "device" / "network" / "mstc_switch_inspect.sh").read_text(encoding="utf-8").replace("\r\n", "\n")

    md5_check_str = " && ".join(
        f'[ "$(md5sum \'{dst}\' | awk \'{{print $1}}\')" = "{h}" ]'
        for dst, h in md5s.items()
    )

    out = (
        BAT_TEMPLATE
        .replace("__PAYLOAD_SHA256__", tgz_sha256)
        .replace("__MD5_CHECK_CMD__", md5_check_str)
        .replace("__BACKUP_SCRIPT_SH__", backup_sh.rstrip())
        .replace("__SWITCH_INSPECT_SH__", switch_sh.rstrip())
        .replace("__PAYLOAD_B64__", b64_wrapped)
    )
    return out.replace("\r\n", "\n").replace("\n", "\r\n")


def main() -> int:
    bat_text = render_standalone_bat()
    OUT_BAT.write_bytes(bat_text.encode("utf-8"))
    print(f"Generated {OUT_BAT} ({len(bat_text)} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
