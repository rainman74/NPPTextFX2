#requires -Version 5.1
<#
.SYNOPSIS
  Builds the NppTextFX2 plugin for x86 and x64 (Release Unicode).

.DESCRIPTION
  Requires Visual Studio 2022 or 2026 with the C++ build tools. The project uses
  $(DefaultPlatformToolset), so the Visual Studio installation decides which
  platform toolset is used. Outputs:
    VC\NppTextFX.dll    (x86)
    VC\NppTextFX64.dll  (x64)
#>
param(
  [string]$MSBuild = '',
  [switch]$Rebuild
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$vcxproj = Join-Path $repoRoot 'VC\TextFX.vcxproj'
if (-not (Test-Path $vcxproj)) { throw "Project not found: $vcxproj" }

function Find-MSBuild([string]$preferred) {
  if ($preferred -and (Test-Path $preferred)) { return $preferred }
  $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
  if (Test-Path $vswhere) {
    $found = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\MSBuild.exe' | Select-Object -First 1
    if ($found -and (Test-Path $found)) { return $found }
  }
  foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
    if (-not $base) { continue }
    $candidates = @(
      (Join-Path $base 'Microsoft Visual Studio\2022\Community\MSBuild\Current\Bin\MSBuild.exe'),
      (Join-Path $base 'Microsoft Visual Studio\2022\Professional\MSBuild\Current\Bin\MSBuild.exe'),
      (Join-Path $base 'Microsoft Visual Studio\2022\Enterprise\MSBuild\Current\Bin\MSBuild.exe'),
      (Join-Path $base 'Microsoft Visual Studio\2026\Community\MSBuild\Current\Bin\MSBuild.exe'),
      (Join-Path $base 'Microsoft Visual Studio\2026\Professional\MSBuild\Current\Bin\MSBuild.exe'),
      (Join-Path $base 'Microsoft Visual Studio\2026\Enterprise\MSBuild\Current\Bin\MSBuild.exe'),
      (Join-Path $base 'Microsoft Visual Studio\18\Community\MSBuild\Current\Bin\MSBuild.exe')
    )
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
  }
  throw 'MSBuild not found. Pass -MSBuild with the full path to MSBuild.exe.'
}

$msbuildExe = Find-MSBuild $MSBuild
Write-Host "MSBuild: $msbuildExe" -ForegroundColor Cyan

$target = if ($Rebuild) { 'Rebuild' } else { 'Build' }
foreach ($platform in 'x64', 'Win32') {
  Write-Host "Building Release Unicode | $platform ..." -ForegroundColor Cyan
  & $msbuildExe $vcxproj "/t:$target" /p:Configuration='Release Unicode' "/p:Platform=$platform" /m /v:minimal
  if ($LASTEXITCODE -ne 0) { throw "Build failed for $platform (exit $LASTEXITCODE)." }
}

$outputs = @(
  (Join-Path $repoRoot 'VC\NppTextFX.dll'),
  (Join-Path $repoRoot 'VC\NppTextFX64.dll')
)
foreach ($f in $outputs) {
  if (-not (Test-Path $f)) { throw "Build output missing: $f" }
  $item = Get-Item $f
  Write-Host ("{0}: {1} bytes, version {2}" -f $item.Name, $item.Length, $item.VersionInfo.FileVersion)
}
