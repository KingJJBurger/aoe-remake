param(
    [string]$SourceDir = "dist\AoE-Remake-Windows-x64",
    [string]$OutMsi = "dist\AoE-Remake-Windows-x64.msi",
    [string]$AppVersion = "0.5.0"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $SourceDir)) {
    throw "SourceDir not found: $SourceDir"
}

$wixCmd = Get-Command wix -ErrorAction SilentlyContinue
if (-not $wixCmd) {
    Write-Host "Installing WiX Toolset v4 via dotnet tool..."
    dotnet tool install --global wix --version 4.* | Out-Host
    $env:PATH = "$env:USERPROFILE\.dotnet\tools;$env:PATH"
}

$resolvedSrc = (Resolve-Path $SourceDir).Path
$outDir = Split-Path -Parent $OutMsi
if ($outDir -and -not (Test-Path $outDir)) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}

# WiX MSI Version requires numeric Major.Minor.Build (e.g. 0.5.0)
$cleanVer = ($AppVersion -replace '^v', '' -replace '-.*$', '')
Write-Host "Building Windows MSI ($cleanVer) from $resolvedSrc -> $OutMsi"
wix build -arch x64 -d "SourceDir=$resolvedSrc" -d "AppVersion=$cleanVer" -o $OutMsi "installer\aoe-remake.wxs"
if (-not (Test-Path $OutMsi)) {
    throw "MSI build failed: $OutMsi was not created!"
}
Get-Item $OutMsi
