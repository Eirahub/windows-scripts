# startmeny: mappen "Minecraft MultiMC" i brukerens Start-meny med
#  - MultiMC (MultiMC-ikonet)
#  - Oppdater Halison Code (Halison Code-ikonet): kjører run.ps1 -Modul halisoncode i et synlig vindu som venter på Enter
# Slås modulen av, fjernes mappen.

function Menu-Dir { return (Join-Path $WS_STARTMENU "Minecraft MultiMC") }

function Run-Part {
  $menu = Menu-Dir
  New-Item -ItemType Directory -Force $menu | Out-Null
  $dirs = @(MultiMC-Dirs)
  if ($dirs.Count -gt 0) {
    $exe = Join-Path $dirs[0] "MultiMC.exe"
    New-Shortcut -Path (Join-Path $menu "MultiMC.lnk") -Target $exe -Icon "$exe,0" -WorkDir $dirs[0] -Description "Minecraft med MultiMC"
  } else {
    Log "Fant ikke MultiMC, lager bare Oppdater Halison Code."
  }
  $run = Join-Path $WS_INSTALL "run.ps1"
  $icon = Join-Path $WS_INSTALL "files\halisoncode.ico"
  New-Shortcut -Path (Join-Path $menu "Oppdater Halison Code.lnk") -Target $WS_POWERSHELL `
    -Arguments "-NoProfile -ExecutionPolicy Bypass -File `"$run`" -Modul halisoncode -Vent" `
    -Icon "$icon,0" -WorkDir $WS_LOCAL -Description "Henter siste Halison Code til MultiMC-instansene"
}

function Uninstall-Part {
  $menu = Menu-Dir
  if (Test-Path -LiteralPath $menu) {
    Remove-Item -LiteralPath $menu -Recurse -Force
    Log "Fjernet Minecraft MultiMC fra Start-menyen."
  }
}
