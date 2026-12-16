# Simple tests for Gearvag. Run: powershell -NoProfile -STA -ExecutionPolicy Bypass -File tests\run-tests.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$script:fail = 0; $script:pass = 0
function Invoke-App([string]$call, [string]$arg = '') {
  # runs in its own process with a time limit, so that a fault cannot make the test hang
  $out = Join-Path $env:TEMP "gv-test-$([guid]::NewGuid().ToString('N')).txt"
  $argText = ($arg -replace '"', '\"')
  $proc = Start-Process powershell -PassThru -WindowStyle Hidden -RedirectStandardOutput $out -ArgumentList '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $root 'gearvag.ps1')`"", '-TestCall', "`"$call`"", '-TestArg', "`"$argText`"", '-TestFixture', "`"$(Join-Path $PSScriptRoot 'fixtures')`""
  if (-not $proc.WaitForExit(90000)) { Stop-Process -Id $proc.Id -Force; "TIMEOUT after 90 s" ; return }
  if (Test-Path $out) { ((Get-Content $out -Raw -Encoding UTF8) -replace "\r", ""); Remove-Item $out -Force }
}
function Assert-Lines($name, $out, $pattern) {
  if ($out -match "(?m)$pattern") { $script:pass++; "PASS $name" } else { $script:fail++; "FAIL $name (not found: $pattern)`n$out" }
}
function Assert-NoLines($name, $out, $pattern) {
  if ($out -notmatch "(?m)$pattern") { $script:pass++; "PASS $name" } else { $script:fail++; "FAIL $name (found unwanted: $pattern)`n$out" }
}

Assert-Lines 'Load loads the test character' (Invoke-App 'Character') '^INFO\ttop\tLevel\t\d+'


# ---- Minion counts: supports that raise a limit (Overabundance) are added to the number on the gem ----
$sum = Invoke-App 'Summons' '@fixture\skills.json'
Assert-Lines 'Overabundance I gives one extra Ravenous Swarm' $sum 'Ravenous Swarm=5'
Assert-Lines 'A skill without a limit support keeps its count' $sum 'Wolf Pack=4'

# ---- Now: skipped steps, what is coming up, and advice that lowers the damage ----
$guide = Join-Path $PSScriptRoot 'fixtures\guide.build'
$next = Join-Path $PSScriptRoot 'fixtures\next.build'
$team = 'SetCounts=Ravenous Swarm=5|Wolf Pack=4|Skeletal Warrior=2'
$missed = Invoke-App "$team;MissedSteps=$guide" ''
Assert-Lines 'Skipped guide steps are shown as one group, with DPS from and to' $missed '^MISSED\t47\t48\t2\t[1-9]\d*\t[1-9]\d*$'
Assert-NoLines 'Steps that simply come later are not called skipped' $missed '\t53\t'
Assert-NoLines 'Without a guide nothing is skipped' (Invoke-App 'MissedSteps=' '') 'MISSED'
Assert-Lines 'The skipped steps are only tried, not taken' (Invoke-App "MissedSteps=$guide;NextPassives=$guide" '') 'guide step #47'
$soon = Invoke-App "ComingUp=$guide|$next|60|54" ''
Assert-Lines 'Six levels before: the next part of the guide' $soon '^STAGE\t60$'
Assert-Lines 'Spirit that is lost when the guide replaces a unique' $soon '^SPIRIT\t100\tEnfolding Dawn\tSleek Jacket$'
Assert-Lines 'Third ascendancy with the level it needs' $soon '^ASC\t3\t.+\t60\t3$'
$early = Invoke-App "ComingUp=$guide|$next|60|53" ''
Assert-NoLines 'Seven levels before: nothing yet' $early '^(STAGE|SPIRIT|ASC)\t'
$check = Invoke-App "$team;AdviceCheck=$guide|54" ''
Assert-Lines 'A swap names what goes in, what goes out, and DPS from and to' $check '^CHECK\tRavenous Swarm\tRage III\tOverabundance I\t[1-9]\d*\t[1-9]\d*$'
$kept = Invoke-App "$team;AdviceCheck=$guide|54;Advise=Campaign Minions|1|$guide|54" ''
Assert-Lines 'The gems are only tried, not swapped' $kept 'Ravenous Swarm: add Rage III'

Assert-Lines 'The group is found at once, before the DPS is worked out' (Invoke-App "MissedSteps=$guide|quick" '') '^MISSED\t47\t48\t2$'
Assert-Lines 'The advice is checked one skill at a time' (Invoke-App "$team;AdviceCheck=$guide|54|1" '') '^CHECK\t[^\n]*\s*$'
Assert-Lines 'The check says when there are no more skills' (Invoke-App "AdviceCheck=$guide|54|99" '') '^END$'
Assert-Lines 'The third ascendancy in the to-do list says what it needs' $kept 'Ascendancy 3: .+ Needs a Djinn Barya with area level 60 or higher'

# ---- Task 2: the guide drives the advice ----
$guide = Join-Path $PSScriptRoot 'fixtures\guide.build'
$adv = Invoke-App 'Advise' "Campaign Minions|1|$guide"
Assert-NoLines 'No old advice about Corrosion' $adv 'Corrosion'
Assert-NoLines 'No warnings about nodes missing from the tree' $adv 'not found in PoB'
Assert-Lines 'Wild Protector is taken' $adv '^ADVICE\tok\tAscendancy\tWild Protector'
Assert-Lines 'The Natural Order is taken' $adv '^ADVICE\tok\tAscendancy\tThe Natural Order'
Assert-Lines 'Upcoming changes are shown with level' $adv '^ADVICE\tnext\tNext up\t.*\(from level \d+\)'
Assert-NoLines 'A full group says which support to swap, not the same count twice' $adv 'the guide has (\d+) supports, you have \1\)'
$none = Invoke-App 'Advise' 'Campaign Minions|1|'
Assert-Lines 'Without a guide: one "none" line' $none '^ADVICE\tnone\t'
Assert-NoLines 'Without a guide: no skill advice' $none '^ADVICE\t\w+\tSkills\t'
Assert-NoLines 'Without a guide: no ascendancy advice' $none '^ADVICE\t\w+\tAscendancy\t'
$low = Invoke-App 'Advise' "Campaign Minions|1|$guide|1"
$high = Invoke-App 'Advise' "Campaign Minions|1|$guide|100"
Assert-Lines 'Level 1 gives skill advice (first interval)' $low '^ADVICE\t\w+\tSkills\t'
Assert-Lines 'Level 100 gives skill advice (last interval)' $high '^ADVICE\t\w+\tSkills\t'

# ---- Task 3: supports with tier ----
Assert-Lines 'Feeding Frenzy I is level 3' (Invoke-App 'SupportTier' 'Feeding Frenzy I') '^3\s*$'
Assert-Lines 'Maim is level 2' (Invoke-App 'SupportTier' 'Maim') '^2\s*$'
Assert-Lines 'Level 100 includes Skeletal Cleric (only in the last interval)' $high 'Skeletal Cleric'
Assert-Lines 'Missing support is shown with tier' $high '^ADVICE\ttodo\tSkills\t.+: add .+ \(level \d\)'
$skillRows = @(($high -split "`n") | Where-Object { $_ -match '^ADVICE\t(ok|todo)\tSkills\t' })
if ($skillRows.Count -eq @($skillRows | Select-Object -Unique).Count) { $script:pass++; "PASS No duplicate skill lines" } else { $script:fail++; "FAIL No duplicate skill lines" }

# ---- Task 4: skeletons automatically ----
$fit1 = Invoke-App 'SkeletonFit' "67|Skeletal Sniper=41|Skeletal Warrior=38"
Assert-Lines 'Free Spirit 67: 1 Sniper' $fit1 '^FIT\tSkeletal Sniper\t1$'
Assert-Lines 'Free Spirit 67: 0 Warrior (26 left)' $fit1 '^FIT\tSkeletal Warrior\t0$'
$fit2 = Invoke-App 'SkeletonFit' "150|Skeletal Warrior=38|Skeletal Sniper=41"
Assert-Lines 'Free Spirit 150: 3 Snipers even when Warrior is first in the list' $fit2 '^FIT\tSkeletal Sniper\t3$'
Assert-Lines 'Free Spirit 150: 0 Warrior' $fit2 '^FIT\tSkeletal Warrior\t0$'
$fit3 = Invoke-App 'SkeletonFit' "-10|Skeletal Sniper=41|Skeletal Warrior=38"
Assert-Lines 'Negative free Spirit: 0 Sniper' $fit3 '^FIT\tSkeletal Sniper\t0$'
Assert-Lines 'Negative free Spirit: 0 Warrior' $fit3 '^FIT\tSkeletal Warrior\t0$'
$fit4 = Invoke-App 'SkeletonFit' "100|Skeletal Sniper=41|Skeletal Warrior=0"
Assert-Lines 'Cost 0 gives 0 (no division by zero)' $fit4 '^FIT\tSkeletal Warrior\t0$'
Assert-Lines 'The rest is filled with Warrior when Sniper does not take everything (100 Spirit, Sniper 60)' (Invoke-App 'SkeletonFit' "100|Skeletal Sniper=60|Skeletal Warrior=38") '^FIT\tSkeletal Warrior\t1$'

# ---- Task 5: act from the game log ----
# (the lines follow the format the program already reads: Generating level N area "ID" ...)
function Act($lines) { "$(Invoke-App 'ActFromLog' ($lines -join '|'))".Trim() }
$g = { param($n, $id) "2026/12/15 10:00:00 1 abc [INFO Client 1] Generating level $n area ""$id"" with seed 1" }
Assert-Lines 'Act 1 gives index 0' (Act @(& $g 3 'G1_3')) '^0$'
Assert-Lines 'Act 3 gives index 2' (Act @(& $g 25 'G3_2')) '^2$'
Assert-Lines 'Act 6 gives index 5' (Act @(& $g 45 'G6_1')) '^5$'
Assert-Lines 'The highest act wins when the log shows several' (Act @((& $g 3 'G1_1'), (& $g 25 'G3_2'), (& $g 10 'G2_town'))) '^2$'
Assert-Lines 'A map area gives Endgame (index 6)' (Act @(& $g 65 'MapAugury')) '^6$'
Assert-Lines 'Hideout changes nothing' (Act @(& $g 1 'HideoutBestiary')) '^$'
Assert-Lines 'Unknown area name changes nothing' (Act @(& $g 5 'Xyzzy_7')) '^$'
Assert-Lines 'Empty log changes nothing' (Act @('')) '^$'
Assert-Lines 'Act area and map in the same log: the act does not count, the map wins' (Act @((& $g 3 'G1_1'), (& $g 65 'MapAugury'))) '^6$'
Assert-Lines 'An old map followed by act 4 areas gives act 4, not Endgame' (Act @((& $g 65 'MapAugury'), (& $g 50 'G4_2_2'), (& $g 53 'G4_town'))) '^3$'
Assert-Lines 'After the map the highest act counts, a lower act does not pull it down' (Act @((& $g 65 'MapAugury'), (& $g 50 'G4_2_2'), (& $g 30 'G2_1'))) '^3$'

# ---- Task 6: next passives ----
$guideArg = $guide
$full = Invoke-App "PowerAll=300;NextPassives=$guideArg" ''
Assert-Lines 'Guide line: a node that is not taken, with points' $full '^PASSIVE\t(guide|both)\t.+\t(\d+|\?)\t'
Assert-NoLines 'Already taken nodes are not shown' $full '\t(Bond of the Mamba|Easy Going|Trusted Kinship)\t'
Assert-Lines 'Computed line with an integer in points (at least 1)' $full '^PASSIVE\t(calc|both)\t.+\t[1-9]\d*\t'
Assert-NoLines 'No wait line when the calculation is done' $full '^PASSIVE\twait'
$calcOnly = Invoke-App "PowerAll=300;NextPassives=" ''
Assert-Lines 'Without a guide: computed lines exist' $calcOnly '^PASSIVE\tcalc\t'
Assert-NoLines 'Without a guide: no guide lines' $calcOnly '^PASSIVE\t(guide|both)\t'
$mid = Invoke-App "PowerStep=;Load=@fixture\gubbe.xml|0|000|0;NextPassives=$guideArg" ''
Assert-Lines 'New character mid-calculation: waits' $mid '^PASSIVE\twait'
Assert-NoLines 'New character mid-calculation: no old result' $mid '^PASSIVE\t(calc|both)\t'

# ---- Task 7: any character ----
Assert-Lines 'The minion build is recognized' (Invoke-App 'IsMinionBuild' '') '^YES$'
$bare = Join-Path $env:TEMP 'gv-no-skills.xml'
$xml = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'fixtures\gubbe.xml'), [Text.Encoding]::UTF8)
$stripped = ([regex]::Replace([regex]::Replace($xml, '(?s)<Skill\s.*?</Skill>', ''), '(?s)<Item\s.*?</Item>', '')) -replace ' nodes="[^"]*"', ' nodes=""'
[IO.File]::WriteAllText($bare, $stripped, (New-Object Text.UTF8Encoding $false))
Assert-Lines 'A character without skills is not a minion build' (Invoke-App "Load=$bare|0|000|0;IsMinionBuild=" '') '^NO$'
Assert-Lines 'A character without skills: the Character view still works' (Invoke-App "Load=$bare|0|000|0;Character=" '') '^INFO\ttop\tLevel\t\d+'
Remove-Item $bare -Force -ErrorAction SilentlyContinue
# ---- Task 8: attack builds (skills marked "Include in Full DPS" in PoB) ----
$plain = Invoke-App 'Attack' ''
Assert-Lines 'No skill marked: DPS of the main skill' $plain '^ATTACK\tmain\t\d+\t.+'
Assert-NoLines 'No skill marked: no skill rows' $plain '^SKILL\t'
$marked = Join-Path $env:TEMP 'gv-marked.xml'
$xml2 = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'fixtures\gubbe.xml'), [Text.Encoding]::UTF8)
$xml2 = ([regex]'includeInFullDPS="false"').Replace($xml2, 'includeInFullDPS="true"', 2)
[IO.File]::WriteAllText($marked, $xml2, (New-Object Text.UTF8Encoding $false))
$full = Invoke-App "Load=$marked|0|000|0;Attack=" ''
Assert-Lines 'Skills marked: Full DPS total' $full '^ATTACK\tfull\t[1-9]\d*$'
Assert-Lines 'Skills marked: one row per skill' $full '^SKILL\t.+\t[1-9]\d*$'
Remove-Item $marked -Force -ErrorAction SilentlyContinue
# ---- Task 9: choose the Full DPS skills in the program ----
$list = Invoke-App 'SkillList' ''
Assert-Lines 'SkillList lists the real skills' $list '^SKILLGROUP\t.+\t[01]$'
$pick = (($list -split "`n" | Where-Object { $_ -match '^SKILLGROUP\t' })[0] -split "`t")[1]
$one = Invoke-App "SetFullDps=$pick;Attack=" ''
Assert-Lines 'Picking one skill gives Full DPS' $one '^ATTACK\tfull\t[1-9]\d*$'
Assert-Lines 'Picking one skill: only that skill is listed' $one "^SKILL\t$([regex]::Escape($pick))( x\d+)?\t"
$none = Invoke-App "SetFullDps=-;Attack=" ''
Assert-Lines 'Picking no skill falls back to the main skill' $none '^ATTACK\tmain\t'
# ---- Task 10: renew the saved login without opening PoB (against a local fake token service, never the real one) ----
$settings = Join-Path $env:TEMP 'gv-settings.xml'
Remove-Item "$settings*" -Force -ErrorAction SilentlyContinue
[IO.File]::WriteAllText($settings, '<PathOfBuilding><Misc lastToken="oldtoken" lastRefreshToken="oldrefresh" tokenExpiry="100" other="keep"/></PathOfBuilding>', (New-Object Text.UTF8Encoding $false))
$port = 18000 + (Get-Random -Maximum 1000)
$server = Start-Job -ArgumentList $port -ScriptBlock {
  param($p)
  $l = New-Object Net.HttpListener; $l.Prefixes.Add("http://127.0.0.1:$p/"); $l.Start()
  $c = $l.GetContext()
  $sent = (New-Object IO.StreamReader $c.Request.InputStream).ReadToEnd()
  $bytes = [Text.Encoding]::UTF8.GetBytes('{"access_token":"newtoken","refresh_token":"newrefresh","expires_in":36000}')
  $c.Response.ContentType = 'application/json'; $c.Response.OutputStream.Write($bytes, 0, $bytes.Length); $c.Response.Close(); $l.Stop()
  $sent
}
Start-Sleep -Seconds 2
$renew = Invoke-App 'Refresh' "$settings|http://127.0.0.1:$port/"
Assert-Lines 'Refresh renews the login' $renew '^ok$'
$after = [IO.File]::ReadAllText($settings)
Assert-Lines 'Refresh saves the new access token' $after 'lastToken="newtoken"'
Assert-Lines 'Refresh saves the new refresh token' $after 'lastRefreshToken="newrefresh"'
Assert-NoLines 'Refresh sets a new expiry' $after 'tokenExpiry="100"'
Assert-Lines 'Refresh leaves other settings alone' $after 'other="keep"'
Assert-Lines 'Refresh keeps a copy of the old file' ([IO.File]::ReadAllText("$settings.exile-compass.bak")) 'lastToken="oldtoken"'
$sentBody = (Receive-Job $server -Wait -AutoRemoveJob) -join ''
Assert-Lines 'Refresh asks for the token the way PoB does' $sentBody '^client_id=pob&grant_type=refresh_token&refresh_token=oldrefresh$'
Remove-Item "$settings*" -Force -ErrorAction SilentlyContinue
# ---- Task 11: update check and install (against a local fake server, never the real one) ----
. (Join-Path $root 'update.ps1')
$srv = Join-Path $env:TEMP "gv-update-srv-$(Get-Random)"; $app = Join-Path $env:TEMP "gv-update-app-$(Get-Random)"
New-Item -ItemType Directory -Force $srv, $app | Out-Null
foreach ($f in 'gearvag.ps1', 'engine.lua', 'tema.ps1', 'update.ps1') { Set-Content (Join-Path $srv $f) "# new version of $f, long enough to count" }
New-Item -ItemType Directory -Force (Join-Path $srv 'assets') | Out-Null
$ico = [byte[]](0, 0, 1, 0, 1, 0) + [byte[]](1..40); [IO.File]::WriteAllBytes((Join-Path $srv 'assets\exile-compass.ico'), $ico)
Set-Content (Join-Path $srv 'version.txt') '9.9.9'
foreach ($f in 'gearvag.ps1', 'engine.lua', 'tema.ps1', 'update.ps1', 'version.txt') { Set-Content (Join-Path $app $f) "OLD $f" }
Set-Content (Join-Path $app 'antal.txt') 'keep me'
$uport = 19000 + (Get-Random -Maximum 900)
$usrv = Start-Job -ArgumentList $uport, $srv -ScriptBlock {
  param($p, $dir)
  $l = New-Object Net.HttpListener; $l.Prefixes.Add("http://127.0.0.1:$p/"); $l.Start()
  while ($l.IsListening) {
    try { $c = $l.GetContext() } catch { break }
    $path = Join-Path $dir $c.Request.Url.AbsolutePath.TrimStart('/')
    if (Test-Path -LiteralPath $path) { $b = [IO.File]::ReadAllBytes($path); $c.Response.OutputStream.Write($b, 0, $b.Length) } else { $c.Response.StatusCode = 404 }
    $c.Response.Close()
  }
}
Start-Sleep -Seconds 2
$base = "http://127.0.0.1:$uport"
$script:fail += 0
function Assert-True($name, $cond) { if ($cond) { $script:pass++; "PASS $name" } else { $script:fail++; "FAIL $name" } }
Assert-True 'Update check reads the newest version' ((Get-LatestVersion $base) -eq '9.9.9')
Assert-True 'A higher version counts as newer' (Test-NewerVersion '1.1.0' '9.9.9')
Assert-True 'The same version is not newer' (-not (Test-NewerVersion '1.1.0' '1.1.0'))
Assert-True 'An unreadable version is never newer' (-not (Test-NewerVersion '1.1.0' 'banana'))
Assert-True 'Update check returns nothing when the server has no answer' ($null -eq (Get-LatestVersion "http://127.0.0.1:$($uport + 1)"))
Assert-True 'Update refuses a plain http address on the internet' ($null -eq (Get-LatestVersion 'http://example.com'))
# a broken download changes nothing
Set-Content (Join-Path $srv 'gearvag.ps1') 'function { broken ('
$broke = try { Install-Update $base $app; 'installed' } catch { 'refused' }
Assert-True 'A broken download is refused' ($broke -eq 'refused')
Assert-True 'A refused update leaves the old program alone' ((Get-Content (Join-Path $app 'gearvag.ps1') -Raw) -match 'OLD gearvag.ps1')
Set-Content (Join-Path $srv 'gearvag.ps1') "# new version of gearvag.ps1, long enough to count"
# an icon file that is not an icon is refused like any other broken file
Set-Content (Join-Path $srv 'assets\exile-compass.ico') '<html>not an icon, only a web page</html>'
$broke = try { Install-Update $base $app; 'installed' } catch { 'refused' }
Assert-True 'A broken icon is refused' ($broke -eq 'refused' -and (Get-Content (Join-Path $app 'engine.lua') -Raw) -match 'OLD engine.lua')
$bad = try { Get-MissingIcon $base $app; 'no error' } catch { "$_" }
Assert-True 'A broken icon is not saved on its own either' ($bad -eq 'no error' -and -not (Test-Path (Join-Path $app 'assets\exile-compass.ico')))
[IO.File]::WriteAllBytes((Join-Path $srv 'assets\exile-compass.ico'), $ico)
Assert-True 'A good download installs' ((Install-Update $base $app) -eq 'ok')
Assert-True 'The program files are replaced' ((Get-Content (Join-Path $app 'engine.lua') -Raw) -match 'new version of engine.lua')
Assert-True 'The old files are kept in a backup' ((Get-Content (Join-Path $app 'update-backup\before-9.9.9\engine.lua') -Raw) -match 'OLD engine.lua')
$icoApp = Join-Path $app 'assets\exile-compass.ico'
Assert-True 'The update brings the icon' ((Test-Path $icoApp) -and (Get-Item $icoApp).Length -eq $ico.Length)
# the updater in 1.2.0 does not know about the icon, so the program fetches it when it is missing
Remove-Item (Join-Path $app 'assets') -Recurse -Force -ErrorAction SilentlyContinue
try { Get-MissingIcon $base $app } catch { }
Assert-True 'A missing icon is fetched' ((Test-Path $icoApp) -and (Get-Item $icoApp).Length -eq $ico.Length)
Assert-True 'Your own files are not touched' ((Get-Content (Join-Path $app 'antal.txt') -Raw) -match 'keep me')
Stop-Job $usrv; Remove-Job $usrv -Force
Remove-Item $srv, $app -Recurse -Force -ErrorAction SilentlyContinue
# ---- Task 12: downloaded .build files are found and added ----
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'gearvag.ps1'), [ref]$null, [ref]$null)
foreach ($fn in $ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'Find-NewBuilds', 'Add-BuildFiles', 'Get-BuildTarget', 'Get-GuideName' }, $false)) { . ([scriptblock]::Create($fn.Extent.Text)) }
$box = Join-Path $env:TEMP "gv-dl-$([guid]::NewGuid().ToString('N'))"; $dl = "$box\Downloads"; $bp = "$box\BuildPlanner"
[void](New-Item -ItemType Directory $dl, $bp)
$g = '{"name":"x","passives":[]}'
Set-Content "$dl\My Guide 1 Start.build" $g
Set-Content "$dl\other.build" 'not a build guide'
Set-Content "$dl\readme.txt" $g
$found = @(Find-NewBuilds $dl $bp @())
Assert-True 'A downloaded guide is found, other files are not' ($found.Count -eq 1 -and $found[0].file -eq 'My Guide 1 Start.build' -and -not $found[0].update)
Assert-True 'A file you said no to is not asked about again' (@(Find-NewBuilds $dl $bp @($found[0].key)).Count -eq 0)
$name = Add-BuildFiles $found $bp
Assert-True 'Adding copies the file and keeps the download' ($name -eq 'My Guide' -and (Test-Path "$bp\My Guide 1 Start.build") -and (Test-Path "$dl\My Guide 1 Start.build"))
Assert-True 'A guide that is already added is not offered' (@(Find-NewBuilds $dl $bp @()).Count -eq 0)
Set-Content "$dl\My Guide 1 Start (1).build" '{"name":"x","passives":[1]}'
(Get-Item "$dl\My Guide 1 Start (1).build").LastWriteTime = (Get-Date).AddMinutes(5)
$upd = @(Find-NewBuilds $dl $bp @())
Assert-True 'A newer download of the same guide is offered as an update' ($upd.Count -eq 1 -and $upd[0].update -and $upd[0].file -eq 'My Guide 1 Start.build')
[void](Add-BuildFiles $upd $bp)
Assert-True 'The update replaces the guide without a second copy' (@(Get-ChildItem $bp).Count -eq 1 -and (Get-Content "$bp\My Guide 1 Start.build" -Raw) -match '\[1\]')
Assert-True 'Nothing is found without a Downloads folder' (@(Find-NewBuilds "$box\nothing" $bp @()).Count -eq 0)
Remove-Item $box -Recurse -Force
foreach ($fn in $ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'Get-ItemWhy', 'Get-BestSlot' }, $false)) { . ([scriptblock]::Create($fn.Extent.Text)) }
Assert-True 'A weak slot is explained in full on the Now tab' ((Get-ItemWhy 'gives only 9 % survivability compared with an empty slot') -match '^Compared with an empty slot, what you wear there gives only 9 % survivability\. A better one helps\.$')
$two = "SLOT`tRing 1`tThe Burrower`nVERDICT`tmixed`t0`t1`t0`nSLOT`tRing 2`tDusk Spiral`nVERDICT`tsame`t0`t0`t0"
Assert-True 'Two rings: the closest one is named' ((Get-BestSlot $two) -match '^Closest to worth it: Ring 1, in place of The Burrower')
Assert-True 'One slot gives no pick line' ($null -eq (Get-BestSlot "SLOT`tHelmet`tX`nVERDICT`ttake`t5`t5`t0"))

# ---- Task 13: status line and Pain Offering bar ----
foreach ($fn in $ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'Format-Ago', 'Format-Change' }, $false)) { . ([scriptblock]::Create($fn.Extent.Text)) }
Assert-True 'Under a minute is just now' ((Format-Ago ([TimeSpan]::FromSeconds(59))) -eq 'just now')
Assert-True 'Minutes are counted whole' ((Format-Ago ([TimeSpan]::FromSeconds(179))) -eq '2 min ago')
Assert-True 'Long ago is in hours' ((Format-Ago ([TimeSpan]::FromMinutes(125))) -eq '2 h ago')
$up = Format-Change 'DPS' 100 108; $down = Format-Change 'Def' 100 97
Assert-True 'A rise is shown with arrow and percent' ($up.text -eq "DPS $([char]0x25B2) 8 %" -and $up.way -eq 1)
Assert-True 'A fall is shown with arrow and percent' ($down.text -eq "Def $([char]0x25BC) 3 %" -and $down.way -eq -1)
Assert-True 'No change says unchanged' ((Format-Change 'Def' 100 100).text -eq 'Def unchanged')
Assert-True 'A very small change is not shown as 0 %' ((Format-Change 'DPS' 1000 1002).text -eq "DPS $([char]0x25B2) <1 %")
Assert-True 'A missing number gives nothing' ($null -eq (Format-Change 'DPS' 0 100))
Assert-Lines 'The engine gives the effective hit pool' (Invoke-App 'Ehp') '^[1-9]\d*\s*$'

"`n$script:pass PASS, $script:fail FAIL"
if ($script:fail) { exit 1 }
