param(
  [string]$Dest = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Gearvag'),
  [string]$ShortcutDir = [Environment]::GetFolderPath('Desktop'),
  [switch]$NoStart
)
$ErrorActionPreference = 'Stop'
$files = 'gearvag.ps1', 'engine.lua', 'tema.ps1'
try {
  if (-not (Test-Path "$env:APPDATA\Path of Building Community (PoE2)\lua51.dll")) {
    Write-Host 'Path of Building (PoE2) is missing.' -ForegroundColor Yellow
    Write-Host 'Get it at https://pathofbuilding.community, install it and run Install.cmd again.'
    exit 1
  }
  foreach ($f in $files) { if (-not (Test-Path (Join-Path $PSScriptRoot $f))) { throw "$f is missing. Unpack the whole zip file first." } }
  [void](New-Item -ItemType Directory -Force $Dest)
  # a previous version is saved before it is overwritten
  if (Test-Path (Join-Path $Dest 'gearvag.ps1')) {
    $old = Join-Path $Dest "version-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    [void](New-Item -ItemType Directory $old)
    foreach ($f in $files) { if (Test-Path (Join-Path $Dest $f)) { Copy-Item (Join-Path $Dest $f) $old } }
  }
  foreach ($f in $files) {
    Copy-Item (Join-Path $PSScriptRoot $f) $Dest -Force
    Unblock-File (Join-Path $Dest $f)
  }
  $link = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $ShortcutDir 'Gearvag.lnk'))
  $link.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
  $link.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $Dest 'gearvag.ps1')`""
  $link.WorkingDirectory = $Dest
  $link.Save()
  Write-Host "Done. Gearvag is in $Dest and has a shortcut on the desktop." -ForegroundColor Green
  if (-not $NoStart) { Start-Process (Join-Path $ShortcutDir 'Gearvag.lnk') }
} catch {
  Write-Host "Installation failed: $($_.Exception.Message)" -ForegroundColor Red
  exit 1
}
