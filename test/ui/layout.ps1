# layout / find / tap / settext / proxy against the daemon on a test phone.
param([Parameter(Mandatory)][string]$Serial, [string]$Socket = 'tigrtest', [int]$Port = 47311)

$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
$remote = '/data/local/tmp/tigragent'
$utf8 = New-Object Text.UTF8Encoding($false)

& $adb -s $Serial shell mkdir -p $remote | Out-Null
& $adb -s $Serial push "$root\work\daomai.apk" "$remote/daomai.apk" | Out-Null
$daemon = Start-Process $adb -ArgumentList "-s $Serial shell `"CLASSPATH=$remote/daomai.apk app_process / com.daomai.agent.Main -server $Socket`"" -PassThru -WindowStyle Hidden
& $adb -s $Serial forward "tcp:$Port" "localabstract:$Socket" | Out-Null
Start-Sleep -Milliseconds 800

$client = New-Object Net.Sockets.TcpClient('127.0.0.1', $Port)
$stream = $client.GetStream()
$stream.ReadTimeout = 60000
$reader = New-Object IO.StreamReader($stream, $utf8)
$writer = New-Object IO.StreamWriter($stream, $utf8)
$writer.NewLine = "`n"
$writer.AutoFlush = $true

function Ask([string]$Line, [string]$Label, [int]$Show = 200) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $writer.WriteLine($Line)
    $reply = $reader.ReadLine()
    $text = if ($reply.Length -gt $Show) { $reply.Substring(0, $Show) + "... ($($reply.Length) chars)" } else { $reply }
    Write-Host ("{0,-14} {1,5} ms  {2}" -f $Label, $clock.ElapsedMilliseconds, $text)
    return $reply
}

try {
    & $adb -s $Serial shell am start -W -a android.intent.action.VIEW -d 'https://example.com' com.android.chrome | Out-Null
    Start-Sleep 2
    $dump = Ask 'layout' 'layout first'
    [IO.File]::WriteAllText("$root\work\layout.json", $dump, $utf8)
    $nodes = $dump | ConvertFrom-Json
    Write-Host "  parsed: $($nodes.Count) entries, screen $($nodes[0].width)x$($nodes[0].height)"
    Ask 'layout' 'layout again' 120 | Out-Null
    Ask 'layout text,bounds,text~/(?i)example/' 'filtered' | Out-Null
    Ask 'find {"textContains":"Example"}' 'find' | Out-Null
    Ask 'findall [{"textMatches":"(?i)learn|more"},{"className":"android.widget.TextView"}]' 'findall' | Out-Null
    Ask 'find {"txt":"a"}' 'bad key' | Out-Null
    Ask 'tap {"text":"no such button"}' 'tap missing' | Out-Null
    Ask 'tap {"resourceId":"com.android.chrome:id/url_bar"}' 'tap url bar' | Out-Null
    Start-Sleep 1
    $typed = 'Ti' + [char]0x1EBF + 'ng Vi' + [char]0x1EC7 + 't'
    $b64 = [Convert]::ToBase64String($utf8.GetBytes($typed))
    Ask "settext $b64 {`"resourceId`":`"com.android.chrome:id/url_bar`"}" 'settext' | Out-Null
    $seen = Ask 'find {"resourceId":"com.android.chrome:id/url_bar"}' 'read back' 400
    Write-Host ('  text set: ' + $seen.Contains($typed))
    Ask 'keycombo 0 3' 'home' | Out-Null
    Ask 'proxy ping' 'proxy ping' | Out-Null
    Ask 'proxy status' 'proxy status' 160 | Out-Null
    Ask 'quit' 'quit' | Out-Null
}
finally {
    $client.Close()
    & $adb -s $Serial forward --remove "tcp:$Port" | Out-Null
    if (-not $daemon.WaitForExit(5000)) { $daemon.Kill() }
}
