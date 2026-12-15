# Update check and install for Exile Compass. Used by gearvag.ps1 (in background jobs) and by the tests.
# Only program files are replaced. Profiles, settings and logs are never touched, and the old files are kept in update-backup.
$script:UpdateFiles = 'gearvag.ps1', 'engine.lua', 'tema.ps1', 'update.ps1', 'version.txt'

function Test-UpdateUrl([string]$baseUrl) {
  # https only; plain http is allowed for a local test server and nothing else
  if ($baseUrl -notmatch '^(https://|http://127\.0\.0\.1[:/])') { throw "Refusing to update from $baseUrl" }
}

# the newest version number published, or $null when it cannot be read
function Get-LatestVersion([string]$baseUrl) {
  try {
    Test-UpdateUrl $baseUrl
    $raw = (Invoke-WebRequest -UseBasicParsing -Uri "$baseUrl/version.txt" -TimeoutSec 10).Content
    # a server without a content type answers with bytes instead of text
    $v = $(if ($raw -is [byte[]]) { [Text.Encoding]::UTF8.GetString($raw) } else { "$raw" }).Trim()
    if ($v -match '^\d+(\.\d+){1,3}$') { return $v }
  } catch {}
  $null
}

function Test-NewerVersion($current, $latest) {
  try { [version]"$latest" -gt [version]"$current" } catch { $false }
}

# downloads everything first and checks it; only then are the files replaced, so a bad download changes nothing
function Install-Update([string]$baseUrl, [string]$dest) {
  Test-UpdateUrl $baseUrl
  $tmp = Join-Path $env:TEMP "exile-compass-update-$([guid]::NewGuid().ToString('N'))"
  [void](New-Item -ItemType Directory -Force $tmp)
  try {
    foreach ($f in $script:UpdateFiles) {
      $target = Join-Path $tmp $f
      Invoke-WebRequest -UseBasicParsing -Uri "$baseUrl/$f" -OutFile $target -TimeoutSec 60
      $least = if ($f -eq 'version.txt') { 3 } else { 10 }
      if ((Get-Item -LiteralPath $target).Length -lt $least) { throw "$f came back empty" }
    }
    foreach ($f in 'gearvag.ps1', 'tema.ps1', 'update.ps1') {
      $err = $null
      [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $tmp $f), [ref]$null, [ref]$err)
      if ($err.Count) { throw "$f from the server is not valid" }
    }
    $ver = "$(Get-Content -LiteralPath (Join-Path $tmp 'version.txt') -TotalCount 1)".Trim()
    if ($ver -notmatch '^\d+(\.\d+){1,3}$') { throw 'version.txt from the server is not valid' }
    $bak = Join-Path $dest "update-backup\before-$ver"
    [void](New-Item -ItemType Directory -Force $bak)
    foreach ($f in $script:UpdateFiles) {
      $old = Join-Path $dest $f
      if (Test-Path -LiteralPath $old) { Copy-Item -LiteralPath $old -Destination $bak -Force }
    }
    foreach ($f in $script:UpdateFiles) { Copy-Item -LiteralPath (Join-Path $tmp $f) -Destination (Join-Path $dest $f) -Force }
    return 'ok'
  } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}
