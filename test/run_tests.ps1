# Runs every unit test on the PC. UI tests under test/ui need a phone and are run one by one.
param([string]$Daomai = 'daomai')
$root = Split-Path $PSScriptRoot -Parent
$out = Join-Path $root 'work\test'
New-Item -ItemType Directory -Force $out | Out-Null
$failed = 0
foreach ($test in Get-ChildItem (Join-Path $PSScriptRoot 'unit') -Recurse -Filter test_*.tg) {
    $exe = Join-Path $out ($test.BaseName + '.exe')
    & $Daomai build $test.FullName --path $root -o $exe | Out-Null
    if ($LASTEXITCODE -eq 0) { & $exe }
    if ($LASTEXITCODE -ne 0) { $failed++; "FAIL $($test.Name)" } else { "ok   $($test.Name)" }
}
exit $failed
