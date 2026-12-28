# Builds test/support/platform_check.tg for the phone and runs it there.
param([Parameter(Mandatory)][string]$Serial, [string]$Daomai = 'daomai', [string]$Target = '')
$root = Split-Path $PSScriptRoot -Parent
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
New-Item -ItemType Directory -Force "$root\work" | Out-Null
if ($Target -eq '') {
    $abi = "$(& $adb -s $Serial shell getprop ro.product.cpu.abi)".Trim()
    $Target = if ($abi -eq 'x86_64') { 'android-x86_64' } else { 'android-arm64' }
}
& $Daomai build "$root\test\support\platform_check.tg" --path $root --target=$Target -o "$root\work\platform_check"
if ($LASTEXITCODE -ne 0) { exit 1 }
& $adb -s $Serial push "$root\work\platform_check" /data/local/tmp/tigragent/platform_check | Out-Null
& $adb -s $Serial shell 'chmod 755 /data/local/tmp/tigragent/platform_check; /data/local/tmp/tigragent/platform_check'
exit $LASTEXITCODE
