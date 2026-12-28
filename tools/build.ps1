# Builds work/daomai.apk. Android SDK tools only package it (aapt2, zipalign,
# apksigner); every byte of code comes from Tigr.
param([string]$Daomai = 'daomai', [string]$TigrAndroid = '',
    [int]$VersionCode = 1, [string]$VersionName = '1.0',
    [string]$Keystore = '', [string]$KeyPassFile = '', [string]$KeyAlias = 'daomai',
    # install next to the real agent for device tests; class names stay the same
    [string]$TestPackage = '',
    # the CPUs the APK runs on; Android installs the one that matches the phone.
    # Empty: every ARM one the compiler can build. x86_64 (emulators) is built only
    # when named, and needs a DaoMai newer than 0.2.53.
    [ValidateSet('arm64-v8a', 'armeabi-v7a', 'x86_64')][string[]]$Abis = @())

$ErrorActionPreference = 'Stop'
$targets = @{ 'arm64-v8a' = 'android-arm64'; 'armeabi-v7a' = 'android-armv7'; 'x86_64' = 'android-x86_64' }
$root = Split-Path $PSScriptRoot -Parent
if ($TigrAndroid -eq '') { $TigrAndroid = Join-Path $root 'modules\tigr_android' }
$work = Join-Path $root 'work'
$out = Join-Path $work 'apk'
$stage = Join-Path $work 'stage'
$sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
$bt = Join-Path $sdk 'build-tools\34.0.0'
$platform = Join-Path $sdk 'platforms\android-35\android.jar'

function Invoke-Step([string]$What, [scriptblock]$Run) { & $Run; if ($LASTEXITCODE -ne 0) { throw "$What failed ($LASTEXITCODE)" } }

foreach ($dir in $out, $stage) { if (Test-Path $dir) { Remove-Item $dir -Recurse -Force } }
New-Item -ItemType Directory -Force $stage, "$out\assets" | Out-Null
& "$PSScriptRoot\fetch_modules.ps1"

if ($Abis.Count -eq 0) {
    $Abis = @('arm64-v8a')
    # ARMv7 needs a compiler with indirect C calls (newer than DaoMai 0.2.53)
    [IO.File]::WriteAllText("$work\probe_armv7.tg", "@extern(`"C`", indirect=True)`ndef _call(f: int, x: i32) -> i32:`n    pass`n`nprint(int(_call(0, i32(1))))`n")
    $ErrorActionPreference = 'Continue'
    & $Daomai build "$work\probe_armv7.tg" --target=android-armv7 --no-cache -o "$work\probe_armv7" | Out-Null
    if ($LASTEXITCODE -eq 0) { $Abis += 'armeabi-v7a' }
    else { Write-Warning 'This DaoMai cannot build ARMv7: the APK will run on arm64-v8a only.' }
    $ErrorActionPreference = 'Stop'
}

# classes.dex
Invoke-Step 'dexgen build' { & $Daomai build "$root\tools\dexgen\gen.tg" --path "$root\tools\dexgen" -o "$work\gen.exe" | Out-Null }
Invoke-Step 'dexgen' { & "$work\gen.exe" "$out\classes.dex" }

# libapp.so
Copy-Item "$root\main.tg" $stage
Copy-Item "$root\app", "$TigrAndroid\android" $stage -Recurse
[IO.File]::WriteAllText("$stage\tigr.toml", "[package]`nname = `"tigragent`"`nversion = `"0.1.0`"`n`n[[lib]]`nname = `"app`"`npath = `"main.tg`"`n")
foreach ($abi in $Abis) {
    $target = $targets[$abi]
    New-Item -ItemType Directory -Force "$out\lib\$abi" | Out-Null
    Invoke-Step "libapp.so $abi" { & $Daomai build --manifest-path "$stage\tigr.toml" --lib --target=$target --release -o "$out\lib\$abi\libapp.so" }
    # the gateway agent: an executable under a library name, so Android extracts it
    Invoke-Step "agent $abi" { & "$PSScriptRoot\build_agent.ps1" -Daomai $Daomai -Out "$out\lib\$abi\libdaomai_agent.so" -TigrAndroid $TigrAndroid -Target $target }
}

# APK
[IO.File]::WriteAllText("$out\assets\dmv_build.txt", "$VersionCode")
Invoke-Step 'aapt2 compile' { & "$bt\aapt2.exe" compile --dir "$root\resources\res" -o "$out\res.zip" }
$rename = @(if ($TestPackage) { '--rename-manifest-package', $TestPackage })
Invoke-Step 'aapt2 link' { & "$bt\aapt2.exe" link -I $platform --manifest "$root\resources\AndroidManifest.xml" --min-sdk-version 23 --target-sdk-version 36 --version-code $VersionCode --version-name $VersionName --replace-version -o "$out\unsigned.apk" "$out\res.zip" @rename }
Push-Location $out
try {
    Invoke-Step 'add dex' { jar uf unsigned.apk classes.dex assets/dmv_build.txt }
    foreach ($abi in $Abis) {
        Invoke-Step "add agent $abi" { jar uf unsigned.apk "lib/$abi/libdaomai_agent.so" }
        # stored, so the linker can load it from inside the APK
        Invoke-Step "add lib $abi" { jar uf0 unsigned.apk "lib/$abi/libapp.so" }
    }
} finally { Pop-Location }
Invoke-Step zipalign { & "$bt\zipalign.exe" -f -p 4 "$out\unsigned.apk" "$out\aligned.apk" }
if ($Keystore -eq '') {
    $Keystore = Join-Path $work 'debug.keystore'
    $KeyAlias = 'debug'
    $KeyPassFile = Join-Path $work 'debug.pass'
    [IO.File]::WriteAllText($KeyPassFile, 'android')
    if (-not (Test-Path $Keystore)) {
        Invoke-Step keytool { keytool -genkeypair -keystore $Keystore -storepass android -keypass android -alias debug -keyalg RSA -keysize 2048 -validity 10000 -dname 'CN=Tigr Debug' }
    }
}
Invoke-Step apksigner { & "$bt\apksigner.bat" sign --ks $Keystore --ks-key-alias $KeyAlias --ks-pass "file:$KeyPassFile" --out "$work\daomai.apk" "$out\aligned.apk" }
"built $work\daomai.apk ($((Get-Item "$work\daomai.apk").Length) bytes)"
