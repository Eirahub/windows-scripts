# java: Eclipse Temurin JAVA_VERSIONS (17 21 25) som zip fra Adoptiums API, for brukeren, uten admin.
# Hver versjon ligger i %LOCALAPPDATA%\Programs\Temurin\<versjon>-<type> (f.eks. 21-jre). Mappenavnet er det samme
# etter oppdatering, så instansene beholder Java-stien. En Java som er i bruk oppdateres neste gang.

function Temurin-Base { return (Join-Path $WS_LOCAL "Programs\Temurin") }

function Install-Temurin([string]$Major) {
  $kind = $JAVA_KIND
  $base = Temurin-Base
  $dir = Join-Path $base "$Major-$kind"
  $verFile = Join-Path $dir "windows-scripts-versjon.txt"
  foreach ($leftover in "$dir.ny", "$dir.gammel") {
    if (Test-Path -LiteralPath $leftover) { Remove-Item -LiteralPath $leftover -Recurse -Force -ErrorAction SilentlyContinue }
  }

  $api = "https://api.adoptium.net/v3/assets/latest/$Major/hotspot?architecture=x64&image_type=$kind&os=windows&vendor=eclipse"
  $asset = @(Get-Json $api)
  if ($asset.Count -eq 0) { Log "Fant ingen Temurin $Major $kind for Windows."; return }
  $pkg = $asset[0].binary.package
  $release = [string]$asset[0].release_name
  $have = if (Test-Path -LiteralPath $verFile) { ([IO.File]::ReadAllText($verFile)).Trim() } else { "" }
  if ((Test-Path -LiteralPath (Join-Path $dir "bin\javaw.exe")) -and $have -eq $release) {
    Log "Java $Major ($release) er på plass."; return
  }

  Log "Installerer Java $Major ($release)."
  New-Item -ItemType Directory -Force $WS_TMP, $base | Out-Null
  $zip = Join-Path $WS_TMP $pkg.name
  Save-Url $pkg.link $zip
  if ($pkg.checksum -and -not (Test-Sha $zip $pkg.checksum)) { Log "Sjekksum feilet for $($pkg.name), hopper over."; return }
  Expand-Zip $zip "$dir.ny"
  Remove-Item -LiteralPath $zip -Force
  $top = @(Get-ChildItem -LiteralPath "$dir.ny" -Directory)
  if ($top.Count -ne 1 -or -not (Test-Path -LiteralPath (Join-Path $top[0].FullName "bin\javaw.exe"))) {
    Log "Uventet innhold i $($pkg.name), hopper over."; Remove-Item -LiteralPath "$dir.ny" -Recurse -Force; return
  }
  Write-Utf8 (Join-Path $top[0].FullName "windows-scripts-versjon.txt") $release
  if (Test-Path -LiteralPath $dir) {
    try { Rename-Item -LiteralPath $dir -NewName (Split-Path -Leaf "$dir.gammel") -ErrorAction Stop }
    catch { Log "Java $Major er i bruk (kjører Minecraft?), oppdaterer neste gang."; Remove-Item -LiteralPath "$dir.ny" -Recurse -Force; return }
  }
  Move-Item -LiteralPath $top[0].FullName -Destination $dir
  Remove-Item -LiteralPath "$dir.ny", "$dir.gammel" -Recurse -Force -ErrorAction SilentlyContinue
  Log "Java $Major ($release) installert i $dir."
}

function Run-Part {
  foreach ($v in Split-Words $JAVA_VERSIONS) {
    try { Install-Temurin $v }
    catch { Log "Java ${v}: $($_.Exception.Message)" }
  }
}
