# Regelen for Halison Code i MultiMC: modules\halisoncode.ps1. Ingen nettverk: releases, jarer og loader-versjoner er falske.

BeforeAll {
  . (Join-Path $PSScriptRoot "Felles.ps1")
  . (Join-Path $REPO "modules\halisoncode.ps1")
}

Describe "Target-For (holdes i takt med ubuntu-scripts og setup-multimc.ps1)" {
  It "<Mc> bruker jaren for <Target>" -TestCases @(
    @{ Mc = "1.21"; Target = "1.21.1" }, @{ Mc = "1.21.1"; Target = "1.21.1" },
    @{ Mc = "1.21.2"; Target = "1.21.3" }, @{ Mc = "1.21.3"; Target = "1.21.3" },
    @{ Mc = "1.21.4"; Target = "1.21.4" }, @{ Mc = "1.21.5"; Target = "1.21.5" },
    @{ Mc = "1.21.6"; Target = "1.21.8" }, @{ Mc = "1.21.7"; Target = "1.21.8" }, @{ Mc = "1.21.8"; Target = "1.21.8" },
    @{ Mc = "1.21.9"; Target = "1.21.10" }, @{ Mc = "1.21.10"; Target = "1.21.10" },
    @{ Mc = "1.21.11"; Target = "1.21.11" },
    @{ Mc = "26.1"; Target = "26.1.2" }, @{ Mc = "26.1.1"; Target = "26.1.2" }, @{ Mc = "26.1.2"; Target = "26.1.2" },
    @{ Mc = "26.2"; Target = "26.2" }, @{ Mc = "26.3"; Target = "26.3" }, @{ Mc = "1.20.1"; Target = "1.20.1" }
  ) {
    Target-For $Mc | Should -Be $Target
  }
}

Describe "Valg av jar og nyeste versjon per loader" {
  BeforeAll {
    $releases = @(
      (New-FakeRelease "v0.0.8" @("halisoncode-fabric-26.3-0.0.8.jar", "halisoncode-neoforge-26.3-0.0.8.jar", "halisoncode-fabric-26.3-0.0.8-sources.jar")),
      (New-FakeRelease "v0.0.7" $JARS_007)
    )
  }

  It "velger nyeste release som har jar for loader og target" {
    $p = Pick-Release $releases "fabric" "26.3"
    $p.Tag | Should -Be "v0.0.8"
    $p.Name | Should -Be "halisoncode-fabric-26.3-0.0.8.jar"
    $p.Sums | Should -Be "https://example.invalid/v0.0.8/SHA256SUMS"
  }

  It "går til en eldre release når den nyeste ikke har jar for versjonen" {
    (Pick-Release $releases "neoforge" "1.21.1").Name | Should -Be "halisoncode-neoforge-1.21.1-0.0.7.jar"
  }

  It "gir ingenting når ingen release har jar (Forge i dag, eller en for gammel versjon)" {
    Pick-Release $releases "forge" "1.20.1" | Should -BeNullOrEmpty
    Pick-Release $releases "fabric" "1.20.1" | Should -BeNullOrEmpty
  }

  It "tar ikke -sources.jar" {
    Jar-Parts "halisoncode-fabric-26.3-0.0.8-sources.jar" | Should -BeNullOrEmpty
    (Jar-Parts "halisoncode-neoforge-1.21.11-0.0.7.jar").Target | Should -Be "1.21.11"
  }

  It "finner nyeste Minecraft-versjon per loader i en release" {
    Newest-Target $releases[1] "fabric" | Should -Be "26.3"
    Newest-Target $releases[1] "neoforge" | Should -Be "26.3"
    Newest-Target $releases[1] "forge" | Should -BeNullOrEmpty
    Newest-Target (New-FakeRelease "x" @("halisoncode-fabric-1.21.11-1.jar", "halisoncode-fabric-26.1.2-1.jar", "halisoncode-fabric-1.21.9-1.jar")) "fabric" |
      Should -Be "26.1.2"
  }

  It "navngir klubbinstansen <Loader> Minecraft <versjon>" {
    Club-Name "fabric" "26.3" | Should -Be "Fabric Minecraft 26.3"
    Club-Name "neoforge" "26.3" | Should -Be "Neoforge Minecraft 26.3"
    Club-Name "forge" "1.20.1" | Should -Be "Forge Minecraft 1.20.1"
  }
}

Describe "Get-HalisonReleases" {
  BeforeEach { Reset-TestEnv }

  It "hopper over utkast, og over forhåndsutgivelser når HALISON_PRERELEASE ikke er 1" {
    Mock Get-Json { @(
      (New-FakeRelease "v0.1.1-utkast" @() $false $true),
      (New-FakeRelease "v0.1.0" @() $false),
      (New-FakeRelease "v0.0.7" @() $true)) }
    $HALISON_PRERELEASE = 0
    @(Get-HalisonReleases | ForEach-Object { $_.tag_name }) | Should -Be @("v0.1.0")
    $WS_CACHE.Clear()
    $HALISON_PRERELEASE = 1
    @(Get-HalisonReleases | ForEach-Object { $_.tag_name }) | Should -Be @("v0.1.0", "v0.0.7")
  }
}

Describe "Regelen i MultiMC" {
  BeforeEach {
    Reset-TestEnv
    $script:mmc = New-FakeMultiMC
    $WS_CACHE["releases"] = @(New-FakeRelease "v0.0.7" $JARS_007)
    Mock Test-MultiMCRunning { $false }
    Mock Test-MinecraftRunning { $false }
    Mock Get-LoaderVersion { "1.2.3" }
    Mock Get-ModJar {
      $d = Join-Path $TestDrive "nedlastet"; New-Item -ItemType Directory -Force $d | Out-Null
      $f = Join-Path $d $Pick.Name; Set-Content -LiteralPath $f -Value "ny"; $f
    }
    Mock Get-FabricApiJar {
      $d = Join-Path $TestDrive "nedlastet"; New-Item -ItemType Directory -Force $d | Out-Null
      $f = Join-Path $d "fabric-api-0.1.0+$Mc.jar"; Set-Content -LiteralPath $f -Value "api"; $f
    }
  }

  BeforeAll {
    function Club([string]$Loader) {
      @(MultiMC-Instances | Where-Object { (Ini-Get (Join-Path $_.Path "instance.cfg") "EiraKlubbLoader") -eq $Loader })
    }
  }

  It "oppdaterer en instans som har moden, og tar backup av den gamle jaren" {
    $i = New-FakeInstance $mmc "Min instans" "fabric" "1.21.1" @("halisoncode-fabric-1.21.1-0.0.6.jar", "sodium.jar")
    Run-Part
    Mods-In $i | Should -Be @("fabric-api-0.1.0+1.21.1.jar", "halisoncode-fabric-1.21.1-0.0.7.jar", "sodium.jar")
    @(Get-ChildItem -LiteralPath (Join-Path $WS_STATE "backup") -Recurse -File).Name | Should -Contain "halisoncode-fabric-1.21.1-0.0.6.jar"
  }

  It "oppdaterer det gamle navnet codeling-*.jar, og NeoForge uten Fabric API" {
    $i = New-FakeInstance $mmc "Gammel" "neoforge" "1.21.8" @("codeling-neoforge-1.21.8-0.0.3.jar")
    Run-Part
    Mods-In $i | Should -Be @("halisoncode-neoforge-1.21.8-0.0.7.jar")
  }

  It "bruker target-jaren for versjoner uten egen jar (1.21.6 får 1.21.8)" {
    $i = New-FakeInstance $mmc "Seks" "fabric" "1.21.6" @("halisoncode-fabric-1.21.8-0.0.5.jar")
    Run-Part
    Mods-In $i | Should -Contain "halisoncode-fabric-1.21.8-0.0.7.jar"
  }

  It "lar en instans uten moden være, også med Halison i navnet" {
    $i = New-FakeInstance $mmc "Halison Code 26.3" "fabric" "26.3" @("sodium.jar")
    Run-Part
    Mods-In $i | Should -Be @("sodium.jar")
  }

  It "lar en instans med moden være når ingen release har jar for versjonen, og sier det" {
    $i = New-FakeInstance $mmc "Gammel versjon" "fabric" "1.20.1" @("halisoncode-fabric-1.20.1-0.0.1.jar")
    Run-Part
    Mods-In $i | Should -Be @("halisoncode-fabric-1.20.1-0.0.1.jar")
    $LOGS | Should -Contain "Gammel versjon: ingen Halison Code-jar for fabric 1.20.1, lar instansen være."
  }

  It "sier fra om en instans med moden uten loader" {
    New-FakeInstance $mmc "Vanilla" "vanilla" "1.21.1" @("halisoncode-fabric-1.21.1-0.0.6.jar") | Out-Null
    Run-Part
    ($LOGS -join "`n") | Should -Match "Vanilla: har ikke Fabric, Forge eller NeoForge"
  }

  It "lager én klubbinstans per loader på nyeste versjon, og ingen Forge uten Forge-jar" {
    Run-Part
    $f = @(Club "fabric"); $n = @(Club "neoforge")
    $f.Count | Should -Be 1; $n.Count | Should -Be 1
    @(Club "forge").Count | Should -Be 0
    $f[0].Id | Should -Be "Fabric Minecraft 26.3"
    $n[0].Id | Should -Be "Neoforge Minecraft 26.3"
    Instance-Name $f[0].Path | Should -Be "Fabric Minecraft 26.3"
    Ini-Get (Join-Path $f[0].Path "instance.cfg") "EiraKlubbMinecraft" | Should -Be "26.3"
    (Instance-Info $f[0].Path).Loader | Should -Be "fabric"
    (Instance-Info $n[0].Path).Mc | Should -Be "26.3"
    Mods-In $f[0].Path | Should -Be @("fabric-api-0.1.0+26.3.jar", "halisoncode-fabric-26.3-0.0.7.jar")
    Mods-In $n[0].Path | Should -Be @("halisoncode-neoforge-26.3-0.0.7.jar")
    @($LOGS | Where-Object { $_ -like "*ingen Forge-jar*" }).Count | Should -Be 1
  }

  It "lager ikke samme klubbinstans to ganger, heller ikke når medlemmet har gitt den nytt navn" {
    Run-Part
    $f = @(Club "fabric")[0]
    Ini-Set (Join-Path $f.Path "instance.cfg") @{ name = "Min Fabric" } | Out-Null
    Rename-Item -LiteralPath $f.Path -NewName "Min Fabric"
    $WS_CACHE.Remove("mmcdirs")
    Run-Part
    $all = @(Club "fabric")
    $all.Count | Should -Be 1
    $all[0].Id | Should -Be "Min Fabric"
  }

  It "lager klubbinstansen på nytt når medlemmet har slettet den" {
    Run-Part
    Remove-Item -LiteralPath @(Club "neoforge")[0].Path -Recurse -Force
    Run-Part
    @(Club "neoforge").Count | Should -Be 1
  }

  It "lager en ny instans når en nyere Minecraft-versjon kommer, og den gamle beholdes og oppdateres" {
    Run-Part
    $old = @(Club "fabric")[0].Path
    Set-Content -LiteralPath (Join-Path $old ".minecraft\verden.txt") -Value "verdenen min"
    $WS_CACHE["releases"] = @(
      (New-FakeRelease "v0.0.8" (@($JARS_007 | ForEach-Object { $_ -replace '0\.0\.7', '0.0.8' }) + "halisoncode-fabric-26.4-0.0.8.jar")),
      (New-FakeRelease "v0.0.7" $JARS_007))
    Run-Part
    $all = @(Club "fabric" | Sort-Object Id)
    @($all.Id) | Should -Be @("Fabric Minecraft 26.3", "Fabric Minecraft 26.4")
    Mods-In $old | Should -Contain "halisoncode-fabric-26.3-0.0.8.jar"
    Test-Path -LiteralPath (Join-Path $old ".minecraft\verden.txt") | Should -BeTrue
    Mods-In $all[1].Path | Should -Contain "halisoncode-fabric-26.4-0.0.8.jar"
    @(Club "neoforge").Count | Should -Be 1
  }

  It "lager Forge-instansen når en release får Forge-jar" {
    $WS_CACHE["releases"] = @(New-FakeRelease "v0.1.0" ($JARS_007 + "halisoncode-forge-1.20.1-0.1.0.jar"))
    Run-Part
    $g = @(Club "forge")
    $g.Count | Should -Be 1
    $g[0].Id | Should -Be "Forge Minecraft 1.20.1"
    (ConvertFrom-Json (Get-Content -Raw -LiteralPath (Join-Path $g[0].Path "mmc-pack.json"))).components.uid | Should -Contain "net.minecraftforge"
    Mods-In $g[0].Path | Should -Be @("halisoncode-forge-1.20.1-0.1.0.jar")
  }

  It "tar i bruk en umerket instans med samme navn, loader og versjon" {
    $i = New-FakeInstance $mmc "Fabric Minecraft 26.3" "fabric" "26.3" @()
    Run-Part
    @(Club "fabric").Count | Should -Be 1
    Ini-Get (Join-Path $i "instance.cfg") "EiraKlubbLoader" | Should -Be "fabric"
  }

  It "lager ingen instanser mens MultiMC kjører, og sier det" {
    Mock Test-MultiMCRunning { $true }
    Run-Part
    @(MultiMC-Instances).Count | Should -Be 0
    $LOGS | Should -Contain "MultiMC kjører, lager Fabric Minecraft 26.3 neste gang."
  }

  It "bytter ikke jar mens Minecraft kjører i instansen" {
    Mock Test-MinecraftRunning { $true }
    $i = New-FakeInstance $mmc "Spiller nå" "fabric" "1.21.1" @("halisoncode-fabric-1.21.1-0.0.6.jar")
    Run-Part
    Mods-In $i | Should -Be @("halisoncode-fabric-1.21.1-0.0.6.jar")
  }

  It "gir nye instanser riktig Java når Temurin er installert" {
    $java = Join-Path $WS_LOCAL "Programs\Temurin\25-jre\bin"
    New-Item -ItemType Directory -Force $java | Out-Null
    Set-Content -LiteralPath (Join-Path $java "javaw.exe") -Value "falsk"
    Run-Part
    Ini-Get (Join-Path @(Club "fabric")[0].Path "instance.cfg") "JavaPath" | Should -Be ((Join-Path $java "javaw.exe").Replace('\', '/'))
  }

  It "finner instanser i alle MultiMC-mapper under brukerprofilen" {
    $other = New-FakeMultiMC "AppData\Local\Programs\MultiMC"
    $i = New-FakeInstance $other "Annen" "fabric" "1.21.11" @("halisoncode-fabric-1.21.11-0.0.6.jar")
    Run-Part
    Mods-In $i | Should -Contain "halisoncode-fabric-1.21.11-0.0.7.jar"
    @(Get-ChildItem -LiteralPath (Join-Path $other "instances") -Directory).Count | Should -Be 3
  }
}
