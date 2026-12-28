# The QUIC client on a test phone against the Rust gateway in WSL, through the UDP relay
# (the PC's firewall does not let the phone send UDP to it). Prints what the check prints.
param([Parameter(Mandatory)][string]$Serial, [string]$Distro = 'Debian',
      [string]$GatewayDir = '~/tigragent-oracle', [int]$QuicPort = 47443, [int]$RelayPort = 47450,
      [int]$HttpPort = 47481, [string]$Daomai = 'daomai')
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$work = Join-Path $root 'work'
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
$remote = '/data/local/tmp/tigragent'
$abi = "$(& $adb -s $Serial shell getprop ro.product.cpu.abi)".Trim()
$target = if ($abi -eq 'x86_64') { 'android-x86_64' } else { 'android-arm64' }
$paths = @('--path', $root, '--path', "$root\app\platform\linux")
foreach ($m in Get-ChildItem "$root\modules" -Directory) { $paths += '--path'; $paths += $m.FullName }
foreach ($name in 'quic_check', 'udp_relay') {
    & $Daomai build "$root\test\support\$name.tg" @paths --target=$target --release -o "$work\$name" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "$name did not build" }
    & $adb -s $Serial push "$work\$name" "$remote/$name" | Out-Null
}
& $adb -s $Serial shell "chmod 755 $remote/quic_check $remote/udp_relay; pkill -f $remote/udp_relay" | Out-Null

$secret = [guid]::NewGuid().ToString('N')
$inWsl = '/mnt/' + $root.Substring(0, 1).ToLower() + $root.Substring(2).Replace('\', '/')
$run = "mkdir -p /tmp/tigr-quic-test && rm -rf /tmp/tigr-quic-test/* && cd $GatewayDir && DAOMAI_DATA_DIR=/tmp/tigr-quic-test DAOMAI_TLS_DIR=/tmp/tigr-quic-test DAOMAI_TOKEN=$secret DAOMAI_PASSWORD=$secret DAOMAI_HTTP=127.0.0.1:$HttpPort exec ./target/release/daomai-gateway --quic-port $QuicPort"
$gateway = Start-Process wsl -ArgumentList "-d $Distro -e bash -lc `"$run`"" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$work\gateway.log"
$relayPc = Start-Process wsl -ArgumentList "-d $Distro -e python3 $inWsl/test/agent/udp_relay.py $RelayPort $QuicPort" -PassThru -WindowStyle Hidden
$status = 1
& $adb -s $Serial push "$work\daomai.apk" "$remote/daomai.apk" | Out-Null
try {
    Start-Sleep 4
    & $adb -s $Serial reverse "tcp:$RelayPort" "tcp:$RelayPort" | Out-Null
    $relayPhone = Start-Process $adb -ArgumentList "-s $Serial shell $remote/udp_relay $RelayPort" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$work\relay.log"
    Start-Sleep 2
    & $adb -s $Serial shell "timeout 180 $remote/quic_check $RelayPort $secret $remote/daomai.apk"
    $status = $LASTEXITCODE
}
finally {
    & $adb -s $Serial shell "pkill -f $remote/udp_relay" | Out-Null
    & $adb -s $Serial reverse --remove "tcp:$RelayPort" | Out-Null
    wsl -d $Distro -e bash -lc "pkill -f 'daomai-[g]ateway --quic-port $QuicPort'; pkill -f 'udp_[r]elay.py $RelayPort'"
}
Select-String -Path "$work\gateway.log" -Pattern 'WARN|ONLINE|OFFLINE' | Where-Object { $_.Line -notmatch 'SRVMEM' } | Select-Object -Last 6 | ForEach-Object { $_.Line.Substring(0, [Math]::Min(220, $_.Line.Length)) }
exit $status
