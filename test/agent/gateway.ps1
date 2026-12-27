# The agent on a test phone against a real gateway. The gateway is the original Rust one,
# built in WSL (-GatewayDir); the phone reaches it through adb reverse (TLS/TCP only).
param([Parameter(Mandatory)][string]$Serial, [string]$Distro = 'Debian',
      [string]$GatewayDir = '~/tigragent-oracle', [int]$QuicPort = 47443, [int]$HttpPort = 47480)
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$work = Join-Path $root 'work'
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
$remote = '/data/local/tmp/tigragent'
$id = 'tigrtest'
$secret = [guid]::NewGuid().ToString('N')
$script:failed = 0
function Test-That($name, $ok, $detail = '') {
    if ($ok) { "ok   $name" } else { "FAIL $name $detail"; $script:failed++ }
}

& $adb -s $Serial shell "pkill -f '$remote/agent'; rm -rf $remote/state $remote/files; mkdir -p $remote" | Out-Null
& $adb -s $Serial push "$work\libdaomai_agent.so" "$remote/agent" | Out-Null
& $adb -s $Serial shell "chmod 755 $remote/agent"
$run = "mkdir -p /tmp/tigr-gateway-test && cd $GatewayDir && DAOMAI_DATA_DIR=/tmp/tigr-gateway-test DAOMAI_TLS_DIR=/tmp/tigr-gateway-test DAOMAI_TOKEN=$secret DAOMAI_PASSWORD=$secret DAOMAI_HTTP=127.0.0.1:$HttpPort exec ./target/release/daomai-gateway --quic-port $QuicPort"
$gateway = Start-Process wsl -ArgumentList "-d $Distro -e bash -lc `"$run`"" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$work\gateway.log" -RedirectStandardError "$work\gateway.err"
$agent = $null
try {
    $api = "http://127.0.0.1:$HttpPort/api"
    # the login answers 204 with a Secure cookie, which is not sent back over http by itself
    $cookie = ''
    for ($i = 0; $i -lt 60 -and -not $cookie; $i++) {
        Start-Sleep -Milliseconds 500
        try {
            $login = Invoke-WebRequest "$api/login" -Method Post -UseBasicParsing -ContentType 'application/json' -Body (@{ password = $secret } | ConvertTo-Json)
            $cookie = ($login.Headers['Set-Cookie'] -split ';')[0]
        } catch { }
    }
    if (-not $cookie) { throw 'the gateway did not start, see work\gateway.log' }
    $web = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    $name, $value = $cookie -split '=', 2
    $web.Cookies.Add((New-Object Net.Cookie($name, $value, '/', '127.0.0.1')))
    $headers = @{ Origin = "http://127.0.0.1:$HttpPort" }
    function Invoke-Api($method, $path, $body) {
        $p = @{ Uri = "$api$path"; Method = $method; WebSession = $web; Headers = $headers; TimeoutSec = 60 }
        if ($body) { $p.Body = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json)); $p.ContentType = 'application/json; charset=utf-8' }
        Invoke-RestMethod @p
    }
    & $adb -s $Serial reverse "tcp:$($QuicPort + 1)" "tcp:$($QuicPort + 1)" | Out-Null
    $agent = Start-Process $adb -ArgumentList "-s $Serial shell `"$remote/agent --gateway 127.0.0.1:$QuicPort --id $id --token $secret --jar $remote/daomai.apk --state $remote/state 2>&1`"" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$work\agent.log"

    $seen = $null
    for ($i = 0; $i -lt 40 -and -not $seen; $i++) {
        Start-Sleep -Milliseconds 500
        $seen = @((Invoke-Api GET '/devices') | ForEach-Object { $_ }) | Where-Object { $_.id -eq $id -or $_.device_id -eq $id }
    }
    Test-That 'device shows up' ([bool]$seen)

    $r = Invoke-Api POST "/devices/$id/shell" @{ cmd = 'echo xin chÃ o; echo err >&2; exit 7' }
    Test-That 'shell' ($r.code -eq 7 -and $r.stderr.Trim() -eq 'err') ($r | ConvertTo-Json -Compress)
    $r = Invoke-Api POST "/devices/$id/shell" @{ cmd = 'head -c 300000 /dev/zero | tr "\0" a' }
    Test-That 'large output is cut' ($r.stdout.Length -eq 262144) "$($r.stdout.Length)"
    try { Invoke-Api POST "/devices/$id/shell" @{ cmd = 'sleep 30'; timeout_ms = 1500 } | Out-Null; $timedOut = $false } catch { $timedOut = $true }
    Test-That 'shell timeout' $timedOut

    Invoke-Api POST "/devices/$id/mkdir?path=$remote/files/a/b" | Out-Null
    Invoke-Api POST "/devices/$id/shell" @{ cmd = "echo 12345 > $remote/files/z.txt; ln -s /data $remote/files/link" } | Out-Null
    $r = Invoke-Api GET "/devices/$id/ls?path=$remote/files"
    Test-That 'ls' (($r.entries.name -join ',') -eq 'a,link,z.txt' -and $r.entries[2].size -eq 6) ($r | ConvertTo-Json -Compress -Depth 4)
    try { Invoke-Api GET "/devices/$id/ls?path=$remote/files/link" | Out-Null; $refused = $false } catch { $refused = $true }
    Test-That 'a link is refused' $refused
    Invoke-Api DELETE "/devices/$id/files?path=$remote/files&recursive=true" | Out-Null
    $r = Invoke-Api POST "/devices/$id/shell" @{ cmd = "ls $remote/files; ls -d /data" }
    Test-That 'rm does not follow links' ($r.stdout.Trim() -eq '/data') $r.stdout

    Start-Sleep 11
    $r = Invoke-Api POST "/devices/$id/shell" @{ cmd = 'echo alive' }
    Test-That 'still connected after a heartbeat' ($r.stdout.Trim() -eq 'alive')
}
finally {
    & $adb -s $Serial shell "pkill -f '$remote/agent'" | Out-Null
    $ErrorActionPreference = 'Continue'
    & $adb -s $Serial reverse --remove "tcp:$($QuicPort + 1)" 2>$null | Out-Null
    wsl -d $Distro -e bash -lc "pkill -f 'daomai-gateway --quic-port $QuicPort'" | Out-Null
    Remove-Item "$work\gateway.err" -ErrorAction SilentlyContinue
    '--- agent log'; Get-Content "$work\agent.log" -ErrorAction SilentlyContinue | Select-Object -Last 15
}
exit $script:failed
