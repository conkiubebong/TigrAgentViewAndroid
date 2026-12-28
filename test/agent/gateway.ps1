# The agent on a test phone against a real gateway. The gateway is the original Rust one,
# built in WSL (-GatewayDir); the phone reaches it through adb reverse: TLS/TCP alone, or with
# -Quic the full session, its datagrams carried by the UDP relay of test/support.
param([Parameter(Mandatory)][string]$Serial, [string]$Distro = 'Debian',
      [string]$GatewayDir = '~/tigragent-oracle', [int]$QuicPort = 47443, [int]$HttpPort = 47480, [switch]$Quic, [int]$RelayPort = 47450, [string]$Daomai = 'daomai')
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$work = Join-Path $root 'work'
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
$remote = '/data/local/tmp/tigragent'
$abi = "$(& $adb -s $Serial shell getprop ro.product.cpu.abi)".Trim()
$target = if ($abi -eq 'x86_64') { 'android-x86_64' } else { 'android-arm64' }
$id = 'tigrtest'
$secret = [guid]::NewGuid().ToString('N')
$script:failed = 0
function Test-That($name, $ok, $detail = '') {
    if ($ok) { "ok   $name" } else { "FAIL $name $detail"; $script:failed++ }
}

& $adb -s $Serial shell "rm -rf $remote/state $remote/files; mkdir -p $remote; pkill -f '$remote/[a]gent'" | Out-Null
& $adb -s $Serial push "$work\libdaomai_agent.so" "$remote/agent" | Out-Null
& $adb -s $Serial push "$work\daomai.apk" "$remote/daomai.apk" | Out-Null
& $adb -s $Serial shell "chmod 755 $remote/agent"
$agentPort = $QuicPort
$relayPc = $null
if ($Quic) {
    $paths = @('--path', $root, '--path', "$root\app\platform\linux")
    & $Daomai build "$root\test\support\udp_relay.tg" @paths --target=$target --release -o "$work\udp_relay" | Out-Null
    & $adb -s $Serial push "$work\udp_relay" "$remote/udp_relay" | Out-Null
    & $adb -s $Serial shell "chmod 755 $remote/udp_relay; pkill -f $remote/udp_relay" | Out-Null
    $inWsl = '/mnt/' + $root.Substring(0, 1).ToLower() + $root.Substring(2).Replace('\', '/')
    $relayPc = Start-Process wsl -ArgumentList "-d $Distro -e python3 $inWsl/test/agent/udp_relay.py $RelayPort $QuicPort" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$work\relay.log"
    $agentPort = $RelayPort
}
$run = "rm -rf /tmp/tigr-gateway-test && mkdir -p /tmp/tigr-gateway-test && cd $GatewayDir && DAOMAI_DATA_DIR=/tmp/tigr-gateway-test DAOMAI_TLS_DIR=/tmp/tigr-gateway-test DAOMAI_TOKEN=$secret DAOMAI_PASSWORD=$secret DAOMAI_HTTP=127.0.0.1:$HttpPort exec ./target/release/daomai-gateway --quic-port $QuicPort"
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
    & $adb -s $Serial reverse "tcp:$($agentPort + 1)" "tcp:$($QuicPort + 1)" | Out-Null
    if ($Quic) {
        & $adb -s $Serial reverse "tcp:$RelayPort" "tcp:$RelayPort" | Out-Null
        Start-Process $adb -ArgumentList "-s $Serial shell $remote/udp_relay $RelayPort" -WindowStyle Hidden
        Start-Sleep 2
    }
    $agent = Start-Process $adb -ArgumentList "-s $Serial shell `"$remote/agent --gateway 127.0.0.1:$agentPort --id $id --token $secret --jar $remote/daomai.apk --state $remote/state 2>&1`"" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$work\agent.log"

    $seen = $null
    for ($i = 0; $i -lt 40 -and -not $seen; $i++) {
        Start-Sleep -Milliseconds 500
        $seen = @((Invoke-Api GET '/devices') | ForEach-Object { $_ }) | Where-Object { ($_.id -eq $id -or $_.device_id -eq $id) -and $_.online }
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

    if ($Quic) {
        function Get-Device { @((Invoke-Api GET '/devices') | ForEach-Object { $_ }) | Where-Object { $_.id -eq $id -or $_.device_id -eq $id } }
        function Get-Uploaded { $last = Get-Content "$work\relay.log" -ErrorAction SilentlyContinue | Select-Object -Last 1; if ($last) { [long]($last -split ' ')[1] } else { 0 } }
        function Get-Focus { (Invoke-Api POST "/devices/$id/shell" @{ cmd = 'dumpsys window | grep mCurrentFocus' }).stdout }
        Start-Sleep 5
        $dev = Get-Device
        Test-That 'transport is QUIC' ($dev.control_transport -eq 'quic') ($dev | ConvertTo-Json -Compress -Depth 4)
        Test-That 'a video session was reported' ($dev.width -gt 0 -and $dev.height -gt 0) ($dev | ConvertTo-Json -Compress -Depth 4)

        Invoke-Api POST "/devices/$id/shell" @{ cmd = 'am start -a android.settings.SETTINGS' } | Out-Null
        Start-Sleep 2
        # the gateway turns the video on only while somebody watches
        $viewer = New-Object System.Net.WebSockets.ClientWebSocket
        $viewer.Options.Cookies = $web.Cookies
        $viewer.ConnectAsync([Uri]"ws://127.0.0.1:$HttpPort/ws/preview", [Threading.CancellationToken]::None).Wait()
        $sub = [ArraySegment[byte]]::new([Text.Encoding]::UTF8.GetBytes((@{ sub = @($id) } | ConvertTo-Json -Compress)))
        $viewer.SendAsync($sub, 'Text', $true, [Threading.CancellationToken]::None).Wait()
        Start-Sleep 3
        $before = Get-Uploaded
        Invoke-Api POST "/devices/$id/input" @{ t = 'swipe'; x1 = 0.5; y1 = 0.8; x2 = 0.5; y2 = 0.3 } | Out-Null
        Start-Sleep 3
        Test-That 'video is uploaded' ((Get-Uploaded) - $before -gt 3000) "$before -> $(Get-Uploaded)"
        # (an unlicensed gateway drops the frames before counting them: see the phone's side)
        $seen = Get-Device
        Test-That 'the stream stays up' ($seen.stream_restarts -eq 0 -and -not $seen.stream_stalled) "running $($seen.stream_running) restarts $($seen.stream_restarts) stalled $($seen.stream_stalled)"

        function Send-View($message) {
            $bytes = [ArraySegment[byte]]::new([Text.Encoding]::UTF8.GetBytes(($message | ConvertTo-Json -Compress)))
            $viewer.SendAsync($bytes, 'Text', $true, [Threading.CancellationToken]::None).Wait()
        }
        $before = Get-Uploaded
        # the gateway asks for a second encoder only in its high performance setting
        $tiers = Invoke-Api GET '/tiers'
        $tiers.fit = $true
        $tiers.dual = $true
        Invoke-Api POST '/tiers' @{ thumb = $tiers.thumb; focus = $tiers.focus; fit = $true; dual = $true; viewer = 'test' } | Out-Null
        Send-View @{ sub = @($id); large = @($id) }
        Start-Sleep 6
        $seen = Get-Device
        $servers = & $adb -s $Serial shell "ps -A -o ARGS | grep 'scrcpy.Server 4.1-daomai' | grep -v -e grep -e 'sh -c'"
        Test-That 'the large view has its own encoder' (@($servers | Where-Object { $_ -match 'daomai_large=true' }).Count -eq 1) "$servers"
        Test-That 'the large video is uploaded' ((Get-Uploaded) - $before -gt 3000) "$before -> $(Get-Uploaded)"
        Send-View @{ sub = @($id); large = @() }
        Start-Sleep 3
        $servers = & $adb -s $Serial shell "ps -A -o ARGS | grep 'scrcpy.Server 4.1-daomai' | grep -v -e grep -e 'sh -c'"
        Test-That 'the large encoder stops with its viewer' (@($servers | Where-Object { $_ -match 'daomai_large=true' }).Count -eq 0) "$servers"
        $viewer.Dispose()
        Invoke-Api POST "/devices/$id/input" @{ t = 'home' } | Out-Null
        Start-Sleep 2
        $focus = Get-Focus
        Test-That 'input reaches the phone' ($focus -notmatch 'com.android.settings') $focus

        Invoke-Api POST "/devices/$id/clipboard" @{ text = 'Tigr qua QUIC' } | Out-Null
        Start-Sleep 2
        $clip = Invoke-Api GET "/devices/$id/clipboard"
        Test-That 'clipboard both ways' (($clip | ConvertTo-Json -Compress) -match 'Tigr qua QUIC') ($clip | ConvertTo-Json -Compress)

        # streams the gateway opens: exec, upload, download
        $out = Invoke-Api POST "/devices/$id/exec" @{ cmd = 'echo one; echo two >&2; seq 1 50000; exit 3' }
        Test-That 'exec streams all output' ($out -match 'one' -and $out -match 'two' -and $out -match "49999`n50000") "$($out.Length) chars"
        $data = New-Object byte[] 3000000
        (New-Object Random 7).NextBytes($data)
        [IO.File]::WriteAllBytes("$work\up.bin", $data)
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $r = Invoke-WebRequest "$api/devices/$id/files?path=$remote/files/sub/up.bin" -Method Put -WebSession $web -Headers $headers -InFile "$work\up.bin" -ContentType 'application/octet-stream' -UseBasicParsing
        $up = $clock.ElapsedMilliseconds
        $sum = (& $adb -s $Serial shell "sha256sum $remote/files/sub/up.bin; ls $remote/files/sub") -join ' '
        Test-That 'upload' ($sum -match (Get-FileHash "$work\up.bin").Hash -and $sum -notmatch 'daomai-part') "$sum $($r.Content)"
        $clock.Restart()
        Invoke-WebRequest "$api/devices/$id/files?path=$remote/files/sub/up.bin" -WebSession $web -Headers $headers -OutFile "$work\down.bin" -UseBasicParsing
        $down = $clock.ElapsedMilliseconds
        Test-That 'download' ((Get-FileHash "$work\down.bin").Hash -eq (Get-FileHash "$work\up.bin").Hash)
        "     3 MB up in $up ms, down in $down ms"
        try { Invoke-WebRequest "$api/devices/$id/files?path=/data/local/tmp/.daomai/device.key" -WebSession $web -Headers $headers -UseBasicParsing -TimeoutSec 20 | Out-Null; $refused = $false } catch { $refused = $true }
        Test-That 'the device key cannot be downloaded' $refused
        Invoke-Api DELETE "/devices/$id/files?path=$remote/files&recursive=true" | Out-Null

        $r = Invoke-Api POST "/devices/$id/auto" @{ cmd = 'size' }
        Test-That 'automation daemon' ($r.reply -match 'width') ($r | ConvertTo-Json -Compress)
        $size = (Invoke-Api POST "/devices/$id/shell" @{ cmd = 'wm size' }).stdout.Trim()
        Test-That 'screen size untouched' ($size -notmatch 'Override') $size
    }
    Start-Sleep 11
    $r = Invoke-Api POST "/devices/$id/shell" @{ cmd = 'echo alive' }
    Test-That 'still connected after a heartbeat' ($r.stdout.Trim() -eq 'alive')
}
finally {
    # what the agent started (video servers, the automation daemon) ends with it
    & $adb -s $Serial shell 'for p in $(pidof agent); do pkill -P $p; done' | Out-Null
    & $adb -s $Serial shell "pkill -f '$remote/agent'" | Out-Null
    $ErrorActionPreference = 'Continue'
    & $adb -s $Serial reverse --remove "tcp:$($agentPort + 1)" 2>$null | Out-Null
    if ($Quic) {
        & $adb -s $Serial shell "pkill -f $remote/udp_relay" | Out-Null
        & $adb -s $Serial reverse --remove "tcp:$RelayPort" 2>$null | Out-Null
        wsl -d $Distro -e bash -lc "pkill -f 'udp_[r]elay.py $RelayPort'" | Out-Null
        $errors = Select-String -Path "$work\gateway.log" -Pattern 'AU read|bad AU|agent connection' | Where-Object { $_.Line -notmatch 'SRVMEM' } | Select-Object -Last 3
        if ($errors) { '--- gateway'; $errors | ForEach-Object { $_.Line.Substring(0, [Math]::Min(200, $_.Line.Length)) } }
    }
    wsl -d $Distro -e bash -lc "pkill -f 'daomai-[g]ateway --quic-port $QuicPort'" | Out-Null
    Remove-Item "$work\gateway.err" -ErrorAction SilentlyContinue
    '--- agent log'; Get-Content "$work\agent.log" -ErrorAction SilentlyContinue | Select-Object -Last 15
}
exit $script:failed
