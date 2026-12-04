# install.ps1 og run.ps1: Windows-versjonen, låst PowerShell, filkoding, og en hel installasjon,
# oppdatering og avinstallering i $TestDrive (uten nett, uten oppgave i Oppgaveplanlegging).

BeforeAll {
  $REPO = Split-Path -Parent $PSScriptRoot
  $env:WS_INSTALL_NO_MAIN = "1"
  # Lest som UTF-8, slik irm gjør det (filen er uten BOM, så . install.ps1 i PowerShell 5.1 ville lest æøå feil)
  . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $REPO "install.ps1"))))
  $env:WS_INSTALL_NO_MAIN = $null
}

Describe "Windows-versjonen" {
  It "stopper på <Navn> med melding på norsk og engelsk" -TestCases @(
    @{ Navn = "Windows 7"; V = "6.1.7601" }, @{ Navn = "Windows 8"; V = "6.2.9200" }, @{ Navn = "Windows 8.1"; V = "6.3.9600" }
  ) {
    $m = Test-WindowsSupport -Version $V -Platform "Win32NT" -Is64 $true
    $m | Should -Match "Dette krever Windows 10 eller nyere"
    $m | Should -Match "This requires Windows 10 or newer"
  }

  It "godtar <Navn>" -TestCases @(
    @{ Navn = "Windows 10 22H2"; V = "10.0.19045" }, @{ Navn = "Windows 11 23H2"; V = "10.0.22631" }, @{ Navn = "Windows 11 24H2"; V = "10.0.26100" }
  ) {
    Test-WindowsSupport -Version $V -Platform "Win32NT" -Is64 $true | Should -BeNullOrEmpty
  }

  It "stopper på 32-bit og på andre systemer enn Windows" {
    Test-WindowsSupport -Version "10.0.19045" -Platform "Win32NT" -Is64 $false | Should -Match "64-bit"
    Test-WindowsSupport -Version "6.0" -Platform "Unix" -Is64 $true | Should -Match "Windows 10"
  }

  It "godtar denne maskinen" {
    Test-WindowsSupport | Should -BeNullOrEmpty
  }

  It "sier tydelig fra når PowerShell er låst" {
    Test-LanguageMode "ConstrainedLanguage" | Should -Match "PowerShell er låst"
    Test-LanguageMode "FullLanguage" | Should -BeNullOrEmpty
  }
}

Describe "Filene i repoet" {
  BeforeAll {
    $files = @(Get-ChildItem -LiteralPath $REPO -Recurse -File -Include *.ps1, *.md, *.json | Where-Object { $_.FullName -notmatch '\\\.git\\' })
  }

  It "install.ps1 er uten BOM (irm | iex tåler ikke BOM)" {
    [IO.File]::ReadAllBytes((Join-Path $REPO "install.ps1"))[0] | Should -Not -Be 0xEF
  }

  It "<Name> har BOM, så Windows PowerShell 5.1 leser æøå riktig" -TestCases @(
    Get-ChildItem -LiteralPath (Split-Path -Parent $PSScriptRoot) -Recurse -File -Filter *.ps1 | Where-Object { $_.Name -ne "install.ps1" } |
      ForEach-Object { @{ Name = $_.Name; Path = $_.FullName } }
  ) {
    $b = [IO.File]::ReadAllBytes($Path)
    "{0:X2}{1:X2}{2:X2}" -f $b[0], $b[1], $b[2] | Should -Be "EFBBBF"
  }

  It "alle .ps1 kan leses av PowerShell-parseren" {
    foreach ($f in $files | Where-Object { $_.Extension -eq ".ps1" }) {
      $t = $null; $e = $null
      [void][Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$t, [ref]$e)
      "$($f.Name): $($e.Count) feil $(@($e | ForEach-Object { $_.Message }) -join '; ')" | Should -Be "$($f.Name): 0 feil "
    }
  }

  It "ingen tankestreker (em dash) i tekst" {
    foreach ($f in $files) {
      $hit = Select-String -LiteralPath $f.FullName -Pattern ([string][char]0x2014) -SimpleMatch
      "$($f.Name): $(@($hit).Count)" | Should -Be "$($f.Name): 0"
    }
  }

  It "install.ps1 virker gjennom Invoke-Expression (irm | iex)" {
    $env:WS_INSTALL_NO_MAIN = "1"
    try {
      $text = [IO.File]::ReadAllText((Join-Path $REPO "install.ps1"))
      & { Invoke-Expression $text; Get-Command Install-WindowsScripts -CommandType Function } | Should -Not -BeNullOrEmpty
    } finally { $env:WS_INSTALL_NO_MAIN = $null }
  }
}

Describe "Installasjon, oppdatering og avinstallering (i TestDrive)" {
  BeforeAll {
    $ps = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    $local = Join-Path $TestDrive "local"
    $roaming = Join-Path $TestDrive "roaming"
    $dir = Join-Path $local "windows-scripts"
    $startup = Join-Path $roaming "Microsoft\Windows\Start Menu\Programs\Startup\Eirahub windows-scripts.lnk"

    # Zip som codeload lager: én mappe windows-scripts-main\ med repoet
    function New-RepoZip([string]$Name, [scriptblock]$Change) {
      $src = Join-Path $TestDrive "src-$Name"
      $top = Join-Path $src "windows-scripts-main"
      New-Item -ItemType Directory -Force $top | Out-Null
      foreach ($item in "run.ps1", "config.ps1", "install.ps1", "lib", "modules", "files") {
        Copy-Item -LiteralPath (Join-Path $REPO $item) -Destination $top -Recurse
      }
      if ($Change) { & $Change $top }
      $zip = Join-Path $TestDrive "$Name.zip"
      Add-Type -AssemblyName System.IO.Compression.FileSystem
      [IO.Compression.ZipFile]::CreateFromDirectory($src, $zip)
      return $zip
    }

    function Invoke-Child([string]$Script) {
      # Eget PowerShell-vindu med stiene inn i TestDrive, som install.ps1 kjøres av brukeren
      $env:WS_LOCALAPPDATA = $local; $env:WS_APPDATA = $roaming; $env:WS_USERPROFILE = Join-Path $TestDrive "profil"
      $env:WS_NO_TASK = "1"; $env:WS_NO_NET_WAIT = "1"
      try { & $ps -NoProfile -ExecutionPolicy Bypass -Command $Script 2>&1 | Out-String }
      finally {
        foreach ($v in "WS_LOCALAPPDATA", "WS_APPDATA", "WS_USERPROFILE", "WS_NO_TASK", "WS_NO_NET_WAIT", "WS_REPO_ZIP") {
          Remove-Item -LiteralPath "Env:$v" -ErrorAction SilentlyContinue
        }
      }
    }

    $zip1 = New-RepoZip "v1" $null
    # Ingen moduler (de trenger nett), bare oppsettet rundt
    New-Item -ItemType Directory -Force $dir | Out-Null
    $localConfig = "`$MODULES = `"`"`r`n`$REPO_ZIP = `"$zip1`"`r`n"
    [IO.File]::WriteAllText((Join-Path $dir "config.local.ps1"), $localConfig, (New-Object Text.UTF8Encoding($true)))
  }

  It "installerer fra zip, beholder config.local.ps1 og lager oppstartssnarveien" {
    $env:WS_REPO_ZIP = $zip1
    # Som irm | iex, men fra filen i stedet for GitHub
    $out = Invoke-Child "Get-Content -Raw -Encoding UTF8 '$((Join-Path $REPO 'install.ps1'))' | iex"
    $out | Should -Match "Ferdig"
    Test-Path -LiteralPath (Join-Path $dir "run.ps1") | Should -BeTrue
    Test-Path -LiteralPath (Join-Path $dir "files\halisoncode.ico") | Should -BeTrue
    Get-Content -Raw -LiteralPath (Join-Path $dir "config.local.ps1") | Should -Match 'MODULES = ""'
    Test-Path -LiteralPath $startup | Should -BeTrue
    $lnk = (New-Object -ComObject WScript.Shell).CreateShortcut($startup)
    $lnk.TargetPath | Should -Match "conhost.exe$"
    $lnk.Arguments | Should -Match "^--headless .*powershell.exe.* -File .*run.ps1"
    Get-Content -Raw -LiteralPath (Join-Path $dir "windows-scripts.log") | Should -Match "=== Ferdig ==="
  }

  It "oppdaterer seg selv når repoet er endret, og starter den nye versjonen" {
    $zip2 = New-RepoZip "v2" {
      param($top)
      [IO.File]::WriteAllText((Join-Path $top "modules\ny-modul.ps1"), "function Run-Part { Log 'ny modul kjørte' }", (New-Object Text.UTF8Encoding($true)))
    }
    $c = "`$MODULES = `"ny-modul`"`r`n`$REPO_ZIP = `"$zip2`"`r`n"
    [IO.File]::WriteAllText((Join-Path $dir "config.local.ps1"), $c, (New-Object Text.UTF8Encoding($true)))
    Invoke-Child "& '$dir\run.ps1'" | Out-Null
    Test-Path -LiteralPath (Join-Path $dir "modules\ny-modul.ps1") | Should -BeTrue
    $log = Get-Content -Raw -LiteralPath (Join-Path $dir "windows-scripts.log")
    $log | Should -Match "Oppdatert fra GitHub, starter ny versjon"
    $log | Should -Match "ny-modul: ny modul kjørte"
    Get-Content -Raw -LiteralPath (Join-Path $dir "config.local.ps1") | Should -Match "ny-modul"
  }

  It "tar ikke i bruk en ny versjon med syntaksfeil" {
    $zip3 = New-RepoZip "v3" { param($top) Set-Content -LiteralPath (Join-Path $top "modules\klubb.ps1") -Value "function Run-Part {" }
    $c = "`$MODULES = `"`"`r`n`$REPO_ZIP = `"$zip3`"`r`n"
    [IO.File]::WriteAllText((Join-Path $dir "config.local.ps1"), $c, (New-Object Text.UTF8Encoding($true)))
    Invoke-Child "& '$dir\run.ps1'" | Out-Null
    Get-Content -Raw -LiteralPath (Join-Path $dir "windows-scripts.log") | Should -Match "har feil i modules\\klubb.ps1"
    Get-Content -Raw -LiteralPath (Join-Path $dir "modules\klubb.ps1") | Should -Match "Update-ServersDat"
  }

  It "viser status" {
    $out = Invoke-Child "& '$dir\run.ps1' -Status"
    $out | Should -Match "Lokal config: .*config.local.ps1"
    $out | Should -Match "Oppstart: .*Eirahub windows-scripts.lnk"
  }

  It "avinstallerer: fjerner snarveien, Start-meny-mappen og installmappen" {
    $menu = Join-Path $roaming "Microsoft\Windows\Start Menu\Programs\Minecraft MultiMC"
    New-Item -ItemType Directory -Force $menu | Out-Null
    $env:WS_REPO_ZIP = $zip1
    Invoke-Child "& ([scriptblock]::Create((Get-Content -Raw -Encoding UTF8 '$((Join-Path $REPO 'install.ps1'))'))) -Avinstaller" | Out-Null
    Test-Path -LiteralPath $dir | Should -BeFalse
    Test-Path -LiteralPath $startup | Should -BeFalse
    Test-Path -LiteralPath $menu | Should -BeFalse
  }
}
