#Requires -Version 5.1
<#
.SYNOPSIS
    Install the latest prebuilt Artery.blood Windows binary.

.DESCRIPTION
    Downloads artery-windows-x64.exe and SHA256SUMS from GitHub Releases,
    verifies the checksum, installs to %LOCALAPPDATA%\Programs\Artery\artery.exe
    and adds that folder to the user PATH when needed.

.EXAMPLE
    irm https://raw.githubusercontent.com/hellokaton/artery.blood/main/install.ps1 | iex
    # or: pwsh -File install.ps1 -Version v0.3.0
#>
[CmdletBinding()]
param(
    [string]$Version = "latest",
    [string]$Repo = "hellokaton/artery.blood",
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA "Programs\Artery")
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$arch = $env:PROCESSOR_ARCHITECTURE
if ($env:PROCESSOR_ARCHITEW6432) { $arch = $env:PROCESSOR_ARCHITEW6432 }
if ($arch -ne "AMD64") {
    throw "artery: prebuilt Windows binaries are x86_64 only (detected $arch). Build from source with Blood instead."
}

if ($Version -eq "latest") {
    $base = "https://github.com/$Repo/releases/latest/download"
} else {
    if ($Version -notmatch '^v') { $Version = "v$Version" }
    $base = "https://github.com/$Repo/releases/download/$Version"
}

$asset = "artery-windows-x64.exe"
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("artery-install-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    Write-Host "artery: downloading $asset ($Version)..."
    Invoke-WebRequest -UseBasicParsing -Uri "$base/$asset" -OutFile (Join-Path $tmp $asset)
    Invoke-WebRequest -UseBasicParsing -Uri "$base/SHA256SUMS" -OutFile (Join-Path $tmp "SHA256SUMS")

    $line = Get-Content (Join-Path $tmp "SHA256SUMS") |
        Where-Object { $_ -match [regex]::Escape($asset) + '$' } |
        Select-Object -First 1
    if (-not $line) { throw "artery: SHA256SUMS has no entry for $asset" }
    $expected = ($line -split '\s+')[0].ToLowerInvariant()
    $actual = (Get-FileHash (Join-Path $tmp $asset) -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($expected -ne $actual) { throw "artery: checksum mismatch for $asset" }

    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
    $dest = Join-Path $InstallDir "artery.exe"
    Copy-Item (Join-Path $tmp $asset) $dest -Force

    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $entries = @()
    if ($userPath) { $entries = $userPath -split ';' | Where-Object { $_ } }
    if ($entries -notcontains $InstallDir) {
        $newPath = (($entries + $InstallDir) -join ';')
        [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
        Write-Host "artery: added $InstallDir to your user PATH (open a new terminal to pick it up)"
    }
    $env:Path = "$InstallDir;$env:Path"
    Write-Host "artery: installed to $dest"
    & $dest | Select-Object -First 4
} finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
