# Build Ulm.exe, run the Windows shell tests, and check Ulm.ico.
# Run from anywhere:  pwsh windows/scripts/build-windows.ps1

$ErrorActionPreference = "Stop"
$Root = Resolve-Path (Join-Path $PSScriptRoot "..\..")
Set-Location $Root

cargo test -p ulm-windows
if ($LASTEXITCODE -ne 0) { throw "ulm-windows tests failed" }

cargo build -p ulm-windows --release
if ($LASTEXITCODE -ne 0) { throw "Ulm.exe build failed" }

$Exe = Join-Path $Root "target\release\Ulm.exe"
$Ico = Join-Path $Root "windows\resources\Ulm.ico"
if (-not (Test-Path $Exe)) { throw "Ulm.exe was not produced" }
if (-not (Test-Path $Ico)) { throw "windows/resources/Ulm.ico is missing" }

$exeBytes = [System.IO.File]::ReadAllBytes($Exe)
if ($exeBytes.Length -lt 2 -or $exeBytes[0] -ne 0x4D -or $exeBytes[1] -ne 0x5A) {
    throw "Ulm.exe is not a PE executable"
}

$icoBytes = [System.IO.File]::ReadAllBytes($Ico)
if ($icoBytes.Length -lt 6 -or $icoBytes[0] -ne 0 -or $icoBytes[1] -ne 0 -or $icoBytes[2] -ne 1 -or $icoBytes[3] -ne 0) {
    throw "Ulm.ico is not an icon file"
}
$count = [BitConverter]::ToUInt16($icoBytes, 4)
if ($count -ne 6) { throw "Ulm.ico should contain 6 images, found $count" }

Write-Host ("Ulm.exe {0} bytes; Ulm.ico has {1} images; ulm-ffi tests passed" -f $exeBytes.Length, $count)
