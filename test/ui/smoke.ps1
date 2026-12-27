# Pushes work/daomai.apk to one phone, runs the daemon from it under its own
# socket name (the installed agent is not touched) and times a few requests.
param([Parameter(Mandatory)][string]$Serial, [string]$Socket = 'tigrtest', [int]$Port = 47311)
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$work = Join-Path $root 'work'
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
$remote = '/data/local/tmp/tigragent'

& $adb -s $Serial shell "pkill -f 'Main -server $Socket'; mkdir -p $remote"
& $adb -s $Serial push "$work\daomai.apk" "$remote/daomai.apk" | Out-Null
$server = Start-Process $adb -ArgumentList "-s $Serial shell `"CLASSPATH=$remote/daomai.apk app_process / com.daomai.agent.Main -server $Socket 2>&1`"" -PassThru -NoNewWindow -RedirectStandardOutput "$work\server.log"
Start-Sleep 3
& $adb -s $Serial forward "tcp:$Port" "localabstract:$Socket" | Out-Null
$client = New-Object Net.Sockets.TcpClient('127.0.0.1', $Port)
try {
    $stream = $client.GetStream(); $stream.ReadTimeout = 60000
    $writer = New-Object IO.StreamWriter($stream); $writer.NewLine = "`n"; $writer.AutoFlush = $true
    $reader = New-Object IO.StreamReader($stream)
    function Ask([string]$Request, [string]$Label) {
        $watch = [Diagnostics.Stopwatch]::StartNew()
        $writer.WriteLine($Request)
        $reply = $reader.ReadLine()
        $watch.Stop()
        $short = if ($reply.Length -gt 90) { $reply.Substring(0, 60) + "... ($($reply.Length) chars)" } else { $reply }
        Write-Host ('{0,-16} {1,6} ms  {2}' -f $Label, $watch.ElapsedMilliseconds, $short)
        return $reply
    }
    Ask 'ping' 'ping' | Out-Null
    Ask 'size' 'size' | Out-Null
    $shot = Ask 'screenshot' 'screenshot'
    [IO.File]::WriteAllBytes("$work\shot.png", [Convert]::FromBase64String($shot))
    Ask 'screenshot' 'screenshot again' | Out-Null
    Ask 'findcolor FFFFFF 4' 'findcolor' | Out-Null
    $crop = Ask 'screenshot 870 1670 1040 1830' 'crop'
    Ask "findimage $crop 0.9" 'findimage' | Out-Null
    Ask "findimage $crop 0.9" 'findimage again' | Out-Null
    Ask "findimage $crop 0.9 0 1500 1080 2250 all" 'findimage all' | Out-Null
    Ask "findmulti 0.9 0 0 0 0 $crop" 'findmulti' | Out-Null
    Ask 'touch 747 2128' 'touch chromium' | Out-Null
    Start-Sleep -Milliseconds 2000
    Write-Host ('top: ' + ((& $adb -s $Serial shell "dumpsys activity activities | grep -m1 topResumedActivity") -join ''))
    $after = Ask 'screenshot' 'after touch'
    [IO.File]::WriteAllBytes("$work\after_touch.png", [Convert]::FromBase64String($after))
    Ask 'keycombo 0 4' 'back key' | Out-Null
    Ask 'keycombo 0 4' 'back key' | Out-Null
    Ask 'swipe 900 1200 150 1200 300 20' 'swipe left' | Out-Null
    Ask 'keycombo 0 3' 'home key' | Out-Null
    # Vietnamese + a character outside the basic plane, built from code points
    $sample = 'Ti' + [char]0x1EBF + 'ng Vi' + [char]0x1EC7 + 't ' + [char]::ConvertFromUtf32(0x1F600)
    $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($sample))
    Ask "clipset $encoded" 'clipset' | Out-Null
    $got = Ask 'clipget' 'clipget'
    Write-Host ('clipboard round trip: ' + ($got -ceq "b64 $encoded"))
    Ask 'quit' 'quit' | Out-Null
    $once = & $adb -s $Serial shell "CLASSPATH=$remote/daomai.apk app_process / com.daomai.agent.Main -auto size"
    Write-Host "-auto size: $once"
    $read = & $adb -s $Serial shell "CLASSPATH=$remote/daomai.apk app_process / com.daomai.agent.Main -readClipboard"
    Write-Host ('-readClipboard matches: ' + (([Text.Encoding]::UTF8.GetBytes("$read")).Length -gt 0))
} finally {
    $client.Close()
    & $adb -s $Serial forward --remove "tcp:$Port"
    Start-Sleep 1
    Get-Content "$work\server.log"
}
