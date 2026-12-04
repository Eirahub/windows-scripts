<#
  Kjører modulene i config.ps1. Startes ved innlogging og hver 6. time, i bakgrunnen uten vindu.

    run.ps1                    alt: oppdater repoet fra GitHub, kjør modulene, rydd etter avslåtte moduler
    run.ps1 -Modul NAVN        bare én modul (også om den er slått av i config)
    run.ps1 -Modul NAVN -Vent  det samme, og vent på Enter til slutt (snarveien i Start-menyen)
    run.ps1 -Status            vis moduler, innstillinger og automatisk kjøring
    run.ps1 -Avinstaller       fjern automatisk kjøring, Start-meny-mappen og installmappen
    run.ps1 -Installer         sett opp automatisk kjøring og kjør alt (kalles av install.ps1)

  Fra PowerShell: powershell -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\windows-scripts\run.ps1" -Status
#>
param(
  [string]$Modul,
  [switch]$Vent,
  [switch]$Status,
  [switch]$Avinstaller,
  [switch]$Installer
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"   # Invoke-WebRequest er svært treg med fremdriftslinjen i PowerShell 5.1

$WS_SRC = $PSScriptRoot
$WS_TMP = Join-Path ([IO.Path]::GetTempPath()) "windows-scripts-$PID"
. (Join-Path $WS_SRC "lib\common.ps1")
. (Join-Path $WS_SRC "lib\nbt.ps1")

. (Join-Path $WS_SRC "config.ps1")
if (Test-Path -LiteralPath $WS_LOCAL_CONFIG) { . $WS_LOCAL_CONFIG }

Set-Tls12

# Invoke-Part <funksjon> <modul>: kjører én del av én modul i et eget scope, så en feil ikke stopper resten
function Invoke-Part([string]$Part, [string]$Name) {
  $file = Join-Path $WS_SRC "modules\$Name.ps1"
  if (-not (Test-Path -LiteralPath $file)) { Log "Fant ikke modulen $Name (modules\$Name.ps1)."; return }
  $MODULE = $Name
  try {
    & {
      . $file
      if (Get-Command $Part -CommandType Function -ErrorAction SilentlyContinue) { & $Part }
    }
  } catch {
    $where = if ($_.InvocationInfo.ScriptName) { " ($(Split-Path -Leaf $_.InvocationInfo.ScriptName):$($_.InvocationInfo.ScriptLineNumber))" } else { "" }
    Log "Modulen $Name feilet i ${Part}: $($_.Exception.Message)$where"
  }
}

function All-Modules { @(Get-ChildItem -LiteralPath (Join-Path $WS_SRC "modules") -Filter *.ps1 | ForEach-Object { $_.BaseName }) }

function Disabled-Modules {
  $on = Split-Words $MODULES
  @(All-Modules | Where-Object { $on -notcontains $_ })
}

# Henter siste versjon av repoet og starter den nye run.ps1 hvis noe er endret. Bare når vi kjører fra installmappen.
function Self-Update {
  if ($env:WS_UPDATED -eq "1" -or -not $REPO_ZIP) { return }
  if ([IO.Path]::GetFullPath($WS_SRC).TrimEnd('\') -ne [IO.Path]::GetFullPath($WS_INSTALL).TrimEnd('\')) { return }
  try { $new = Get-RepoTree $REPO_ZIP }
  catch { Log "Fikk ikke hentet ny versjon fra GitHub, bruker den jeg har. ($($_.Exception.Message))"; return }
  try {
    $err = Find-ParseError $new
    if ($err) { Log "Ny versjon fra GitHub har feil i $err, bruker den jeg har."; return }
    if (-not (Test-TreeChanged $new $WS_INSTALL)) { return }
    Replace-InstallDir $new $WS_INSTALL
  } catch {
    Log "Fikk ikke byttet til ny versjon, prøver neste gang. ($($_.Exception.Message))"; return
  } finally {
    Remove-Item -LiteralPath "$WS_INSTALL.ny" -Recurse -Force -ErrorAction SilentlyContinue
  }
  Log "Oppdatert fra GitHub, starter ny versjon."
  return $true
}

# Er noen fil ny, endret eller fjernet? (lokale filer i $WS_KEEP teller ikke)
function Test-TreeChanged([string]$New, [string]$Old) {
  $list = {
    param($root)
    Get-ChildItem -LiteralPath $root -Recurse -File | ForEach-Object { $_.FullName.Substring($root.Length + 1) } |
      Where-Object { $rel = $_; -not ($WS_KEEP | Where-Object { $rel -eq $_ -or $rel.StartsWith("$_\") }) } | Sort-Object
  }
  $a = @(& $list $New); $b = @(& $list $Old)
  if (($a -join "|") -ne ($b -join "|")) { return $true }
  foreach ($rel in $a) {
    if ((Get-FileHash -LiteralPath (Join-Path $New $rel)).Hash -ne (Get-FileHash -LiteralPath (Join-Path $Old $rel)).Hash) { return $true }
  }
  return $false
}

function Show-Status {
  Write-Host "Mappe:        $WS_SRC"
  Write-Host "På:           $MODULES"
  Write-Host "Av:           $((Disabled-Modules) -join ' ')"
  Write-Host "Lokal config: $(if (Test-Path -LiteralPath $WS_LOCAL_CONFIG) { $WS_LOCAL_CONFIG } else { 'ingen' })"
  Write-Host "Logg:         $WS_LOG"
  $lnk = Join-Path $WS_STARTUP "Eirahub windows-scripts.lnk"
  Write-Host "Oppstart:     $(if (Test-Path -LiteralPath $lnk) { $lnk } else { 'ingen snarvei' })"
  if ($env:WS_NO_TASK -ne "1") {
    try {
      $t = Get-ScheduledTask -TaskName $WS_TASK -ErrorAction Stop
      $i = $t | Get-ScheduledTaskInfo
      $triggers = @($t.Triggers | ForEach-Object { $_.CimClass.CimClassName -replace '^MSFT_Task|Trigger$', '' }) -join ", "
      Write-Host "Oppgave:      $WS_TASK ($($t.State), utløsere: $triggers, sist: $($i.LastRunTime), neste: $($i.NextRunTime))"
    } catch { Write-Host "Oppgave:      ingen" }
  }
  Write-Host "MultiMC:      $((MultiMC-Dirs) -join ', ')"
}

function Invoke-Uninstall {
  foreach ($m in All-Modules) { Invoke-Part "Uninstall-Part" $m }
  Unregister-Autostart
  Remove-Item -LiteralPath $WS_TMP -Recurse -Force -ErrorAction SilentlyContinue
  if (Test-Path -LiteralPath $WS_INSTALL) {
    try { Remove-Item -LiteralPath $WS_INSTALL -Recurse -Force -ErrorAction Stop }
    catch { Write-Host "Fikk ikke slettet alt i $WS_INSTALL ($($_.Exception.Message)). Slett mappen for hånd." }
  }
  Write-Host "Fjernet. MultiMC, Java, instanser og mods er latt være."
}

# Bare én kjøring om gangen (bakgrunnskjøring og Start-menyen kan treffe hverandre)
function Enter-Lock([bool]$Wait) {
  $script:WS_MUTEX = New-Object Threading.Mutex($false, "Local\Eirahub-windows-scripts")
  try {
    if ($script:WS_MUTEX.WaitOne(0)) { return $true }
    if (-not $Wait) { return $false }
    Write-Host "Venter på at en annen kjøring blir ferdig..."
    return $script:WS_MUTEX.WaitOne(900000)
  } catch [Threading.AbandonedMutexException] { return $true }
}

function Exit-Lock { try { $script:WS_MUTEX.ReleaseMutex() } catch { } }

function Invoke-All {
  foreach ($m in Split-Words $MODULES) { Invoke-Part "Run-Part" $m }
  foreach ($m in Disabled-Modules) { Invoke-Part "Uninstall-Part" $m }
  Prune-Backups
}

# Hovedløpet. Setter $script:WS_CODE ved feil.
function Main {
  if ($Status) { Show-Status; return }
  if ($Avinstaller) { Invoke-Uninstall; return }

  if ($Modul) {
    if (-not (Enter-Lock $true)) { Write-Host "En annen kjøring holder på, prøv igjen senere."; $script:WS_CODE = 1; return }
    try { Invoke-Part "Run-Part" $Modul } finally { Exit-Lock }
    return
  }

  New-Item -ItemType Directory -Force $WS_INSTALL | Out-Null
  if ($Installer) {
    if (-not (Enter-Lock $true)) { Write-Host "En annen kjøring holder på, prøv igjen senere."; $script:WS_CODE = 1; return }
    try {
      Log "=== Installert, første kjøring ==="
      Register-Autostart
      Invoke-All
      Log "=== Ferdig ==="
    } finally { Exit-Lock }
    return
  }

  # Vanlig kjøring i bakgrunnen
  if (-not (Enter-Lock $false)) { return }
  $restart = $false
  try {
    if ($env:WS_UPDATED -ne "1") { Trim-Log }
    Log "=== Start ==="
    if (-not (Wait-ForNet)) { Log "Ingen nett, prøver ved neste kjøring."; return }
    if (Self-Update) { $restart = $true; return }
    Invoke-All
    Log "=== Ferdig ==="
  } finally {
    Exit-Lock
    if ($restart) {
      $env:WS_UPDATED = "1"
      $exe = (Get-Process -Id $PID).Path
      & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $WS_INSTALL "run.ps1")
      $script:WS_CODE = $LASTEXITCODE
    }
  }
}

$WS_CODE = 0
Push-Location -LiteralPath ([IO.Path]::GetTempPath())   # installmappen må kunne byttes ut
try { Main }
catch { Log "Feil: $($_.Exception.Message)"; $WS_CODE = 1 }
finally {
  Pop-Location
  Remove-Item -LiteralPath $WS_TMP -Recurse -Force -ErrorAction SilentlyContinue
  if ($Vent) { Read-Host "Ferdig. Trykk Enter for å lukke vinduet" | Out-Null }
}
exit $WS_CODE
