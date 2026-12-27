# Downloads the modules pinned in tools/modules.lock into modules/ (gitignored).
$root = Split-Path $PSScriptRoot -Parent
foreach ($line in Get-Content (Join-Path $PSScriptRoot 'modules.lock')) {
    if ($line -match '^\s*(#|$)') { continue }
    $name, $hash, $url = $line -split '\s+'
    $target = Join-Path $root "modules\$name"
    $stamp = Join-Path $target '.sha256'
    if ((Test-Path $stamp) -and (Get-Content $stamp) -eq $hash) { continue }
    $zip = Join-Path ([IO.Path]::GetTempPath()) "$name-$hash.zip"
    Invoke-WebRequest $url -OutFile $zip -UseBasicParsing
    if ((Get-FileHash $zip).Hash.ToLower() -ne $hash) { throw "${name}: checksum mismatch" }
    if (Test-Path $target) { Remove-Item $target -Recurse -Force }
    Expand-Archive $zip $target
    Set-Content $stamp $hash
    Remove-Item $zip
    "fetched $name"
}

# fixes this build needs on top of the released modules
Copy-Item (Join-Path $PSScriptRoot 'patches\*') (Join-Path $root 'modules') -Recurse -Force
