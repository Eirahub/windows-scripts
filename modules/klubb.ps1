# klubb: klubbens servere (KLUBB_SERVERS) øverst i serverlisten i alle MultiMC-instanser, og gruppen KLUBB_GROUP
# med alle instanser som har Halison Code, klubbinstansene og KLUBB_INSTANCES (lages hvis de mangler).
# servers.dat er ukomprimert NBT. Minecraft skriver den når serverlisten lukkes, så en instans der Minecraft
# kjører hoppes over. Adressene skriptet selv har lagt inn huskes i tilstand\klubb-servere.json: bytter en
# klubbserver adresse, byttes den gamle oppføringen ut. Medlemmets egne servere blir stående.

# KLUBB_SERVERS -> liste med @{ Name; Ip }
function Club-Servers {
  foreach ($line in Split-Lines $KLUBB_SERVERS) {
    $parts = $line.Split('|')
    if ($parts.Count -lt 2 -or -not $parts[1].Trim()) { Log "Ugyldig linje i KLUBB_SERVERS: $line"; continue }
    @{ Name = $parts[0].Trim(); Ip = $parts[1].Trim() }
  }
}

# Samme server? Store/små bokstaver og standardporten 25565 teller ikke.
function Normalize-Address([string]$Ip) {
  $a = $Ip.Trim().ToLowerInvariant()
  if ($a.EndsWith(":25565")) { $a = $a.Substring(0, $a.Length - 6) }
  return $a
}

function State-File { return (Join-Path $WS_STATE "klubb-servere.json") }

# Adressene skriptet har lagt inn før (normalisert)
function Read-AddedAddresses {
  $f = State-File
  if (-not (Test-Path -LiteralPath $f)) { return @() }
  try { return @((ConvertFrom-Json ([IO.File]::ReadAllText($f))).adresser | Where-Object { $_ }) } catch { return @() }
}

function Save-AddedAddresses([string[]]$Addresses) {
  New-Item -ItemType Directory -Force $WS_STATE | Out-Null
  Write-Utf8 (State-File) (ConvertTo-Json @{ adresser = @($Addresses | Sort-Object -Unique) })
}

# Oppdaterer servers.dat i én spillmappe. $Servers: ønskede klubbservere, $Old: adresser vi har lagt inn før.
# Gir "laget", "endret" eller $null (uendret).
function Update-ServersDat([string]$GameDir, $Servers, [string[]]$Old, [string]$Label) {
  $path = Join-Path $GameDir "servers.dat"
  $created = -not (Test-Path -LiteralPath $path)
  if ($created) {
    $root = Nbt-Tag 10 "" (Nbt-NewCompound)
  } else {
    $root = Read-Nbt ([IO.File]::ReadAllBytes($path))
  }
  $list = Nbt-Get $root.Value "servers"
  if (-not $list) {
    $list = Nbt-Tag 9 "servers" ([pscustomobject]@{ ElemType = 10; Items = (New-Object System.Collections.Generic.List[object]) })
    $root.Value.Add($list)
  }
  if ($list.Type -ne 9) { throw "servers i servers.dat er ikke en liste" }
  if ($list.Value.Items.Count -gt 0 -and $list.Value.ElemType -ne 10) { throw "servers i servers.dat har uventet innhold" }
  $list.Value.ElemType = 10

  $want = @($Servers | ForEach-Object { Normalize-Address $_.Ip })
  $changed = $false
  $kept = New-Object System.Collections.Generic.List[object]
  $present = @{}
  foreach ($entry in $list.Value.Items) {
    $ipTag = Nbt-Get $entry "ip"
    $ip = if ($ipTag) { Normalize-Address ([string]$ipTag.Value) } else { "" }
    # En gammel klubbadresse som ikke lenger er i KLUBB_SERVERS: fjernes (byttes ut med den nye under)
    if ($ip -and $Old -contains $ip -and $want -notcontains $ip) { $changed = $true; continue }
    if ($ip) { $present[$ip] = $true }
    $kept.Add($entry)
  }
  # Nye klubbservere øverst, i rekkefølgen fra KLUBB_SERVERS
  $add = @($Servers | Where-Object { -not $present.ContainsKey((Normalize-Address $_.Ip)) })
  for ($i = $add.Count - 1; $i -ge 0; $i--) {
    $c = Nbt-NewCompound
    $c.Add((Nbt-Tag 8 "name" $add[$i].Name))
    $c.Add((Nbt-Tag 8 "ip" $add[$i].Ip))
    $kept.Insert(0, $c)
    $changed = $true
  }
  if (-not $changed) { return $null }
  $list.Value.Items = $kept
  if (-not $created) { Backup-File $path $Label }
  New-Item -ItemType Directory -Force $GameDir | Out-Null
  $bytes = Write-Nbt $root
  [IO.File]::WriteAllBytes("$path.tmp", $bytes)
  Move-Item -LiteralPath "$path.tmp" -Destination $path -Force
  if ($created) { return "laget" }
  return "endret"
}

# KLUBB_INSTANCES: "Navn|loader|Minecraft-versjon", lages hvis de mangler (merket med EiraKlubbInstans)
function Ensure-ExtraInstances([string]$Root) {
  $lines = @(Split-Lines $KLUBB_INSTANCES)
  if ($lines.Count -eq 0) { return }
  $existing = @(MultiMC-Instances | Where-Object { $_.Root -eq $Root } |
    ForEach-Object { Ini-Get (Join-Path $_.Path "instance.cfg") "EiraKlubbInstans" } | Where-Object { $_ })
  foreach ($line in $lines) {
    $p = $line.Split('|')
    if ($p.Count -lt 3) { Log "Ugyldig linje i KLUBB_INSTANCES: $line"; continue }
    $name = $p[0].Trim(); $loader = $p[1].Trim().ToLowerInvariant(); $mc = $p[2].Trim()
    if ($existing -contains $name) { continue }
    if (@("vanilla", "fabric", "forge", "neoforge") -notcontains $loader) { Log "Ukjent loader i KLUBB_INSTANCES: $line"; continue }
    if (Test-MultiMCRunning $Root) { Log "MultiMC kjører, lager $name neste gang."; continue }
    $dir = Instances-Dir $Root
    New-Item -ItemType Directory -Force $dir | Out-Null
    New-MultiMCInstance $dir $name $loader $mc ([ordered]@{ EiraKlubbInstans = $name }) | Out-Null
  }
}

function Run-Part {
  $roots = @(MultiMC-Dirs)
  if ($roots.Count -eq 0) { Log "Fant ikke MultiMC, hopper over."; return }
  foreach ($root in $roots) {
    try { Ensure-ExtraInstances $root } catch { Log "KLUBB_INSTANCES i ${root}: $($_.Exception.Message)" }
  }

  # Servere i alle instanser
  $servers = @(Club-Servers)
  $old = @(Read-AddedAddresses)
  $made = 0; $changed = 0; $waiting = 0
  foreach ($inst in @(MultiMC-Instances)) {
    $label = Instance-Name $inst.Path
    try {
      if (Test-MinecraftRunning $inst.Path) { $waiting++; continue }
      switch (Update-ServersDat (Instance-GameDir $inst.Path) $servers $old $inst.Id) {
        "laget" { $made++ }
        "endret" { $changed++; Log "${label}: klubbserverne oppdatert i serverlisten." }
      }
    } catch { Log "${label}: fikk ikke oppdatert servers.dat ($($_.Exception.Message))." }
  }
  if ($made -gt 0) { Log "Serverliste med klubbserverne laget i $made instanser." }
  if ($waiting -gt 0) { Log "Minecraft kjører i $waiting instanser, serverlisten der oppdateres neste gang." }
  # Husk alle adresser vi noen gang har lagt inn, så en gammel adresse også fjernes der Minecraft kjørte nå
  Save-AddedAddresses (@($old) + @($servers | ForEach-Object { Normalize-Address $_.Ip }))

  # Gruppen: instanser med moden, klubbinstansene og KLUBB_INSTANCES
  if (-not $KLUBB_GROUP) { return }
  foreach ($root in $roots) {
    $ids = @(MultiMC-Instances | Where-Object { $_.Root -eq $root -and ((Has-HalisonMod $_.Path) -or (Is-ClubInstance $_.Path)) } |
      ForEach-Object { $_.Id })
    if ($ids.Count -eq 0) { continue }
    $dir = Instances-Dir $root
    $path = Join-Path $dir "instgroups.json"
    if (Test-MultiMCRunning $root) {
      # MultiMC skriver instgroups.json når den lukkes
      if (Set-InstanceGroup $dir $KLUBB_GROUP $ids -Check) { Log "MultiMC kjører, legger instansene i gruppen $KLUBB_GROUP neste gang." }
      continue
    }
    try {
      if (Set-InstanceGroup $dir $KLUBB_GROUP $ids) { Log "Gruppen ${KLUBB_GROUP}: $($ids -join ', ')." }
    } catch { Log "Fikk ikke oppdatert ${path}: $($_.Exception.Message)" }
  }
}
