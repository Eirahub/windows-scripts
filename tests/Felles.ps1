# Felles oppsett for testene. Dot-sources i BeforeAll: alle stier peker inn i $TestDrive,
# ingenting på maskinen (MultiMC, Start-menyen, Oppgaveplanlegging) røres.

$REPO = Split-Path -Parent $PSScriptRoot
$env:WS_LOCALAPPDATA = Join-Path $TestDrive "local"
$env:WS_APPDATA = Join-Path $TestDrive "roaming"
$env:WS_USERPROFILE = Join-Path $TestDrive "profil"
$env:WS_NO_TASK = "1"
$env:WS_NO_NET_WAIT = "1"
$WS_TMP = Join-Path $TestDrive "tmp"

. (Join-Path $REPO "lib\common.ps1")
. (Join-Path $REPO "lib\nbt.ps1")
. (Join-Path $REPO "config.ps1")

# Loggen samles i en liste i stedet for å skrives
$LOGS = New-Object System.Collections.Generic.List[string]
function Log([string]$Message) { $LOGS.Add($Message) }

# Tømmer TestDrive og det som huskes mellom testene
function Reset-TestEnv {
  Get-ChildItem -LiteralPath $TestDrive -Force | Remove-Item -Recurse -Force
  New-Item -ItemType Directory -Force $WS_PROFILE, $WS_TMP | Out-Null
  $WS_CACHE.Clear()
  $LOGS.Clear()
}

# En falsk MultiMC under brukerprofilen. Gir MultiMC-mappen.
function New-FakeMultiMC([string]$Sub = "Nedlastinger\MultiMC") {
  $root = Join-Path $WS_PROFILE $Sub
  New-Item -ItemType Directory -Force (Join-Path $root "instances") | Out-Null
  Set-Content -LiteralPath (Join-Path $root "MultiMC.exe") -Value "falsk"
  return $root
}

# En instans med loader og Minecraft-versjon, eventuelt med jarer i mods. Gir instansmappen.
function New-FakeInstance([string]$Root, [string]$Folder, [string]$Loader, [string]$Mc, [string[]]$Jars = @(), $Cfg = $null) {
  $dir = Join-Path (Join-Path $Root "instances") $Folder
  New-Item -ItemType Directory -Force (Join-Path $dir ".minecraft\mods") | Out-Null
  Write-Utf8 (Join-Path $dir "mmc-pack.json") (New-Pack $Loader $Mc "9.9.9")
  $c = [ordered]@{ InstanceType = "OneSix"; name = $Folder }
  if ($Cfg) { foreach ($k in $Cfg.Keys) { $c[$k] = $Cfg[$k] } }
  Ini-Set (Join-Path $dir "instance.cfg") $c | Out-Null
  foreach ($j in $Jars) { Set-Content -LiteralPath (Join-Path $dir ".minecraft\mods\$j") -Value "gammel $j" }
  return $dir
}

function Mods-In([string]$Dir) { @(Get-ChildItem -LiteralPath (Join-Path $Dir ".minecraft\mods") -File | ForEach-Object { $_.Name } | Sort-Object) }

# En release slik GitHub-APIet gir den
function New-FakeRelease([string]$Tag, [string[]]$Jars, [bool]$Pre = $true, [bool]$Draft = $false) {
  $assets = @($Jars | ForEach-Object { [pscustomobject]@{ name = $_; browser_download_url = "https://example.invalid/$Tag/$_" } })
  $assets += [pscustomobject]@{ name = "SHA256SUMS"; browser_download_url = "https://example.invalid/$Tag/SHA256SUMS" }
  return [pscustomobject]@{ tag_name = $Tag; draft = $Draft; prerelease = $Pre; assets = $assets }
}

# Jarene i v0.0.7 (fra gh release view v0.0.7 -R halisonworks/mod-halisoncode)
$JARS_007 = foreach ($l in "fabric", "neoforge") {
  foreach ($t in "1.21.1", "1.21.10", "1.21.11", "1.21.3", "1.21.4", "1.21.5", "1.21.8", "26.1.2", "26.2", "26.3") { "halisoncode-$l-$t-0.0.7.jar" }
}
