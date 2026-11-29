# Installerer windows-scripts for brukeren som kjører den, uten admin. Kjøres én gang (eller på nytt for å oppdatere).
# Lim inn i PowerShell:
#
#   irm https://raw.githubusercontent.com/Eirahub/windows-scripts/main/install.ps1 | iex
#
# Fjern igjen:
#
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/Eirahub/windows-scripts/main/install.ps1))) -Avinstaller
#
# Denne filen lagres uten BOM (irm | iex tåler ikke BOM). De andre .ps1-filene har BOM, ellers leser
# Windows PowerShell 5.1 æøå feil. Bruk aldri exit her: skriptet kjører i brukerens eget PowerShell-vindu.
param([switch]$Avinstaller)

# Gir en feilmelding hvis denne Windows-en ikke støttes, ellers $null
function Test-WindowsSupport {
  param(
    [version]$Version = [Environment]::OSVersion.Version,
    [string]$Platform = [string][Environment]::OSVersion.Platform,
    [bool]$Is64 = [Environment]::Is64BitOperatingSystem
  )
  if ($Platform -ne "Win32NT" -or $Version.Major -lt 10) {
    return "Dette krever Windows 10 eller nyere. Windows 7, 8 og 8.1 støttes ikke (Java 21 og 25 virker ikke der).`n" +
           "This requires Windows 10 or newer. Windows 7, 8 and 8.1 are not supported."
  }
  if (-not $Is64) {
    return "Dette krever 64-bit Windows 10 eller 11.`nThis requires 64-bit Windows 10 or 11."
  }
  return $null
}

# Gir en feilmelding hvis PowerShell er låst (AppLocker, låst språkmodus på jobb- eller skole-PC), ellers $null
function Test-LanguageMode([string]$Mode = [string]$ExecutionContext.SessionState.LanguageMode) {
  if ($Mode -ne "FullLanguage") {
    return "PowerShell er låst på denne PC-en (språkmodus $Mode, vanlig på jobb- og skole-PC-er), så oppsettet kan ikke kjøres her.`n" +
           "PowerShell is locked down on this PC (language mode $Mode), so the setup cannot run here."
  }
  return $null
}

function Write-Stop([string]$Message) { Write-Host ""; Write-Host $Message -ForegroundColor Red; Write-Host "" }

function Install-WindowsScripts([bool]$Remove) {
  $err = Test-LanguageMode
  if (-not $err) { $err = Test-WindowsSupport }
  if ($err) { Write-Stop $err; return }

  $ErrorActionPreference = "Stop"
  $ProgressPreference = "SilentlyContinue"
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

  $local = if ($env:WS_LOCALAPPDATA) { $env:WS_LOCALAPPDATA } else { $env:LOCALAPPDATA }
  $dir = Join-Path $local "windows-scripts"
  $ps = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
  $run = Join-Path $dir "run.ps1"

  if ($Remove) {
    if (Test-Path -LiteralPath $run) { & $ps -NoProfile -ExecutionPolicy Bypass -File $run -Avinstaller }
    if (Test-Path -LiteralPath $dir) {
      Write-Stop "Fikk ikke fjernet alt. Slett $dir for hånd, og oppgaven `"Eirahub windows-scripts ($env:USERNAME)`" i Oppgaveplanlegging."
    }
    return
  }

  # Hent repoet som zip og sjekk hver fil med PowerShell-parseren før noe byttes ut
  $zipUrl = if ($env:WS_REPO_ZIP) { $env:WS_REPO_ZIP } else { "https://codeload.github.com/Eirahub/windows-scripts/zip/refs/heads/main" }
  $work = "$dir.ny"
  try {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
    New-Item -ItemType Directory -Force "$work\zip" | Out-Null
    Write-Host "Henter $zipUrl"
    if ($zipUrl -match '^https?://') { Invoke-WebRequest -UseBasicParsing -Uri $zipUrl -OutFile "$work\repo.zip" }
    else { Copy-Item -LiteralPath $zipUrl -Destination "$work\repo.zip" }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory("$work\repo.zip", "$work\zip")
    $new = @(Get-ChildItem -LiteralPath "$work\zip" -Directory)[0].FullName
    foreach ($f in Get-ChildItem -LiteralPath $new -Recurse -File -Filter *.ps1) {
      $tokens = $null; $errors = $null
      [void][Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
      if ($errors.Count -gt 0) { throw "feil i $($f.Name): $($errors[0].Message)" }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $new "run.ps1"))) { throw "run.ps1 mangler i nedlastingen" }

    # Bytt installmappen. Lokale filer tas med (samme liste som WS_KEEP i lib\common.ps1).
    foreach ($k in "config.local.ps1", "windows-scripts.log", "tilstand") {
      $p = Join-Path $dir $k
      if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination (Join-Path $new $k) -Recurse -Force }
    }
    if (Test-Path -LiteralPath "$dir.gammel") { Remove-Item -LiteralPath "$dir.gammel" -Recurse -Force }
    if (Test-Path -LiteralPath $dir) { Rename-Item -LiteralPath $dir -NewName "windows-scripts.gammel" }
    Move-Item -LiteralPath $new -Destination $dir
    Remove-Item -LiteralPath "$dir.gammel" -Recurse -Force -ErrorAction SilentlyContinue
  } catch {
    Write-Stop "Installasjonen feilet: $($_.Exception.Message)`nInstallation failed. Prøv igjen senere."
    return
  } finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
  }

  $localConfig = Join-Path $dir "config.local.ps1"
  if (-not (Test-Path -LiteralPath $localConfig)) {
    $text = "# Innstillinger bare for denne PC-en. Overstyrer config.ps1 fra GitHub.`r`n# Eksempler:`r`n" +
            "#   `$MODULES = `"multimc java halisoncode instance-java klubb`"   # uten startmeny`r`n" +
            "#   `$MULTIMC_MEMORY_MB = `"4096`"`r`n"
    [IO.File]::WriteAllText($localConfig, $text, (New-Object Text.UTF8Encoding($true)))
  }

  # Kan PowerShell kjøre skriptfiler her? (gruppepolicy kan blokkere det selv med -ExecutionPolicy Bypass)
  & $ps -NoProfile -ExecutionPolicy Bypass -File $run -Status *> $null
  if ($LASTEXITCODE -ne 0) {
    Write-Stop ("Windows lar ikke PowerShell kjøre skriptfiler på denne PC-en (gruppepolicy eller AppLocker), så automatisk oppdatering virker ikke.`n" +
                "Windows does not allow PowerShell script files on this PC, so automatic updates cannot work.`n" +
                "Fjern filene igjen med: Remove-Item -Recurse -Force `"$dir`"")
    return
  }

  Write-Host "Installert i $dir. Kjører første gang nå, det tar noen minutter..."
  & $ps -NoProfile -ExecutionPolicy Bypass -File $run -Installer
  Write-Host ""
  if ($LASTEXITCODE -eq 0) {
    Write-Host "Ferdig. Start MultiMC fra Start-menyen (Minecraft MultiMC) og logg inn med Microsoft-kontoen." -ForegroundColor Green
  } else {
    Write-Stop "Første kjøring feilet. Se loggen: $(Join-Path $dir 'windows-scripts.log')"
  }
  Write-Host "Loggen: $(Join-Path $dir 'windows-scripts.log')"
}

if ($env:WS_INSTALL_NO_MAIN -ne "1") { Install-WindowsScripts $Avinstaller.IsPresent }
