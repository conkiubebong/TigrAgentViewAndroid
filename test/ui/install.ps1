# The app's screen on a test phone: cards, Copy, and installing an .xapk picked in the
# system file chooser. Builds two test packages, so an installed agent is not touched.
param([Parameter(Mandatory)][string]$Serial, [string]$TigrAndroid = (Join-Path $PSScriptRoot '..\..\modules\tigr_android'))
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$work = Join-Path $root 'work'
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
$remote = '/data/local/tmp/tigragent'
$app = 'com.daomai.agenttest'
$payload = 'com.daomai.agenttest2'
$failed = 0
function Test-That($name, $ok, $detail = '') { if ($ok) { "ok   $name" } else { "FAIL $name $detail"; $script:failed++ } }
function Invoke-Adb([string]$command) { (& $adb -s $Serial shell $command) -join "`n" }
function Get-Nodes {
    Invoke-Adb "uiautomator dump $remote/ui.xml >/dev/null" | Out-Null
    & $adb -s $Serial pull "$remote/ui.xml" "$work\ui.xml" 2>$null | Out-Null
    ([xml][IO.File]::ReadAllText("$work\ui.xml")).SelectNodes('//node')
}
function Find-Node([string]$pattern, [int]$seconds = 10) {
    $end = (Get-Date).AddSeconds($seconds)
    do {
        $node = Get-Nodes | Where-Object { $_.text -match $pattern } | Select-Object -First 1
        if ($node) { return $node }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $end)
}
function Invoke-Tap($node) {
    $n = [int[]]([regex]::Matches($node.bounds, '\d+') | ForEach-Object { $_.Value })
    Invoke-Adb "input tap $(($n[0] + $n[2]) / 2) $(($n[1] + $n[3]) / 2)" | Out-Null
    Start-Sleep 1
}

# the bundle: the payload as base.apk and a split this phone must leave out
$bundle = Join-Path $work 'xapk'
New-Item -ItemType Directory -Force $bundle | Out-Null
& "$root\tools\build.ps1" -TestPackage $payload -TigrAndroid $TigrAndroid | Out-Null
Copy-Item "$work\daomai.apk" "$bundle\base.apk" -Force
[IO.File]::WriteAllText("$bundle\split_config.x86.apk", 'not an apk')
Remove-Item "$work\tigrtest.xapk" -ErrorAction SilentlyContinue
Push-Location $bundle
jar cfM ..\tigrtest.xapk base.apk split_config.x86.apk
Pop-Location
& "$root\tools\build.ps1" -TestPackage $app -TigrAndroid $TigrAndroid | Out-Null

try {
    Invoke-Adb "pm uninstall $payload" | Out-Null
    & $adb -s $Serial install -r "$work\daomai.apk" | Out-Null
    & $adb -s $Serial push "$work\tigrtest.xapk" /sdcard/Download/tigrtest.xapk | Out-Null
    Invoke-Adb "mkdir -p $remote; appops set $app REQUEST_INSTALL_PACKAGES allow; logcat -c; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; am start -W -n $app/com.daomai.agent.MainActivity" | Out-Null

    $card = Find-Node 'Chụp màn hình'
    Test-That 'the screen lists the commands' $card
    Invoke-Tap $card
    $code = Find-Node '-screenshot base64'
    Test-That 'a card opens' $code
    $copy = Find-Node '^Copy$'
    Invoke-Tap $copy
    Invoke-Tap (Find-Node 'Chụp màn hình')
    Test-That 'and closes' (-not (Get-Nodes | Where-Object { $_.text -match '-screenshot base64' }))

    Invoke-Tap (Find-Node 'XAPK')
    $file = Find-Node 'tigrtest\.xapk' 5
    if (-not $file) {
        # the chooser opens on "Recent": go to Downloads
        $menu = Get-Nodes | Where-Object { $_.'content-desc' -match 'root|Hiện|Show' } | Select-Object -First 1
        if ($menu) { Invoke-Tap $menu }
        Invoke-Tap (Find-Node '^(Downloads|Tệp đã tải xuống|Tải xuống)$')
        $file = Find-Node 'tigrtest\.xapk'
    }
    Test-That 'the chooser shows the bundle' $file
    Invoke-Tap $file

    # Android asks for confirmation. Play Protect may hold an APK it has never seen; the
    # test does not answer that for the phone's owner: it declines and checks how far the
    # session got (an APK that must not be in it would fail to parse before this)
    $end = (Get-Date).AddSeconds(60)
    $installed = $false
    $held = $false
    while (-not $installed -and -not $held -and (Get-Date) -lt $end) {
        $nodes = Get-Nodes
        $decline = $nodes | Where-Object { $_.text -match "^(Don't install app|Không cài đặt ứng dụng)$" } | Select-Object -First 1
        $button = $nodes | Where-Object { $_.text -match '^(Install|Cài đặt)$' } | Select-Object -First 1
        if ($decline) { Invoke-Tap $decline; $held = $true; Start-Sleep 3 }
        elseif ($button) { Invoke-Tap $button }
        else { Start-Sleep 1 }
        $installed = (Invoke-Adb "pm list packages $payload") -match [regex]::Escape($payload)
    }
    $log = (& $adb -s $Serial logcat -d) -join "`n"
    if ($held) {
        'note Play Protect asked about the unknown APK: install it by hand to see the last step'
        Test-That 'the session reached verification' ($log -match 'INSTALL_FAILED_VERIFICATION_FAILURE|INSTALL_FAILED_ABORTED' -and $log -notmatch 'INSTALL_PARSE_FAILED|INSTALL_FAILED_INVALID_APK')
    } else {
        Test-That 'the bundle is installed' $installed
        $path = Invoke-Adb "pm path $payload"
        Test-That 'only the fitting APK' ($installed -and ($path -split "`n").Count -eq 1) $path
    }
    Test-That 'the confirmation screen is not blocked' ($log -notmatch 'Background activity launch blocked[^\n]*com\.daomai\.agenttest')
    Test-That 'nothing crashed' (-not ((& $adb -s $Serial logcat -d) | Select-String -CaseSensitive 'FATAL EXCEPTION| install: | activity: | click: |activity result: '))
}
finally {
    Invoke-Adb "screencap -p $remote/ui.png; rm /sdcard/Download/tigrtest.xapk; pm uninstall $payload; pm uninstall $app; input keyevent KEYCODE_HOME" | Out-Null
    & $adb -s $Serial pull "$remote/ui.png" "$work\ui.png" | Out-Null
    (& $adb -s $Serial logcat -d) | Select-String -CaseSensitive 'FATAL EXCEPTION| install: | activity: | click: |activity result: |launch blocked' | Select-Object -Last 5
}
exit $failed