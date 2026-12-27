# Builds agent/main.tg into the executable the APK carries as libdaomai_agent.so.
param([string]$Daomai = 'daomai', [string]$Out = '', [string]$TigrAndroid = 'E:\github\tigr_android')
$root = Split-Path $PSScriptRoot -Parent
if ($Out -eq '') { $Out = Join-Path $root 'work\libdaomai_agent.so' }
& (Join-Path $PSScriptRoot 'fetch_modules.ps1')
$paths = @('--path', $root, '--path', (Join-Path $root 'app\platform\linux'), '--path', $TigrAndroid)
foreach ($m in Get-ChildItem (Join-Path $root 'modules') -Directory) { $paths += '--path'; $paths += $m.FullName }
& $Daomai build (Join-Path $root 'agent\main.tg') @paths --target=android-arm64 --release -o $Out
exit $LASTEXITCODE
