$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$buildRoot = if (Test-Path 'C:\dev\netfelix-documents\visual-installer\src-tauri\Cargo.toml') { 'C:\dev\netfelix-documents' } else { $projectRoot }
$cargo = Join-Path $env:USERPROFILE '.cargo\bin\cargo.exe'
$iscc = Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'
$env:CARGO_TARGET_DIR = 'C:\dev\netfelix-installer-target'

if (-not (Test-Path $cargo)) { throw 'No se encontró Cargo/Rust.' }
if (-not (Test-Path $iscc)) { throw 'No se encontró Inno Setup 6.' }

Push-Location $buildRoot
try {
  & $iscc 'installer\netfelix.iss' | Select-Object -Last 4
  if ($LASTEXITCODE -ne 0) { throw 'Falló la compilación del instalador base.' }

  & $cargo build --release --manifest-path 'visual-installer\src-tauri\Cargo.toml'
  if ($LASTEXITCODE -ne 0) { throw 'Falló la compilación de la interfaz Tauri.' }

  $payload = Join-Path $buildRoot 'visual-installer\launcher\payload'
  Copy-Item (Join-Path $env:CARGO_TARGET_DIR 'release\netfelix-visual-setup.exe') (Join-Path $payload 'netfelix-visual-setup.exe') -Force

  & $cargo build --release --manifest-path 'visual-installer\launcher\Cargo.toml'
  if ($LASTEXITCODE -ne 0) { throw 'Falló la compilación del lanzador.' }

  $output = Join-Path $buildRoot 'dist\Netfelix-Instalador-Netsy-0.1.0.exe'
  Copy-Item (Join-Path $env:CARGO_TARGET_DIR 'release\netfelix-installer.exe') $output -Force
  Write-Host "Instalador visual listo: $output"
} finally {
  Pop-Location
}
