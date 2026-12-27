# Plays the desktop app's part against the video server on a test phone: reads the
# video (and audio) framing, sends control messages, saves the H.264 stream.
# -Apk picks the server (the Tigr build, or the installed Java one for comparison).
param([Parameter(Mandatory)][string]$Serial, [string]$Apk = '', [int]$Port = 47321,
    [switch]$Audio, [string]$AudioCodec = 'raw', [int]$Seconds = 4, [string]$Out = 'stream',
    # measure the server's CPU while the screen stands still
    [int]$Idle = 0, [switch]$Profile,
    # the other control messages, each checked against the phone's own state
    [switch]$Checks,
    # session restarts, watching the server's memory
    [int]$Restarts = 0,
    # appended server options; a later key wins
    [string]$Extra = '')

$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
if (-not $Apk) {
    & $adb -s $Serial push "$root\work\daomai.apk" /data/local/tmp/tigragent/daomai.apk | Out-Null
    $Apk = '/data/local/tmp/tigragent/daomai.apk'
}
$scid = '{0:x8}' -f (Get-Random -Minimum 1 -Maximum 0x7fffffff)
$flags = "tunnel_forward=true audio=$($Audio.IsPresent.ToString().ToLower()) control=true cleanup=false send_device_meta=false send_dummy_byte=true clipboard_autosync=true video_heartbeat=true video_codec_options=profile:int=1,level:int=32768,i-frame-interval:int=10,repeat-previous-frame-after:long=100000 max_size=1024 video_bit_rate=4000000 max_fps=30 log_level=info audio_codec=$AudioCodec audio_source=output $Extra"
$log = "$root\work\$Out.server.log"
$server = Start-Process $adb -ArgumentList "-s $Serial shell `"CLASSPATH='$Apk' DMV_ARGS='$flags' app_process / com.genymobile.scrcpy.Server 4.1-daomai scid=$scid pc=00000001`"" -PassThru -WindowStyle Hidden -RedirectStandardOutput $log -RedirectStandardError "$log.err"
& $adb -s $Serial forward "tcp:$Port" "localabstract:scrcpy_$scid" | Out-Null

function Open-Channel([bool]$First) {
    $end = (Get-Date).AddSeconds(10)
    while ($true) {
        $c = New-Object Net.Sockets.TcpClient('127.0.0.1', $Port)
        $s = $c.GetStream(); $s.ReadTimeout = 10000
        if (-not $First) { return @($c, $s) }
        # adb accepts before the server listens: the dummy byte says it is there
        if ($s.ReadByte() -eq 0) { return @($c, $s) }
        $c.Close()
        if ((Get-Date) -gt $end) { throw 'server never listened' }
        Start-Sleep -Milliseconds 100
    }
}
function Read-Exact($Stream, [int]$Count) {
    $buffer = New-Object byte[] $Count
    $done = 0
    while ($done -lt $Count) {
        $n = $Stream.Read($buffer, $done, $Count - $done)
        if ($n -le 0) { throw "stream closed after $done of $Count bytes" }
        $done += $n
    }
    return , $buffer
}
function BE([long]$Value, [int]$Count) { $b = [byte[]]::new($Count); for ($i = 0; $i -lt $Count; $i++) { $b[$i] = [byte](($Value -shr (8 * ($Count - 1 - $i))) -band 255) }; return , $b }
function Num($Bytes, [int]$At, [int]$Count) { [long]$v = 0; for ($i = 0; $i -lt $Count; $i++) { $v = ($v -shl 8) -bor $Bytes[$At + $i] }; return $v }
function Send([object[]]$Parts) { $m = [Collections.Generic.List[byte]]::new(); foreach ($p in $Parts) { $m.AddRange([byte[]]$p) }; $script:control.Write($m.ToArray(), 0, $m.Count) }

$stats = @{ session = @(); frames = 0; keys = 0; bytes = 0; heartbeats = 0; config = 0 }
$file = [IO.File]::Create("$root\work\$Out.h264")
function Read-Packet {
    $head = Read-Exact $script:video 12
    if ($head[0] -eq 0x80) {
        $script:width = Num $head 4 4; $script:height = Num $head 8 4
        $script:stats.session += "$($script:width)x$($script:height)"
        return 'session'
    }
    $size = Num $head 8 4
    if ($head[0] -eq 0x10) { $script:stats.heartbeats++; return 'heartbeat' }
    $data = Read-Exact $script:video $size
    $script:file.Write($data, 0, $size)
    if ($head[0] -eq 0x40) { $script:stats.config++; return 'config' }
    $script:stats.frames++; $script:stats.bytes += $size
    if ($head[0] -band 0x20) { $script:stats.keys++; return 'key' }
    return 'frame'
}
function Pump([double]$For) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($clock.Elapsed.TotalSeconds -lt $For) {
        while ($script:videoClient.Available -ge 12) { Read-Packet | Out-Null }
        if ($Audio) {
            while ($script:audioClient.Available -ge 12) {
                $h = Read-Exact $script:sound 12
                $n = Num $h 8 4
                Read-Exact $script:sound $n | Out-Null
                $script:audioPackets++; $script:audioBytes += $n
            }
        }
        Start-Sleep -Milliseconds 5
    }
}
# time until the first packet of one of these kinds
function Wait-For([string[]]$Kinds) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($clock.Elapsed.TotalSeconds -lt 8) { if ((Read-Packet) -in $Kinds) { return $clock.ElapsedMilliseconds } }
    throw "no $Kinds packet"
}
function Device-Message {
    if ($script:controlClient.Available -eq 0) { return $null }
    $type = $script:control.ReadByte()
    if ($type -eq 0) { $n = Num (Read-Exact $script:control 4) 0 4; return "clipboard '$([Text.Encoding]::UTF8.GetString((Read-Exact $script:control $n)))'" }
    if ($type -eq 1) { return "ack $(Num (Read-Exact $script:control 8) 0 8)" }
    if ($type -eq 100) { return "busy $($script:control.ReadByte())" }
    return "type $type"
}
function Drain-Device { $all = @(); while ($m = Device-Message) { $all += $m }; return $all -join '; ' }
function Touch([int]$Action, [int]$X, [int]$Y) {
    Send @([byte[]](2, $Action), (BE -2 8), (BE $X 4), (BE $Y 4), (BE $script:width 2), (BE $script:height 2), (BE $(if ($Action -eq 1) { 0 } else { 0xFFFF }) 2), (BE 0 4), (BE 0 4))
}

function Shell([string]$Command) { return ((& $adb -s $Serial shell $Command) -join "`n") }
function Focus { return (Shell 'dumpsys window | grep mCurrentFocus').Trim() -replace '.*u0 ', '' -replace '\}$', '' }
function Check([string]$Name, [bool]$Ok, [string]$Detail) { Write-Host "$(if ($Ok) { 'ok  ' } else { 'FAIL' }) $Name  $Detail" }
function Test-Control {
    $app = [Text.Encoding]::UTF8.GetBytes('com.android.settings')
    Send @([byte[]](16, $app.Length), $app); Pump 2
    Check 'start app' ((Focus) -match 'settings') (Focus)
    $before = Shell 'screencap -p | md5sum'
    Send @([byte[]](3), (BE ($script:width / 2) 4), (BE ($script:height / 2) 4), (BE $script:width 2), (BE $script:height 2), (BE 0 2), (BE -16384 2), (BE 0 4)); Pump 1
    Check 'scroll' ($before -ne (Shell 'screencap -p | md5sum')) ''
    foreach ($kind in 5, 6) {
        Send @([byte[]]($kind)); Pump 1.5
        Check "panel $kind" ((Focus) -match 'NotificationShade|QuickPanel') (Focus)
        Send @([byte[]](7)); Pump 1.5
        Check 'collapse' ((Focus) -match 'settings') (Focus)
    }
    $auto = (Shell 'settings get system accelerometer_rotation').Trim()
    $turn = (Shell 'settings get system user_rotation').Trim()
    $count = $script:stats.session.Count
    Send @([byte[]](11)); Pump 3
    Check 'rotate' ($script:stats.session.Count -gt $count) "-> $($script:stats.session[-1]), user_rotation $((Shell 'settings get system user_rotation').Trim())"
    Send @([byte[]](11)); Pump 3
    Check 'rotate back' ($script:width -lt $script:height) "-> $($script:stats.session[-1])"
    Shell "settings put system user_rotation $turn; settings put system accelerometer_rotation $auto" | Out-Null
    foreach ($action in 0, 1) { Send @([byte[]](4, $action)) }; Pump 1.5
    Check 'back' ((Focus) -notmatch 'com.android.settings') (Focus)
    # type into Chrome's address bar, never pressing Enter
    function Dump { return Shell 'uiautomator dump /data/local/tmp/tigragent/ui.xml >/dev/null; cat /data/local/tmp/tigragent/ui.xml; rm -f /data/local/tmp/tigragent/ui.xml' }
    Shell 'am start -n com.android.chrome/com.google.android.apps.chrome.Main 2>/dev/null' | Out-Null; Pump 3
    if ((Dump) -match 'resource-id="com.android.chrome:id/url_bar"[^>]*?bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"') {
        Shell "input tap $(([int]$Matches[1] + [int]$Matches[3]) / 2) $(([int]$Matches[2] + [int]$Matches[4]) / 2)" | Out-Null; Pump 1.5
        $typed = [Text.Encoding]::UTF8.GetBytes('tigr 42')
        Send @([byte[]](1), (BE $typed.Length 4), $typed); Pump 1.5
        $bar = if ((Dump) -match 'text="([^"]*)" resource-id="com.android.chrome:id/url_bar"') { $Matches[1] } else { '?' }
        Check 'text' ($bar -like '*tigr 42*') "address bar: $bar"
        Shell 'input keycombination 113 29; input keyevent 67' | Out-Null
    } else { Check 'text' $false 'no address bar' }
    Send @([byte[]](10, 0)); Pump 1.5
    $off = Shell 'dumpsys SurfaceFlinger | grep -i -m3 powerMode'
    Send @([byte[]](10, 1)); Pump 1.5
    $on = Shell 'dumpsys SurfaceFlinger | grep -i -m3 powerMode'
    Check 'display power' ($off -ne $on) "off: $($off.Trim()) / on: $($on.Trim())"
    foreach ($action in 0, 1) { Send @([byte[]](0, $action), (BE 3 4), (BE 0 4), (BE 0 4)) }; Pump 1
}

try {
    $start = [Diagnostics.Stopwatch]::StartNew()
    $videoClient, $video = Open-Channel $true
    if ($Audio) { $audioClient, $sound = Open-Channel $false; $audioPackets = 0; $audioBytes = 0 }
    $controlClient, $control = Open-Channel $false
    $codec = [Text.Encoding]::ASCII.GetString((Read-Exact $video 4))
    Write-Host "codec $codec"
    Wait-For @('key') | Out-Null
    Write-Host "first key frame after $($start.ElapsedMilliseconds) ms, session $($stats.session[-1])"
    if ($Audio) { $id = Read-Exact $sound 4; Write-Host "audio id $([BitConverter]::ToString($id))" }
    Pump 1
    $text = 'Ti' + [char]0x1EBF + 'ng Vi' + [char]0x1EC7 + 't'
    $utf = [Text.Encoding]::UTF8.GetBytes($text)
    Send @([byte[]](9), (BE 7 8), [byte[]](0), (BE $utf.Length 4), $utf)
    Pump 0.6
    Send @([byte[]](8, 0))
    Pump 0.5
    Write-Host "device: $(Drain-Device)"
    Send @([byte[]](101))
    Write-Host "sync frame after $(Wait-For @('key')) ms"
    Send @([byte[]](102), (BE 1000000 4))
    Send @([byte[]](100), (BE 640 2), (BE 0 4), (BE 0 2))
    Write-Host "resize after $(Wait-For @('session')) ms -> $($stats.session[-1])"
    Wait-For @('key') | Out-Null
    # swipe up on the middle of the screen, then HOME
    Touch 0 ($width / 2) ($height * 0.7)
    for ($i = 1; $i -le 8; $i++) { Touch 2 ($width / 2) ($height * (0.7 - 0.05 * $i)); Start-Sleep -Milliseconds 16 }
    Touch 1 ($width / 2) ($height * 0.3)
    Pump 1
    foreach ($action in 0, 1) { Send @([byte[]](0, $action), (BE 3 4), (BE 0 4), (BE 0 4)) }
    $before = $stats.frames
    Pump $Seconds
    Write-Host "after HOME: $($stats.frames - $before) frames in $Seconds s"
    if ($Checks) { Test-Control }
    for ($i = 1; $i -le $Restarts; $i++) {
        Send @([byte[]](100), (BE $(if ($i % 2) { 1024 } else { 640 }) 2), (BE 0 4), (BE 0 2))
        Wait-For @('session') | Out-Null; Wait-For @('key') | Out-Null; Pump 0.3
        if ($i % 10 -eq 0) { Write-Host "after $i restarts: $(((& $adb -s $Serial shell "ps -A -o RSS,ARGS | grep 'scid=$scid' | grep -v -e grep -e 'sh -c'") -join ' ').Trim() -replace ' app_process.*', '') KB" }
    }
    if ($Idle) {
        $mine = "ps -A -o PID,TIME+,ARGS | grep 'scid=$scid' | grep -v -e grep -e 'sh -c'"
        $a = ((& $adb -s $Serial shell $mine) -join ' ').Trim() -split '\s+'
        Pump $Idle
        $b = ((& $adb -s $Serial shell $mine) -join ' ').Trim() -split '\s+'
        function Sec($t) { $p = $t -split ':'; return [double]$p[0] * 60 + [double]$p[1] }
        Write-Host ("idle cpu: {0:n1} % of one core" -f (100 * ((Sec $b[1]) - (Sec $a[1])) / $Idle))
        if ($Profile) { & $adb -s $Serial shell "top -b -n 1 -H -p $($a[0]) | head -16" }
    }
    $rss = (& $adb -s $Serial shell "ps -A -o RSS,TIME+,ARGS | grep 'scid=$scid' | grep -v -e grep -e 'sh -c'") -join ' '
    Write-Host "server rss/cpu: $($rss.Trim() -replace '\s+', ' ' -replace ' app_process.*', '')"
    Write-Host "sessions $($stats.session -join ', '); frames $($stats.frames) (key $($stats.keys)), config $($stats.config), heartbeats $($stats.heartbeats), $([int]($stats.bytes / 1024)) KB"
    if ($Audio) { Write-Host "audio packets $audioPackets, $([int]($audioBytes / 1024)) KB" }
    Write-Host "device: $(Drain-Device)"
}
finally {
    $file.Close()
    foreach ($c in $videoClient, $audioClient, $controlClient) { if ($c) { $c.Close() } }
    & $adb -s $Serial forward --remove "tcp:$Port" | Out-Null
    if (-not $server.WaitForExit(6000)) { Write-Host 'server did not exit'; $server.Kill() } else { Write-Host 'server exited' }
    Write-Host '--- server output'
    Get-Content $log, "$log.err" -ErrorAction SilentlyContinue | Select-Object -First 30
}
