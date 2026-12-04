# multimc: finner MultiMC uansett hvor den ligger under brukerens mapper, ellers installeres den i
# %LOCALAPPDATA%\Programs\MultiMC fra MULTIMC_URL. Oppdateres når nedlastingen endres (ETag), ikke mens MultiMC kjører.
# Setter også minnet Minecraft får (MULTIMC_MEMORY_MB, eller ut fra RAM hvis tom).

function Run-Part {
  Update-MultiMC
  Set-Memory
}

function Update-MultiMC {
  $etagFile = Join-Path $WS_STATE "multimc.etag"
  New-Item -ItemType Directory -Force $WS_STATE | Out-Null
  $dirs = @(MultiMC-Dirs)
  $fresh = $false
  if ($dirs.Count -eq 0) {
    $dirs = @(Join-Path $WS_LOCAL $MULTIMC_NEW_DIR)
    Log "MultiMC ikke funnet, installerer i $($dirs[0])."
    $fresh = $true
    Remove-Item -LiteralPath $etagFile -Force -ErrorAction SilentlyContinue
  }
  $etag = Get-ETag $MULTIMC_URL
  $old = if (Test-Path -LiteralPath $etagFile) { ([IO.File]::ReadAllText($etagFile)).Trim() } else { "" }
  if ($etag -and $etag -eq $old) { Log "MultiMC er oppdatert."; return }
  $running = @($dirs | Where-Object { Test-MultiMCRunning $_ })
  if ($running.Count -gt 0) { Log "MultiMC kjører, oppdaterer neste gang."; return }

  New-Item -ItemType Directory -Force $WS_TMP | Out-Null
  $zip = Join-Path $WS_TMP "multimc.zip"
  $unpacked = Join-Path $WS_TMP "multimc"
  Save-Url $MULTIMC_URL $zip
  Expand-Zip $zip $unpacked
  # Zip-filen har mappen MultiMC\ med programmet i
  $src = Join-Path $unpacked "MultiMC"
  if (-not (Test-Path -LiteralPath (Join-Path $src "MultiMC.exe"))) { Log "Fant ikke MultiMC.exe i nedlastingen, hopper over."; return }
  foreach ($d in $dirs) {
    New-Item -ItemType Directory -Force $d | Out-Null
    # Pakkes ut over den gamle; instances, innstillinger og kontoer blir liggende
    Copy-Item -Path (Join-Path $src "*") -Destination $d -Recurse -Force
    Log "MultiMC oppdatert i $d."
  }
  if ($etag) { Write-Utf8 $etagFile $etag }
  if ($fresh) { $WS_CACHE["mmcdirs"] = $dirs }
}

function Set-Memory {
  $mb = "$MULTIMC_MEMORY_MB"
  if (-not $mb) {
    # En tredel av RAM, mellom 2 og 4 GB, rundet ned til 512 MB
    $total = [long]((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1MB)
    $mb = [Math]::Floor($total / 3 / 512) * 512
    if ($mb -lt 2048) { $mb = 2048 }
    if ($mb -gt 4096) { $mb = 4096 }
  }
  foreach ($d in @(MultiMC-Dirs)) {
    if (Test-MultiMCRunning $d) { continue }   # MultiMC skriver filen når den lukkes
    if (Ini-Set (Join-Path $d "multimc.cfg") ([ordered]@{ MaxMemAlloc = "$mb"; MinMemAlloc = "512" })) {
      Log "MultiMC: Minecraft får $mb MB minne."
    }
  }
}
