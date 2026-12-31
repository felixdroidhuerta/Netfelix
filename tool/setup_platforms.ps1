$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  throw 'Flutter no está en PATH. Instala Flutter y vuelve a ejecutar este script.'
}

flutter create --project-name netfelix --platforms windows .
if ($LASTEXITCODE -ne 0) { throw 'flutter create falló.' }

$manifestPath = Join-Path (Get-Location) 'android/app/src/main/AndroidManifest.xml'
$manifest = Get-Content -LiteralPath $manifestPath -Raw
if ($manifest -notmatch 'android.permission.INTERNET') {
  $manifest = $manifest.Replace('<application', '<uses-permission android:name="android.permission.INTERNET" />' + "`n    " + '<uses-feature android:name="android.hardware.touchscreen" android:required="false" />' + "`n    " + '<application')
}
if ($manifest -notmatch 'LEANBACK_LAUNCHER') {
  $manifest = $manifest.Replace('<category android:name="android.intent.category.LAUNCHER"/>', '<category android:name="android.intent.category.LAUNCHER"/>' + "`n                " + '<category android:name="android.intent.category.LEANBACK_LAUNCHER"/>')
}
Set-Content -LiteralPath $manifestPath -Value $manifest -Encoding utf8

flutter pub get
if ($LASTEXITCODE -ne 0) { throw 'flutter pub get falló.' }
Write-Host 'Proyecto preparado para Windows y Android TV.'

