# Felles hjelpefunksjoner for run.ps1 og modulene. Dot-sources av run.ps1 (og av testene).
# Skrevet for Windows PowerShell 5.1, virker også i PowerShell 7.

$UA = "Eirahub-windows-scripts"

# --- Stier ---
# WS_LOCALAPPDATA, WS_APPDATA og WS_USERPROFILE overstyrer brukerens mapper (brukes av testene).
$WS_LOCAL = if ($env:WS_LOCALAPPDATA) { $env:WS_LOCALAPPDATA } else { $env:LOCALAPPDATA }
$WS_ROAMING = if ($env:WS_APPDATA) { $env:WS_APPDATA } else { $env:APPDATA }
$WS_PROFILE = if ($env:WS_USERPROFILE) { $env:WS_USERPROFILE } else { $env:USERPROFILE }
$WS_INSTALL = Join-Path $WS_LOCAL "windows-scripts"                 # installmappen
$WS_LOG = Join-Path $WS_INSTALL "windows-scripts.log"
$WS_LOCAL_CONFIG = Join-Path $WS_INSTALL "config.local.ps1"
$WS_STATE = Join-Path $WS_INSTALL "tilstand"                         # ETag, klubbservere, backup
$WS_BACKUP_RUN = Join-Path $WS_STATE ("backup\" + (Get-Date -Format "yyyyMMdd-HHmmss"))
$WS_STARTMENU = Join-Path $WS_ROAMING "Microsoft\Windows\Start Menu\Programs"
$WS_STARTUP = Join-Path $WS_STARTMENU "Startup"
$WS_POWERSHELL = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
$WS_TASK = "Eirahub windows-scripts ($env:USERNAME)"
$WS_CACHE = @{}                                                      # data som hentes én gang per kjøring
if (-not $WS_TMP) { $WS_TMP = Join-Path ([IO.Path]::GetTempPath()) "windows-scripts-$PID" }

# Filer i installmappen som ikke kommer fra GitHub og må overleve en oppdatering
$WS_KEEP = @("config.local.ps1", "windows-scripts.log", "tilstand")

function Log([string]$Message) {
  $mod = if ($MODULE) { " ${MODULE}:" } else { "" }
  $line = "{0} [{1}]{2} {3}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $env:USERNAME, $mod, $Message
  Write-Host $line
  try {
    # Med BOM (skrives bare når filen lages), så Get-Content i Windows PowerShell 5.1 leser æøå riktig
    if (Test-Path -LiteralPath $WS_INSTALL) { [IO.File]::AppendAllText($WS_LOG, $line + "`r`n", (New-Object Text.UTF8Encoding($true))) }
  } catch { }
}

# Kutter loggen til de siste 3000 linjene når den er over 1 MB
function Trim-Log {
  if ((Test-Path -LiteralPath $WS_LOG) -and (Get-Item -LiteralPath $WS_LOG).Length -gt 1000000) {
    $lines = [IO.File]::ReadAllLines($WS_LOG)
    $keep = $lines[[Math]::Max(0, $lines.Count - 3000)..($lines.Count - 1)]
    [IO.File]::WriteAllLines($WS_LOG, $keep, (New-Object Text.UTF8Encoding($true)))
  }
}

function Split-Words([string]$Text) { @($Text -split '\s+' | Where-Object { $_ }) }

# Linjer fra en flerlinjes innstilling, uten tomme linjer og kommentarer
function Split-Lines([string]$Text) { @($Text -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith("#") }) }

# --- Nett ---

function Set-Tls12 {
  try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
}

# Save-Url <url> <fil>: tre forsøk. En lokal fil i stedet for url kopieres (brukes av testene).
function Save-Url([string]$Url, [string]$Path) {
  if ($Url -notmatch '^https?://') { Copy-Item -LiteralPath $Url -Destination $Path -Force; return }
  for ($try = 1; $try -le 3; $try++) {
    try { Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $Path -UserAgent $UA -TimeoutSec 600; return }
    catch {
      if ($try -eq 3) { throw "Fikk ikke lastet ned ${Url}: $($_.Exception.Message)" }
      Start-Sleep -Seconds 3
    }
  }
}

function Get-Text([string]$Url) {
  New-Item -ItemType Directory -Force $WS_TMP | Out-Null
  $tmp = Join-Path $WS_TMP ([IO.Path]::GetRandomFileName())
  try { Save-Url $Url $tmp; return [IO.File]::ReadAllText($tmp) }
  finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

function Get-Json([string]$Url) { return (ConvertFrom-Json (Get-Text $Url)) }

# ETag for en nedlasting (HEAD), eller $null
function Get-ETag([string]$Url) {
  try { $r = Invoke-WebRequest -UseBasicParsing -Uri $Url -Method Head -UserAgent $UA -TimeoutSec 60 } catch { return $null }
  $e = $r.Headers["ETag"]
  if ($e) { return [string](@($e)[0]) }
  return $null
}

# Venter opptil 3 minutter på nett (wifi kan bruke litt tid etter innlogging)
function Wait-ForNet {
  if ($env:WS_NO_NET_WAIT -eq "1") { return $true }   # testene
  for ($i = 0; $i -lt 36; $i++) {
    try { Invoke-WebRequest -UseBasicParsing -Uri "https://api.github.com" -Method Head -UserAgent $UA -TimeoutSec 5 | Out-Null; return $true }
    catch {
      if ($_.Exception.Response) { return $true }   # svar fra GitHub (f.eks. 403): nettet virker
      Start-Sleep -Seconds 5
    }
  }
  return $false
}

function Test-Sha([string]$Path, [string]$Want, [string]$Algorithm = "SHA256") {
  return ((Get-FileHash -LiteralPath $Path -Algorithm $Algorithm).Hash -eq $Want.ToUpperInvariant())
}

function Expand-Zip([string]$Zip, [string]$Dest) {
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [IO.Compression.ZipFile]::ExtractToDirectory($Zip, $Dest)
}

# --- Filer ---

function Write-Utf8([string]$Path, [string]$Text) {
  # Uten BOM: Windows PowerShell 5.1 sin -Encoding UTF8 skriver en
  [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding($false)))
}

# Kopierer en fil til tilstand\backup\<tidspunkt>\<etikett>\ før den endres eller fjernes
function Backup-File([string]$Path, [string]$Label) {
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
  $dir = Join-Path $WS_BACKUP_RUN ($Label -replace '[\\/:*?"<>|]', '_')
  New-Item -ItemType Directory -Force $dir | Out-Null
  $dest = Join-Path $dir (Split-Path -Leaf $Path)
  $n = 1
  while (Test-Path -LiteralPath $dest) { $n++; $dest = Join-Path $dir ("{0}.{1}" -f (Split-Path -Leaf $Path), $n) }
  Copy-Item -LiteralPath $Path -Destination $dest
}

# Sletter backup eldre enn 30 dager
function Prune-Backups {
  $root = Join-Path $WS_STATE "backup"
  if (-not (Test-Path -LiteralPath $root)) { return }
  Get-ChildItem -LiteralPath $root -Directory | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-30) } |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
}

# MultiMC sin INI-escaping (\\, \t, \n, \#)
function Ini-Unescape([string]$Value) {
  $sb = New-Object Text.StringBuilder
  for ($i = 0; $i -lt $Value.Length; $i++) {
    $c = $Value[$i]
    if ($c -eq '\' -and $i + 1 -lt $Value.Length) {
      $i++; $n = $Value[$i]
      switch -CaseSensitive ($n) { 't' { [void]$sb.Append("`t") } 'n' { [void]$sb.Append("`n") } default { [void]$sb.Append($n) } }
    } else { [void]$sb.Append($c) }
  }
  return $sb.ToString()
}

function Ini-Escape([string]$Value) {
  return $Value.Replace('\', '\\').Replace("`t", '\t').Replace("`n", '\n').Replace('#', '\#')
}

# Ini-Get <fil> <nøkkel>: verdien i en key=value-fil uten seksjoner (instance.cfg, multimc.cfg), eller $null
function Ini-Get([string]$Path, [string]$Key) {
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  foreach ($line in [IO.File]::ReadAllLines($Path)) {
    if ($line.StartsWith("$Key=")) { return (Ini-Unescape $line.Substring($Key.Length + 1)) }
  }
  return $null
}

# Ini-Set <fil> <nøkler>: setter nøkler, lar resten av filen være. $true hvis filen ble endret.
function Ini-Set([string]$Path, $Values) {
  $lines = New-Object System.Collections.Generic.List[string]
  if (Test-Path -LiteralPath $Path) { foreach ($l in [IO.File]::ReadAllLines($Path)) { $lines.Add($l) } }
  $changed = $false
  foreach ($key in @($Values.Keys)) {
    $entry = "$key=$(Ini-Escape ([string]$Values[$key]))"
    $i = -1
    for ($n = 0; $n -lt $lines.Count; $n++) { if ($lines[$n].StartsWith("$key=")) { $i = $n; break } }
    if ($i -ge 0) {
      if ($lines[$i] -ne $entry) { $lines[$i] = $entry; $changed = $true }
    } else { $lines.Add($entry); $changed = $true }
  }
  if ($changed) {
    New-Item -ItemType Directory -Force (Split-Path -Parent $Path) | Out-Null
    Write-Utf8 $Path (($lines -join "`n") + "`n")
  }
  return $changed
}

# --- Versjoner ---

# Sammenligner Minecraft-versjoner tall for tall (26.1 < 26.1.2 < 26.3). -1, 0 eller 1.
function Compare-Version([string]$A, [string]$B) {
  $x = @([regex]::Matches($A, '\d+') | ForEach-Object { [long]$_.Value })
  $y = @([regex]::Matches($B, '\d+') | ForEach-Object { [long]$_.Value })
  for ($i = 0; $i -lt [Math]::Max($x.Count, $y.Count); $i++) {
    $p = if ($i -lt $x.Count) { $x[$i] } else { 0 }
    $q = if ($i -lt $y.Count) { $y[$i] } else { 0 }
    if ($p -lt $q) { return -1 }
    if ($p -gt $q) { return 1 }
  }
  return 0
}

# Sorteringsnøkkel for "0.141.6+1.21.11" eller "21.8.57-beta" (tallene før + og -)
function Get-VersionKey([string]$Version) {
  $nums = [regex]::Matches(($Version -split '[+-]')[0], '\d+') | ForEach-Object { '{0:D8}' -f [long]$_.Value }
  return ($nums -join '.')
}

# Java-versjonen en Minecraft-versjon trenger: 26.x: 25, 1.20.5 til 1.21.x: 21, 1.17 til 1.20.4: 17, ellers $null.
# Holdes i takt med modules/instance-java.sh i ubuntu-scripts.
function Java-MajorFor([string]$Mc) {
  if ($Mc -notmatch '^\d+(\.\d+)*$') { return $null }
  if ([int]($Mc.Split('.')[0]) -ge 26) { return 25 }
  if ((Compare-Version $Mc "1.20.5") -ge 0) { return 21 }
  if ((Compare-Version $Mc "1.17") -ge 0) { return 17 }
  return $null
}

# javaw.exe for en Java-versjon: Temurin fra java-modulen først, så vanlige installasjoner under Program Files
function Find-Java([int]$Major) {
  $kind = if ($JAVA_KIND) { $JAVA_KIND } else { "jre" }
  $base = Join-Path $WS_LOCAL "Programs\Temurin"
  foreach ($d in @("$Major-$kind", "$Major-jdk", "$Major-jre")) {
    $p = Join-Path $base "$d\bin\javaw.exe"
    if (Test-Path -LiteralPath $p) { return $p }
  }
  if ($env:WS_LOCALAPPDATA) { return $null }   # tester: ikke let i systemet
  $roots = @("$env:ProgramFiles\Eclipse Adoptium", "$env:ProgramFiles\Java", "$env:ProgramFiles\Microsoft",
             "$env:ProgramFiles\Zulu", "$env:ProgramFiles\BellSoft", "$env:ProgramFiles\Amazon Corretto")
  $best = $null; $bestKey = ""
  foreach ($root in $roots) {
    if (-not (Test-Path -LiteralPath $root)) { continue }
    foreach ($dir in Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue) {
      $release = Join-Path $dir.FullName "release"
      $javaw = Join-Path $dir.FullName "bin\javaw.exe"
      if (-not ((Test-Path -LiteralPath $release) -and (Test-Path -LiteralPath $javaw))) { continue }
      $m = Select-String -LiteralPath $release -Pattern '^JAVA_VERSION="([^"]+)"' | Select-Object -First 1
      if (-not $m) { continue }
      $ver = $m.Matches[0].Groups[1].Value
      if ([int](($ver -split '\.')[0]) -ne $Major) { continue }
      $key = Get-VersionKey $ver
      if ($key -gt $bestKey) { $best = $javaw; $bestKey = $key }
    }
  }
  return $best
}

# --- MultiMC ---

# Mapper som aldri har MultiMC i seg og er store, hoppes over når vi leter
$WS_SKIP_DIRS = @("node_modules", ".git", ".gradle", ".m2", ".cache", ".nuget", ".npm", ".cargo", ".rustup", ".vscode",
  "Packages", "Temp", "Microsoft", "Google", "Mozilla", "BraveSoftware", "Steam", "instances", ".minecraft", "minecraft",
  "assets", "libraries", "meta", "cache", "icons", "jars", "translations", "themes")

# MultiMC-mappene til brukeren: mapper med MultiMC.exe hvor som helst under brukerprofilen
# (f.eks. Nedlastinger\MultiMC, Skrivebord\MultiMC, AppData\Local\Programs\MultiMC). Huskes resten av kjøringen.
function MultiMC-Dirs([switch]$Fresh) {
  if (-not $Fresh -and $WS_CACHE.ContainsKey("mmcdirs")) { return $WS_CACHE["mmcdirs"] }
  $roots = @($WS_PROFILE)
  if (-not $env:WS_USERPROFILE) {
    # Skrivebord og Dokumenter kan være flyttet (OneDrive, annen disk)
    foreach ($f in "Desktop", "MyDocuments") { $p = [Environment]::GetFolderPath($f); if ($p) { $roots += $p } }
  }
  $found = New-Object System.Collections.Generic.List[string]
  $seen = @{}
  $queue = New-Object System.Collections.Generic.Queue[object]
  foreach ($r in $roots) { if (Test-Path -LiteralPath $r) { $queue.Enqueue(@($r, 0)) } }
  while ($queue.Count -gt 0) {
    $item = $queue.Dequeue(); $dir = $item[0]; $depth = $item[1]
    $k = $dir.ToLowerInvariant()
    if ($seen.ContainsKey($k)) { continue }
    $seen[$k] = $true
    if (Test-Path -LiteralPath (Join-Path $dir "MultiMC.exe") -PathType Leaf) { $found.Add($dir); continue }
    if ($depth -ge 6) { continue }
    try { $subs = [IO.Directory]::GetDirectories($dir) } catch { continue }
    foreach ($s in $subs) {
      $name = [IO.Path]::GetFileName($s)
      if ($WS_SKIP_DIRS -contains $name) { continue }
      try { if (([IO.File]::GetAttributes($s) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue } } catch { continue }
      $queue.Enqueue(@($s, $depth + 1))
    }
  }
  $result = @($found | Sort-Object -Unique)
  $WS_CACHE["mmcdirs"] = $result
  return $result
}

# Instansmappen til en MultiMC (InstanceDir i multimc.cfg, standard "instances")
function Instances-Dir([string]$Root) {
  $d = Ini-Get (Join-Path $Root "multimc.cfg") "InstanceDir"
  if (-not $d) { $d = "instances" }
  if ([IO.Path]::IsPathRooted($d)) { return $d }
  return (Join-Path $Root $d)
}

# Alle instanser (mapper med mmc-pack.json) i alle MultiMC-mappene
function MultiMC-Instances {
  foreach ($root in @(MultiMC-Dirs)) {
    $dir = Instances-Dir $root
    if (-not (Test-Path -LiteralPath $dir)) { continue }
    foreach ($d in Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue) {
      if (-not (Test-Path -LiteralPath (Join-Path $d.FullName "mmc-pack.json"))) { continue }
      [pscustomobject]@{ Path = $d.FullName; Id = $d.Name; Root = $root; InstancesDir = $dir }
    }
  }
}

# Navnet MultiMC viser (name i instance.cfg), ellers mappenavnet
function Instance-Name([string]$Dir) {
  $n = Ini-Get (Join-Path $Dir "instance.cfg") "name"
  if ($n) { return $n }
  return (Split-Path -Leaf $Dir)
}

# Loader (fabric, forge, neoforge eller $null) og Minecraft-versjon fra mmc-pack.json
function Instance-Info([string]$Dir) {
  $info = [pscustomobject]@{ Loader = $null; Mc = $null }
  try { $pack = ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $Dir "mmc-pack.json"))) } catch { return $info }
  foreach ($c in @($pack.components)) {
    switch ($c.uid) {
      "net.minecraft" { $info.Mc = [string]$c.version }
      "net.fabricmc.fabric-loader" { $info.Loader = "fabric" }
      "net.neoforged" { $info.Loader = "neoforge" }
      "net.minecraftforge" { $info.Loader = "forge" }
    }
  }
  return $info
}

# Spillmappen i en instans (.minecraft, eller minecraft i eldre instanser)
function Instance-GameDir([string]$Dir) {
  if ((Test-Path -LiteralPath (Join-Path $Dir "minecraft")) -and -not (Test-Path -LiteralPath (Join-Path $Dir ".minecraft"))) {
    return (Join-Path $Dir "minecraft")
  }
  return (Join-Path $Dir ".minecraft")
}

function Instance-ModsDir([string]$Dir) { return (Join-Path (Instance-GameDir $Dir) "mods") }

# Halison Code-jarene i en instans (også det gamle navnet codeling-*.jar)
function Halison-Jars([string]$Dir) {
  $mods = Instance-ModsDir $Dir
  if (-not (Test-Path -LiteralPath $mods)) { return @() }
  return @(Get-ChildItem -LiteralPath $mods -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like "halisoncode-*.jar" -or $_.Name -like "codeling-*.jar" })
}

function Has-HalisonMod([string]$Dir) { return (@(Halison-Jars $Dir).Count -gt 0) }

# Klubbinstans: merket i instance.cfg av halisoncode (EiraKlubbLoader) eller klubb (EiraKlubbInstans)
function Is-ClubInstance([string]$Dir) {
  $cfg = Join-Path $Dir "instance.cfg"
  return [bool]((Ini-Get $cfg "EiraKlubbLoader") -or (Ini-Get $cfg "EiraKlubbInstans"))
}

# Kjører MultiMC fra denne mappen? (MultiMC skriver instgroups.json og instansinnstillinger når den lukkes)
function Test-MultiMCRunning([string]$Root) {
  $prefix = $Root.TrimEnd('\') + '\'
  foreach ($p in @(Get-Process -Name MultiMC -ErrorAction SilentlyContinue)) {
    $path = $null
    try { $path = $p.Path } catch { }
    if (-not $path) { return $true }   # vet ikke hvilken, regn med denne
    if ($path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { return $true }
  }
  return $false
}

function Get-JavaCommandLines {
  try {
    return @(Get-CimInstance Win32_Process -Filter "Name='javaw.exe' OR Name='java.exe'" -ErrorAction Stop | ForEach-Object { $_.CommandLine })
  } catch { return @() }
}

# Kjører Minecraft i denne instansen? (kommandolinjen til Java har instansmappen, f.eks. natives-stien)
function Test-MinecraftRunning([string]$Dir) {
  $d = $Dir.Replace('\', '/').TrimEnd('/').ToLowerInvariant() + '/'
  foreach ($c in @(Get-JavaCommandLines)) {
    if ($c -and $c.Replace('\', '/').ToLowerInvariant().Contains($d)) { return $true }
  }
  return $false
}

function Loader-Title([string]$Loader) {
  switch ($Loader) { "fabric" { "Fabric" } "forge" { "Forge" } "neoforge" { "Neoforge" } "vanilla" { "Vanilla" } default { $Loader } }
}

# Nyeste loader-versjon for en Minecraft-versjon, eller $null.
# Fabric Loader fra meta.fabricmc.net, NeoForge og Forge fra mavenene deres (som scripts/setup-multimc.ps1 i mod-repoet).
function Get-LoaderVersion([string]$Loader, [string]$Mc) {
  switch ($Loader) {
    "fabric" {
      $list = Get-Json "https://meta.fabricmc.net/v2/versions/loader/$Mc"
      $stable = @($list | Where-Object { $_.loader.stable })
      if ($stable.Count -gt 0) { return [string]$stable[0].loader.version }
      if (@($list).Count -gt 0) { return [string]@($list)[0].loader.version }
      return $null
    }
    "neoforge" {
      if (-not $WS_CACHE.ContainsKey("neoforge")) {
        $xml = [xml](Get-Text "https://maven.neoforged.net/releases/net/neoforged/neoforge/maven-metadata.xml")
        $WS_CACHE["neoforge"] = @($xml.metadata.versioning.versions.version)
      }
      return (Pick-NeoForge $WS_CACHE["neoforge"] $Mc)
    }
    "forge" {
      if (-not $WS_CACHE.ContainsKey("forge")) {
        $WS_CACHE["forge"] = Get-Json "https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json"
      }
      $promos = $WS_CACHE["forge"].promos
      foreach ($k in "$Mc-recommended", "$Mc-latest") {
        $v = $promos.PSObject.Properties[$k]
        if ($v) { return [string]$v.Value }
      }
      return $null
    }
  }
  return $null
}

# NeoForge-numre følger Minecraft: 1.21.8 er 21.8.x, 26.1 er 26.1.0.x, 26.1.2 er 26.1.2.x. Stabil foretrekkes.
function Pick-NeoForge($Versions, [string]$Mc) {
  $parts = $Mc -split '\.'
  $third = if ($parts.Count -gt 2) { $parts[2] } else { "0" }
  if ($parts[0] -eq "1") { $prefix = "$($parts[1]).$third." } else { $prefix = "$($parts[0]).$($parts[1]).$third." }
  $all = @($Versions | Where-Object { $_.StartsWith($prefix) })
  $stable = @($all | Where-Object { $_ -notmatch '-' })
  $pick = if ($stable.Count -gt 0) { $stable } else { $all }
  if ($pick.Count -eq 0) { return $null }
  return ($pick | Sort-Object { Get-VersionKey $_ } | Select-Object -Last 1)
}

# mmc-pack.json for en instans: Minecraft og loaderen (som New-Pack i scripts/setup-multimc.ps1)
function New-Pack([string]$Loader, [string]$Mc, [string]$LoaderVersion) {
  $components = @([ordered]@{ uid = "net.minecraft"; version = $Mc; important = $true })
  switch ($Loader) {
    "fabric" {
      $components += [ordered]@{ uid = "net.fabricmc.intermediary"; version = $Mc; dependencyOnly = $true }
      $components += [ordered]@{ uid = "net.fabricmc.fabric-loader"; version = $LoaderVersion }
    }
    "neoforge" { $components += [ordered]@{ uid = "net.neoforged"; version = $LoaderVersion } }
    "forge" { $components += [ordered]@{ uid = "net.minecraftforge"; version = $LoaderVersion } }
  }
  return ([ordered]@{ formatVersion = 1; components = $components } | ConvertTo-Json -Depth 5)
}

# Lager en instans: instance.cfg, mmc-pack.json og en tom mods-mappe. MultiMC henter Minecraft og loaderen
# første gang instansen startes. $Extra er flere nøkler i instance.cfg (merkene). Gir instansmappen, eller $null.
function New-MultiMCInstance([string]$InstancesDir, [string]$Name, [string]$Loader, [string]$Mc, $Extra) {
  $loaderVersion = ""
  if ($Loader -ne "vanilla") {
    $loaderVersion = Get-LoaderVersion $Loader $Mc
    if (-not $loaderVersion) { Log "${Name}: fant ingen $(Loader-Title $Loader) for Minecraft $Mc, lager ikke instansen."; return $null }
  }
  $folder = $Name -replace '[\\/:*?"<>|]', '_'
  $n = 1
  while (Test-Path -LiteralPath (Join-Path $InstancesDir $folder)) { $n++; $folder = "$($Name -replace '[\\/:*?"<>|]', '_') ($n)" }
  $dir = Join-Path $InstancesDir $folder
  New-Item -ItemType Directory -Force (Join-Path $dir ".minecraft\mods") | Out-Null
  $cfg = [ordered]@{ InstanceType = "OneSix"; name = $Name; iconKey = "default"; notes = "Laget av Eirahub windows-scripts." }
  if ($Extra) { foreach ($k in @($Extra.Keys)) { $cfg[$k] = $Extra[$k] } }
  $major = Java-MajorFor $Mc
  if ($major) {
    $java = Find-Java $major
    if ($java) { $cfg["OverrideJavaLocation"] = "true"; $cfg["JavaPath"] = $java.Replace('\', '/') }
  }
  Ini-Set (Join-Path $dir "instance.cfg") $cfg | Out-Null
  Write-Utf8 (Join-Path $dir "mmc-pack.json") (New-Pack $Loader $Mc $loaderVersion)
  $loaderText = if ($loaderVersion) { " med $(Loader-Title $Loader) $loaderVersion" } else { "" }
  Log "Laget instansen $Name (Minecraft $Mc$loaderText)."
  return $dir
}

# Legger instansene (mappenavn) i en gruppe i instgroups.json og tar dem ut av andre grupper.
# Tar backup før endring. $true hvis filen ble endret. Med -Check: bare om noe må endres, uten å skrive.
function Set-InstanceGroup([string]$InstancesDir, [string]$Group, [string[]]$Ids, [switch]$Check) {
  $path = Join-Path $InstancesDir "instgroups.json"
  $groups = [ordered]@{}
  $changed = -not (Test-Path -LiteralPath $path)
  if (-not $changed) {
    $old = ConvertFrom-Json ([IO.File]::ReadAllText($path))
    foreach ($p in @($old.groups.PSObject.Properties)) {
      $was = @($p.Value.instances | Where-Object { $_ })
      $now = @($was | Where-Object { $Ids -notcontains $_ -or $p.Name -eq $Group })
      if ($now.Count -ne $was.Count) { $changed = $true }
      $groups[$p.Name] = [ordered]@{ hidden = [bool]$p.Value.hidden; instances = $now }
    }
  }
  $keep = @()
  if ($groups.Contains($Group)) { $keep = @($groups[$Group].instances) } else { $changed = $true }
  foreach ($id in $Ids) { if ($keep -notcontains $id) { $changed = $true } }
  if (-not $changed) { return $false }
  if ($Check) { return $true }
  $all = @(@($keep) + @($Ids) | Where-Object { $_ } | Sort-Object -Unique)
  $hidden = if ($groups.Contains($Group)) { [bool]$groups[$Group].hidden } else { $false }
  $groups[$Group] = [ordered]@{ hidden = $hidden; instances = $all }
  Backup-File $path "instgroups"
  Write-Utf8 $path ([ordered]@{ formatVersion = "1"; groups = $groups } | ConvertTo-Json -Depth 5)
  return $true
}

# --- Snarveier og automatisk kjøring ---

function New-Shortcut([string]$Path, [string]$Target, [string]$Arguments = "", [string]$Icon = "", [string]$WorkDir = "",
                      [string]$Description = "", [int]$WindowStyle = 1) {
  New-Item -ItemType Directory -Force (Split-Path -Parent $Path) | Out-Null
  $shell = New-Object -ComObject WScript.Shell
  $lnk = $shell.CreateShortcut($Path)
  $lnk.TargetPath = $Target
  $lnk.Arguments = $Arguments
  if ($Icon) { $lnk.IconLocation = $Icon }
  if ($WorkDir) { $lnk.WorkingDirectory = $WorkDir }
  if ($Description) { $lnk.Description = $Description }
  $lnk.WindowStyle = $WindowStyle
  $lnk.Save()
}

# Kommandolinjen for en kjøring i bakgrunnen uten vindu: conhost --headless viser ingen konsoll,
# heller ikke når Windows Terminal er standard
function Background-Arguments {
  return "--headless `"$WS_POWERSHELL`" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $WS_INSTALL 'run.ps1')`""
}

# Oppgaven i Oppgaveplanlegging: hver 6. time (og ved innlogging når $Logon), som brukeren selv, uten admin
function Task-Xml([bool]$Logon) {
  $user = [Security.SecurityElement]::Escape("$env:USERDOMAIN\$env:USERNAME")
  $start = (Get-Date).AddMinutes(5).ToString("yyyy-MM-ddTHH:mm:ss")
  $logonXml = ""
  if ($Logon) { $logonXml = "<LogonTrigger><Enabled>true</Enabled><UserId>$user</UserId><Delay>PT1M</Delay></LogonTrigger>" }
  $arguments = [Security.SecurityElement]::Escape((Background-Arguments))
  $conhost = [Security.SecurityElement]::Escape((Join-Path $env:SystemRoot "System32\conhost.exe"))
  $work = [Security.SecurityElement]::Escape($WS_LOCAL)
  return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>Eira Kodeklubb: holder MultiMC, Java og Halison Code oppdatert (github.com/Eirahub/windows-scripts)</Description></RegistrationInfo>
  <Triggers>
    $logonXml
    <TimeTrigger>
      <StartBoundary>$start</StartBoundary>
      <Enabled>true</Enabled>
      <Repetition><Interval>PT6H</Interval><StopAtDurationEnd>false</StopAtDurationEnd></Repetition>
    </TimeTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author"><UserId>$user</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <ExecutionTimeLimit>PT1H</ExecutionTimeLimit>
    <Enabled>true</Enabled>
  </Settings>
  <Actions Context="Author">
    <Exec><Command>$conhost</Command><Arguments>$arguments</Arguments><WorkingDirectory>$work</WorkingDirectory></Exec>
  </Actions>
</Task>
"@
}

function Register-Task([bool]$Logon) {
  $xml = Task-Xml $Logon
  try { Register-ScheduledTask -TaskName $WS_TASK -Xml $xml -Force -ErrorAction Stop | Out-Null; return $true } catch { }
  # Reserve: schtasks.exe (virker også der ScheduledTasks-modulen mangler)
  $file = Join-Path $WS_TMP "task.xml"
  New-Item -ItemType Directory -Force $WS_TMP | Out-Null
  [IO.File]::WriteAllText($file, $xml, [Text.Encoding]::Unicode)
  & schtasks.exe /Create /TN $WS_TASK /XML $file /F 2>&1 | Out-Null
  return ($LASTEXITCODE -eq 0)
}

# Kjøring ved innlogging og hver 6. time. Innloggings-triggeren krever ofte admin: virker den ikke,
# brukes en snarvei i Oppstart-mappen for innlogging og oppgaven bare for hver 6. time.
function Register-Autostart {
  $startupLnk = Join-Path $WS_STARTUP "Eirahub windows-scripts.lnk"
  $conhost = Join-Path $env:SystemRoot "System32\conhost.exe"
  if ($env:WS_NO_TASK -eq "1") { $task = "test" }
  elseif (Register-Task $true) { $task = "logon" }
  elseif (Register-Task $false) { $task = "timer" }
  else { $task = $null }
  if ($task -eq "logon") {
    Remove-Item -LiteralPath $startupLnk -Force -ErrorAction SilentlyContinue
    Log "Automatisk kjøring: planlagt oppgave ved innlogging og hver 6. time."
    return
  }
  New-Shortcut -Path $startupLnk -Target $conhost -Arguments (Background-Arguments) -WorkDir $WS_LOCAL `
    -Description "Eira Kodeklubb: oppdater MultiMC, Java og Halison Code" -WindowStyle 7
  if ($task) { Log "Automatisk kjøring: snarvei i Oppstart-mappen ved innlogging, planlagt oppgave hver 6. time." }
  else { Log "Automatisk kjøring: bare snarvei i Oppstart-mappen (fikk ikke lagd planlagt oppgave), kjører ved innlogging." }
}

function Unregister-Autostart {
  Remove-Item -LiteralPath (Join-Path $WS_STARTUP "Eirahub windows-scripts.lnk") -Force -ErrorAction SilentlyContinue
  if ($env:WS_NO_TASK -eq "1") { return }
  try { Unregister-ScheduledTask -TaskName $WS_TASK -Confirm:$false -ErrorAction Stop }
  catch { & schtasks.exe /Delete /TN $WS_TASK /F 2>&1 | Out-Null }
}

# --- Installasjon og oppdatering (samme fremgangsmåte som install.ps1) ---

# Sjekker hver .ps1 med PowerShell-parseren. Gir første fil med feil, eller $null.
function Find-ParseError([string]$Dir) {
  foreach ($f in Get-ChildItem -LiteralPath $Dir -Recurse -File -Filter *.ps1) {
    $tokens = $null; $errors = $null
    [void][Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { return "$($f.FullName.Substring($Dir.Length + 1)): $($errors[0].Message)" }
  }
  foreach ($need in "run.ps1", "config.ps1", "lib\common.ps1") {
    if (-not (Test-Path -LiteralPath (Join-Path $Dir $need))) { return "$need mangler" }
  }
  return $null
}

# Bytter installmappen med en ny versjon. Lokale filer ($WS_KEEP) tas med over.
function Replace-InstallDir([string]$New, [string]$Dir) {
  foreach ($k in $WS_KEEP) {
    $p = Join-Path $Dir $k
    if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination (Join-Path $New $k) -Recurse -Force }
  }
  $old = "$Dir.gammel"
  if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force }
  if (Test-Path -LiteralPath $Dir) { Rename-Item -LiteralPath $Dir -NewName (Split-Path -Leaf $old) }
  try { Move-Item -LiteralPath $New -Destination $Dir }
  catch { Rename-Item -LiteralPath $old -NewName (Split-Path -Leaf $Dir); throw }
  Remove-Item -LiteralPath $old -Recurse -Force -ErrorAction SilentlyContinue
}

# Henter repoet som zip og pakker ut i en ny mappe ved siden av installmappen. Gir mappen.
function Get-RepoTree([string]$ZipUrl) {
  $work = "$WS_INSTALL.ny"
  if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
  New-Item -ItemType Directory -Force "$work\zip" | Out-Null
  Save-Url $ZipUrl "$work\repo.zip"
  Expand-Zip "$work\repo.zip" "$work\zip"
  $top = @(Get-ChildItem -LiteralPath "$work\zip" -Directory)
  if ($top.Count -ne 1) { throw "uventet innhold i zip-filen" }
  return $top[0].FullName
}
