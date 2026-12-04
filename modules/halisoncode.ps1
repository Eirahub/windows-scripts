# halisoncode: siste Halison Code-mod fra GitHub (og Fabric API fra Modrinth) i MultiMC-instansene.
#  1. Alle instanser med moden (halisoncode-*.jar eller codeling-*.jar i .minecraft\mods) får siste release
#     som har jar for instansens loader og Minecraft-versjon. Ingen slik jar: instansen blir som den er.
#  2. Instanser uten moden får ikke moden.
#  3. Én klubbinstans per loader i HALISON_LOADERS, "<Loader> Minecraft <versjon>", på nyeste Minecraft-versjon
#     siste release har jar for. Merket i instance.cfg (EiraKlubbLoader, EiraKlubbMinecraft).
# Avvik fra ubuntu-scripts: instanser med "Halison" i navnet får ikke moden automatisk her.

# Minecraft-versjon -> jar-target. Holdes i takt med modules/halisoncode.sh i ubuntu-scripts og
# scripts/setup-multimc.ps1 i mod-repoet.
function Target-For([string]$Mc) {
  switch ($Mc) {
    { $_ -in "1.21", "1.21.1" } { return "1.21.1" }
    { $_ -in "1.21.2", "1.21.3" } { return "1.21.3" }
    "1.21.4" { return "1.21.4" }
    "1.21.5" { return "1.21.5" }
    { $_ -in "1.21.6", "1.21.7", "1.21.8" } { return "1.21.8" }
    { $_ -in "1.21.9", "1.21.10" } { return "1.21.10" }
    "1.21.11" { return "1.21.11" }
    { $_ -in "26.1", "26.1.1", "26.1.2" } { return "26.1.2" }
  }
  return $Mc
}

# halisoncode-<loader>-<target>-<versjon>.jar -> @{ Loader; Target } eller $null
function Jar-Parts([string]$Name) {
  if ($Name -match '^halisoncode-([a-z]+)-([^-]+)-[^-]+\.jar$') { return @{ Loader = $Matches[1]; Target = $Matches[2] } }
  return $null
}

# Releases fra GitHub (nyeste først), uten utkast, og uten forhåndsutgivelser hvis HALISON_PRERELEASE ikke er 1
function Get-HalisonReleases {
  if (-not $WS_CACHE.ContainsKey("releases")) {
    $all = Get-Json "https://api.github.com/repos/$HALISON_REPO/releases?per_page=10"
    $WS_CACHE["releases"] = @(foreach ($r in $all) {
      if ($r.draft) { continue }
      if ($r.prerelease -and "$HALISON_PRERELEASE" -ne "1") { continue }
      $r
    })
  }
  return , $WS_CACHE["releases"]
}

# Nyeste release med jar for loader og target -> @{ Tag; Name; Url; Sums } eller $null
function Pick-Release($Releases, [string]$Loader, [string]$Target) {
  foreach ($r in $Releases) {
    foreach ($a in @($r.assets)) {
      $p = Jar-Parts $a.name
      if ($p -and $p.Loader -eq $Loader -and $p.Target -eq $Target) {
        $sums = @($r.assets | Where-Object { $_.name -eq "SHA256SUMS" })
        return @{ Tag = $r.tag_name; Name = $a.name; Url = $a.browser_download_url
                  Sums = $(if ($sums.Count -gt 0) { $sums[0].browser_download_url } else { $null }) }
      }
    }
  }
  return $null
}

# Nyeste Minecraft-versjon (target) en release har jar for med loaderen, eller $null
function Newest-Target($Release, [string]$Loader) {
  $best = $null
  foreach ($a in @($Release.assets)) {
    $p = Jar-Parts $a.name
    if (-not $p -or $p.Loader -ne $Loader) { continue }
    if (-not $best -or (Compare-Version $p.Target $best) -gt 0) { $best = $p.Target }
  }
  return $best
}

function Club-Name([string]$Loader, [string]$Mc) { return "$(Loader-Title $Loader) Minecraft $Mc" }

# Laster ned jaren (én gang per kjøring) og sjekker sha256 mot SHA256SUMS. Gir filen, eller $null.
function Get-ModJar($Pick) {
  $file = Join-Path $WS_TMP $Pick.Name
  if (Test-Path -LiteralPath $file) { return $file }
  New-Item -ItemType Directory -Force $WS_TMP | Out-Null
  Save-Url $Pick.Url "$file.part"
  if ($Pick.Sums) {
    $sumsFile = Join-Path $WS_TMP "SHA256SUMS.$($Pick.Tag)"
    if (-not (Test-Path -LiteralPath $sumsFile)) { Save-Url $Pick.Sums $sumsFile }
    $want = $null
    foreach ($line in [IO.File]::ReadAllLines($sumsFile)) {
      if ($line -match '^([0-9a-fA-F]{64})\s+\*?(.+)$' -and $Matches[2].Trim() -eq $Pick.Name) { $want = $Matches[1] }
    }
    if (-not $want -or -not (Test-Sha "$file.part" $want)) {
      Log "Sjekksum feilet for $($Pick.Name), hopper over."
      Remove-Item -LiteralPath "$file.part" -Force
      return $null
    }
  }
  Move-Item -LiteralPath "$file.part" -Destination $file
  return $file
}

# Fabric API for en Minecraft-versjon fra Modrinth, sjekket med sha512. Gir filen, eller $null.
function Get-FabricApiJar([string]$Mc, [string]$Label) {
  $key = "fapi-$Mc"
  if (-not $WS_CACHE.ContainsKey($key)) {
    $url = "https://api.modrinth.com/v2/project/fabric-api/version?loaders=" + [uri]::EscapeDataString('["fabric"]') +
           "&game_versions=" + [uri]::EscapeDataString("[`"$Mc`"]")
    try { $WS_CACHE[$key] = @(Get-Json $url) }
    catch { Log "${Label}: fikk ikke kontakt med Modrinth, hopper over Fabric API."; return $null }
  }
  $versions = $WS_CACHE[$key]
  if ($versions.Count -eq 0) { Log "${Label}: ingen Fabric API for $Mc."; return $null }
  $f = @($versions[0].files | Where-Object { $_.primary })
  if ($f.Count -eq 0) { $f = @($versions[0].files) }
  $f = $f[0]
  $file = Join-Path $WS_TMP $f.filename
  if (-not (Test-Path -LiteralPath $file)) {
    New-Item -ItemType Directory -Force $WS_TMP | Out-Null
    Save-Url $f.url "$file.part"
    if (-not (Test-Sha "$file.part" $f.hashes.sha512 "SHA512")) {
      Log "${Label}: sjekksum feilet for $($f.filename), hopper over."
      Remove-Item -LiteralPath "$file.part" -Force
      return $null
    }
    Move-Item -LiteralPath "$file.part" -Destination $file
  }
  return $file
}

# Bytter ut jarer som matcher $Patterns i mods-mappen med $File, med backup av de gamle
function Replace-Jars([string]$Mods, [string[]]$Patterns, [string]$File, [string]$Label) {
  New-Item -ItemType Directory -Force $Mods | Out-Null
  foreach ($old in @(Get-ChildItem -LiteralPath $Mods -File | Where-Object { $n = $_.Name; @($Patterns | Where-Object { $n -like $_ }).Count -gt 0 })) {
    if ($old.Name -eq (Split-Path -Leaf $File)) { continue }
    Backup-File $old.FullName $Label
    Remove-Item -LiteralPath $old.FullName -Force
  }
  if (-not (Test-Path -LiteralPath (Join-Path $Mods (Split-Path -Leaf $File)))) { Copy-Item -LiteralPath $File -Destination $Mods }
}

# Regel 1 for én instans: siste jar for loader og versjon, og Fabric API på Fabric
function Update-Instance($Inst) {
  $label = Instance-Name $Inst.Path
  $info = Instance-Info $Inst.Path
  if (-not $info.Loader -or -not $info.Mc) {
    Log "${label}: har ikke Fabric, Forge eller NeoForge, kan ikke legge inn Halison Code."; return
  }
  $mods = Instance-ModsDir $Inst.Path
  $pick = Pick-Release (Get-HalisonReleases) $info.Loader (Target-For $info.Mc)
  if (-not $pick) { Log "${label}: ingen Halison Code-jar for $($info.Loader) $($info.Mc), lar instansen være."; return }
  $have = @(Halison-Jars $Inst.Path | ForEach-Object { $_.Name })
  if ($have.Count -eq 1 -and $have[0] -eq $pick.Name) {
    Log "${label}: Halison Code $($pick.Tag) er på plass."
  } elseif (Test-MinecraftRunning $Inst.Path) {
    Log "${label}: Minecraft kjører, oppdaterer til $($pick.Tag) neste gang."; return
  } else {
    $file = Get-ModJar $pick
    if ($file) {
      Replace-Jars $mods @("halisoncode-*.jar", "codeling-*.jar") $file $label
      Log "${label}: installerte $($pick.Name) ($($pick.Tag))."
    }
  }

  if ($info.Loader -eq "fabric" -and "$HALISON_FABRIC_API" -eq "1") {
    $api = Get-FabricApiJar $info.Mc $label
    if ($api -and -not (Test-Path -LiteralPath (Join-Path $mods (Split-Path -Leaf $api))) -and -not (Test-MinecraftRunning $Inst.Path)) {
      Replace-Jars $mods @("fabric-api-*.jar") $api $label
      Log "${label}: installerte $(Split-Path -Leaf $api)."
    }
  }
}

# Regel 3: klubbinstansen for hver loader på nyeste versjon. $Targets: loader -> target fra siste release.
function Ensure-ClubInstances([string]$Root, $Targets) {
  $instancesDir = Instances-Dir $Root
  $existing = @(MultiMC-Instances | Where-Object { $_.Root -eq $Root })
  foreach ($loader in @($Targets.Keys)) {
    $mc = $Targets[$loader]
    $name = Club-Name $loader $mc
    $mine = @($existing | Where-Object {
      $cfg = Join-Path $_.Path "instance.cfg"
      (Ini-Get $cfg "EiraKlubbLoader") -eq $loader -and (Ini-Get $cfg "EiraKlubbMinecraft") -eq $mc })
    if ($mine.Count -gt 0) { continue }
    if (Test-MultiMCRunning $Root) { Log "MultiMC kjører, lager $name neste gang."; continue }

    $marks = [ordered]@{ EiraKlubbLoader = $loader; EiraKlubbMinecraft = $mc }
    # En umerket instans med samme navn, loader og versjon (f.eks. laget for hånd) tas i bruk i stedet for en ny
    $same = Join-Path $instancesDir $name
    if ((Test-Path -LiteralPath (Join-Path $same "mmc-pack.json")) -and -not (Is-ClubInstance $same)) {
      $info = Instance-Info $same
      if ($info.Loader -eq $loader -and $info.Mc -eq $mc) {
        Ini-Set (Join-Path $same "instance.cfg") $marks | Out-Null
        Log "Bruker instansen $name som klubbinstans."
        continue
      }
    }
    New-Item -ItemType Directory -Force $instancesDir | Out-Null
    New-MultiMCInstance $instancesDir $name $loader $mc $marks | Out-Null
  }
}

function Run-Part {
  $roots = @(MultiMC-Dirs)
  if ($roots.Count -eq 0) { Log "Fant ikke MultiMC, hopper over."; return }
  try { $releases = Get-HalisonReleases }
  catch { Log "Fikk ikke kontakt med GitHub, hopper over. ($($_.Exception.Message))"; return }
  if ($releases.Count -eq 0) { Log "Fant ingen releases i $HALISON_REPO."; return }

  # Regel 3: nyeste versjon per loader i siste release
  $latest = $releases[0]
  $targets = [ordered]@{}
  foreach ($loader in Split-Words $HALISON_LOADERS) {
    $t = Newest-Target $latest $loader
    if ($t) { $targets[$loader] = $t }
    else { Log "Siste release ($($latest.tag_name)) har ingen $(Loader-Title $loader)-jar, lager ingen $(Loader-Title $loader)-instans ennå." }
  }
  foreach ($root in $roots) {
    try { Ensure-ClubInstances $root $targets }
    catch { Log "Klubbinstanser i ${root}: $($_.Exception.Message)" }
  }

  # Regel 1 (og 2): bare instanser med moden, og klubbinstansene
  foreach ($inst in @(MultiMC-Instances)) {
    if (-not ((Has-HalisonMod $inst.Path) -or (Ini-Get (Join-Path $inst.Path "instance.cfg") "EiraKlubbLoader"))) { continue }
    try { Update-Instance $inst }
    catch { Log "$(Instance-Name $inst.Path): $($_.Exception.Message)" }
  }
}
