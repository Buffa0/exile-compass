# Installs Exile Compass (by Buffa0) for the current user.
#   From a downloaded copy:  double-click Install.cmd
#   From the web (PowerShell): irm https://raw.githubusercontent.com/Buffa0/exile-compass/main/install.ps1 | iex
# If Path of Building (PoE2) is missing it offers to download the official installer from the
# Path of Building Community GitHub page, checks the download against GitHub's SHA-256 value and starts it.
param(
  [string]$Dest = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Exile Compass'),
  [string]$ShortcutDir = [Environment]::GetFolderPath('Desktop'),
  [string]$PobDir = (Join-Path $env:APPDATA 'Path of Building Community (PoE2)'),
  [switch]$NoStart,
  [switch]$Yes,      # do not ask before downloading Path of Building
  [switch]$DryRun    # show what would be downloaded, change nothing
)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Owner = 'Buffa0'; $Repo = 'exile-compass'; $Branch = 'main'
$files = 'gearvag.ps1', 'engine.lua', 'tema.ps1', 'update.ps1', 'version.txt', 'assets\exile-compass.ico'
$pobRepo = 'PathOfBuildingCommunity/PathOfBuilding-PoE2'

function Install-Pob {
  if (Test-Path (Join-Path $PobDir 'lua51.dll')) { Write-Host 'Path of Building (PoE2) found.' -ForegroundColor Green; return }
  Write-Host 'Path of Building (PoE2) is not installed. Exile Compass needs it for all its numbers.' -ForegroundColor Yellow
  $release = Invoke-RestMethod "https://api.github.com/repos/$pobRepo/releases/latest" -Headers @{ 'User-Agent' = 'exile-compass-installer' }
  $asset = @($release.assets | Where-Object { $_.name -eq 'PathOfBuildingCommunity-PoE2-Setup.exe' })[0]
  if (-not $asset) { throw "Could not find the installer on https://github.com/$pobRepo/releases. Install Path of Building (PoE2) from https://pathofbuilding.community and run this again." }
  $mb = [Math]::Round($asset.size / 1MB)
  Write-Host "Official installer: $($asset.name), version $($release.tag_name), $mb MB"
  Write-Host "Source: $($asset.browser_download_url)"
  if ($DryRun) { Write-Host 'Dry run: nothing downloaded.'; return }
  if (-not $Yes) {
    $answer = Read-Host 'Download and start it now? (y/N)'
    if ($answer -notmatch '^(y|yes)$') { throw 'Install Path of Building (PoE2) from https://pathofbuilding.community and run this again.' }
  }
  $file = Join-Path $env:TEMP $asset.name
  Write-Host "Downloading $mb MB, this can take a few minutes..."
  $ProgressPreference = 'SilentlyContinue'
  Invoke-WebRequest $asset.browser_download_url -OutFile $file -UseBasicParsing
  $want = ([string]$asset.digest) -replace '^sha256:', ''
  $got = (Get-FileHash $file -Algorithm SHA256).Hash
  if ($want -and $got -ne $want) { Remove-Item $file -Force; throw 'The downloaded file does not match the checksum on GitHub. It was deleted.' }
  Write-Host 'Checksum OK. Starting the Path of Building installer, finish it and come back here.'
  Start-Process $file -Wait
  Remove-Item $file -Force -ErrorAction SilentlyContinue
  if (-not (Test-Path (Join-Path $PobDir 'lua51.dll'))) {
    Write-Host 'Path of Building is installed but not set up yet. Open it once, log in under Import/Export Build and run this installer again.' -ForegroundColor Yellow
    throw 'Path of Building (PoE2) has not been started yet.'
  }
}

function Get-Source {
  $here = $PSScriptRoot
  if ($here -and -not ($files | Where-Object { -not (Test-Path (Join-Path $here $_)) })) { return $here }
  if (-not $Owner) { throw 'The program files are missing next to this script. Unpack the whole download first.' }
  $zip = Join-Path $env:TEMP 'gearvag-download.zip'
  $out = Join-Path $env:TEMP 'gearvag-download'
  if (Test-Path $out) { Remove-Item $out -Recurse -Force }
  Write-Host "Downloading Exile Compass from github.com/$Owner/$Repo ..."
  $ProgressPreference = 'SilentlyContinue'
  Invoke-WebRequest "https://github.com/$Owner/$Repo/archive/refs/heads/$Branch.zip" -OutFile $zip -UseBasicParsing
  Expand-Archive $zip $out -Force
  Remove-Item $zip -Force
  $dir = @(Get-ChildItem $out -Directory)[0].FullName
  foreach ($f in $files) { if (-not (Test-Path (Join-Path $dir $f))) { throw "$f is missing in the download." } }
  $dir
}

try {
  Install-Pob
  if ($DryRun) { return }
  $src = Get-Source
  [void](New-Item -ItemType Directory -Force $Dest)
  # a previous version is saved before it is overwritten
  if (Test-Path (Join-Path $Dest 'gearvag.ps1')) {
    $old = Join-Path $Dest "version-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    [void](New-Item -ItemType Directory $old)
    foreach ($f in $files) {
      if (Test-Path (Join-Path $Dest $f)) {
        [void](New-Item -ItemType Directory -Force (Split-Path (Join-Path $old $f)))
        Copy-Item (Join-Path $Dest $f) (Join-Path $old $f)
      }
    }
  }
  foreach ($f in $files) {
    [void](New-Item -ItemType Directory -Force (Split-Path (Join-Path $Dest $f)))
    Copy-Item (Join-Path $src $f) (Join-Path $Dest $f) -Force
    Unblock-File (Join-Path $Dest $f)
  }
  $link = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $ShortcutDir 'Exile Compass.lnk'))
  # conhost --headless: Windows Terminal otherwise shows an extra console window even with -WindowStyle Hidden
  $link.TargetPath = "$env:SystemRoot\System32\conhost.exe"
  $link.IconLocation = "$(Join-Path $Dest 'assets\exile-compass.ico'),0"
  $link.Arguments = "--headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File `"$(Join-Path $Dest 'gearvag.ps1')`""
  $link.WorkingDirectory = $Dest
  $link.Save()
  Write-Host "Done. Exile Compass is in $Dest and has a shortcut on the desktop." -ForegroundColor Green
  if (-not $NoStart) { Start-Process (Join-Path $ShortcutDir 'Exile Compass.lnk') }
} catch {
  Write-Host "Installation failed: $($_.Exception.Message)" -ForegroundColor Red
  exit 1
}
