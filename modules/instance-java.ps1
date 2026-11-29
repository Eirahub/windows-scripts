# instance-java: gir hver MultiMC-instans riktig Temurin-Java etter Minecraft-versjonen:
# 26.x: 25, 1.20.5 til 1.21.x: 21, 1.17 til 1.20.4: 17. Eldre versjoner røres ikke.
# Kjøres etter halisoncode, så nye klubbinstanser også får Java. Regelen (Java-MajorFor) står i lib\common.ps1.

function Run-Part {
  $waiting = 0
  foreach ($inst in @(MultiMC-Instances)) {
    $label = Instance-Name $inst.Path
    $info = Instance-Info $inst.Path
    if (-not $info.Mc) { continue }
    $major = Java-MajorFor $info.Mc
    if (-not $major) { continue }
    $java = Find-Java $major
    if (-not $java) { Log "${label}: Java $major er ikke installert."; continue }
    $want = [ordered]@{ OverrideJavaLocation = "true"; JavaPath = $java.Replace('\', '/') }
    $cfg = Join-Path $inst.Path "instance.cfg"
    if ((Ini-Get $cfg "OverrideJavaLocation") -eq "true" -and (Ini-Get $cfg "JavaPath") -eq $want.JavaPath) { continue }
    # MultiMC skriver instance.cfg selv mens den kjører
    if (Test-MultiMCRunning $inst.Root) { $waiting++; continue }
    if (Ini-Set $cfg $want) { Log "${label}: Java satt til $major." }
  }
  if ($waiting -gt 0) { Log "MultiMC kjører, setter Java for $waiting instanser neste gang." }
}
