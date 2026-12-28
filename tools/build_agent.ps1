# Builds app/server/agent/main.tg into the executable the APK carries as libdaomai_agent.so.
param([string]$Daomai = 'daomai', [string]$Out = '', [string]$TigrAndroid = '',
    [string]$Target = 'android-arm64')
$root = Split-Path $PSScriptRoot -Parent
if ($TigrAndroid -eq '') { $TigrAndroid = Join-Path $root 'modules\tigr_android' }
if ($Out -eq '') { $Out = Join-Path $root 'work\libdaomai_agent.so' }
& (Join-Path $PSScriptRoot 'fetch_modules.ps1')
$paths = @('--path', $root, '--path', (Join-Path $root 'app\platform\linux'), '--path', $TigrAndroid)
foreach ($m in Get-ChildItem (Join-Path $root 'modules') -Directory) { $paths += '--path'; $paths += $m.FullName }
& $Daomai build (Join-Path $root 'app\server\agent\main.tg') @paths --target=$Target --release -o $Out
exit $LASTEXITCODE
