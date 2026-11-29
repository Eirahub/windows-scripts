# lib\common.ps1: versjoner, Java-regelen, instansfiler, instgroups.json, leting etter MultiMC og bytte av installmappen.

BeforeAll {
  . (Join-Path $PSScriptRoot "Felles.ps1")
}

Describe "Versjoner og Java-regelen (holdes i takt med instance-java.sh i ubuntu-scripts)" {
  It "sammenligner Minecraft-versjoner tall for tall" {
    Compare-Version "26.1" "26.1.2" | Should -Be -1
    Compare-Version "26.3" "26.2" | Should -Be 1
    Compare-Version "1.21.10" "1.21.9" | Should -Be 1
    Compare-Version "1.21" "1.21.0" | Should -Be 0
    Compare-Version "26.1" "1.21.11" | Should -Be 1
  }

  It "Minecraft <Mc> trenger Java <Java>" -TestCases @(
    @{ Mc = "26.1"; Java = 25 }, @{ Mc = "26.3"; Java = 25 }, @{ Mc = "1.21.11"; Java = 21 }, @{ Mc = "1.21"; Java = 21 },
    @{ Mc = "1.20.5"; Java = 21 }, @{ Mc = "1.20.4"; Java = 17 }, @{ Mc = "1.20.1"; Java = 17 }, @{ Mc = "1.17"; Java = 17 }
  ) {
    Java-MajorFor $Mc | Should -Be $Java
  }

  It "rører ikke eldre versjoner og snapshots" {
    Java-MajorFor "1.16.5" | Should -BeNullOrEmpty
    Java-MajorFor "25w14a" | Should -BeNullOrEmpty
  }

  It "velger nyeste stabile NeoForge for versjonen" {
    $v = @("21.1.200", "21.1.228", "21.1.9-beta", "21.8.50", "21.6.1-beta", "26.1.0.5", "26.1.2.7", "26.1.2.12", "26.3.0.118")
    Pick-NeoForge $v "1.21.1" | Should -Be "21.1.228"
    Pick-NeoForge $v "1.21.6" | Should -Be "21.6.1-beta"
    Pick-NeoForge $v "26.1" | Should -Be "26.1.0.5"
    Pick-NeoForge $v "26.1.2" | Should -Be "26.1.2.12"
    Pick-NeoForge $v "26.3" | Should -Be "26.3.0.118"
    Pick-NeoForge $v "1.20.1" | Should -BeNullOrEmpty
  }

  It "velger anbefalt Forge, ellers siste" {
    $WS_CACHE["forge"] = [pscustomobject]@{ promos = [pscustomobject]@{ "1.20.1-recommended" = "47.4.28"; "1.20.1-latest" = "47.4.29"; "1.21.5-latest" = "55.0.1" } }
    Get-LoaderVersion "forge" "1.20.1" | Should -Be "47.4.28"
    Get-LoaderVersion "forge" "1.21.5" | Should -Be "55.0.1"
    Get-LoaderVersion "forge" "1.19" | Should -BeNullOrEmpty
  }
}

Describe "instance.cfg (Ini-Set og Ini-Get)" {
  BeforeEach { Reset-TestEnv }

  It "setter nøkler, beholder resten og sier om filen ble endret" {
    $f = Join-Path $TestDrive "instance.cfg"
    Set-Content -LiteralPath $f -Value @("InstanceType=OneSix", "name=Min", "notes=hei") -Encoding ASCII
    Ini-Set $f ([ordered]@{ name = "Ny"; JavaPath = "C:/Java/bin/javaw.exe" }) | Should -BeTrue
    Ini-Set $f ([ordered]@{ name = "Ny" }) | Should -BeFalse
    [IO.File]::ReadAllLines($f) | Should -Be @("InstanceType=OneSix", "name=Ny", "notes=hei", "JavaPath=C:/Java/bin/javaw.exe")
  }

  It "escaper som MultiMC (\\ og #)" {
    $f = Join-Path $TestDrive "x.cfg"
    Ini-Set $f @{ notes = 'C:\a #1' } | Out-Null
    [IO.File]::ReadAllText($f).Trim() | Should -Be 'notes=C:\\a \#1'
    Ini-Get $f "notes" | Should -Be 'C:\a #1'
  }
}

Describe "Instansfiler" {
  BeforeEach { Reset-TestEnv; Mock Get-LoaderVersion { "0.20.1" } }

  It "mmc-pack.json for <Loader>" -TestCases @(
    @{ Loader = "fabric"; Uids = @("net.minecraft", "net.fabricmc.intermediary", "net.fabricmc.fabric-loader") },
    @{ Loader = "neoforge"; Uids = @("net.minecraft", "net.neoforged") },
    @{ Loader = "forge"; Uids = @("net.minecraft", "net.minecraftforge") },
    @{ Loader = "vanilla"; Uids = @("net.minecraft") }
  ) {
    $p = ConvertFrom-Json (New-Pack $Loader "26.3" "1.0")
    $p.formatVersion | Should -Be 1
    @($p.components | ForEach-Object { $_.uid }) | Should -Be $Uids
    $p.components[0].version | Should -Be "26.3"
    if ($Loader -ne "vanilla") { $p.components[-1].version | Should -Be "1.0" }
  }

  It "lager instance.cfg, mmc-pack.json og mods-mappen, og leser dem tilbake" {
    $inst = Join-Path $TestDrive "instances"
    New-Item -ItemType Directory -Force $inst | Out-Null
    $dir = New-MultiMCInstance $inst "Fabric Minecraft 26.3" "fabric" "26.3" ([ordered]@{ EiraKlubbLoader = "fabric"; EiraKlubbMinecraft = "26.3" })
    Split-Path -Leaf $dir | Should -Be "Fabric Minecraft 26.3"
    Test-Path -LiteralPath (Join-Path $dir ".minecraft\mods") | Should -BeTrue
    $cfg = Join-Path $dir "instance.cfg"
    Ini-Get $cfg "InstanceType" | Should -Be "OneSix"
    Ini-Get $cfg "name" | Should -Be "Fabric Minecraft 26.3"
    Ini-Get $cfg "EiraKlubbMinecraft" | Should -Be "26.3"
    $info = Instance-Info $dir
    $info.Loader | Should -Be "fabric"
    $info.Mc | Should -Be "26.3"
    Is-ClubInstance $dir | Should -BeTrue
    # UTF-8 uten BOM, som MultiMC skriver
    [IO.File]::ReadAllBytes((Join-Path $dir "mmc-pack.json"))[0] | Should -Be ([byte][char]'{')
  }

  It "bruker et ledig mappenavn når navnet er tatt" {
    $inst = Join-Path $TestDrive "instances"
    New-Item -ItemType Directory -Force (Join-Path $inst "Fabric Minecraft 26.3") | Out-Null
    $dir = New-MultiMCInstance $inst "Fabric Minecraft 26.3" "fabric" "26.3" $null
    Split-Path -Leaf $dir | Should -Be "Fabric Minecraft 26.3 (2)"
  }

  It "lager ikke instansen når loaderen ikke finnes for versjonen" {
    Mock Get-LoaderVersion { $null }
    $inst = Join-Path $TestDrive "instances"
    New-Item -ItemType Directory -Force $inst | Out-Null
    New-MultiMCInstance $inst "Forge Minecraft 9.9" "forge" "9.9" $null | Should -BeNullOrEmpty
    @(Get-ChildItem -LiteralPath $inst).Count | Should -Be 0
  }
}

Describe "instgroups.json" {
  BeforeEach {
    Reset-TestEnv
    $script:inst = Join-Path $TestDrive "instances"
    New-Item -ItemType Directory -Force $inst | Out-Null
    $script:path = Join-Path $inst "instgroups.json"
  }

  It "lager filen med gruppen når den mangler" {
    Set-InstanceGroup $inst "Eira Kodeklubb" @("B", "A") | Should -BeTrue
    $g = ConvertFrom-Json (Get-Content -Raw -LiteralPath $path)
    $g.formatVersion | Should -Be "1"
    @($g.groups."Eira Kodeklubb".instances) | Should -Be @("A", "B")
    $g.groups."Eira Kodeklubb".hidden | Should -BeFalse
  }

  It "flytter instansene fra andre grupper, beholder resten og tar backup" {
    Write-Utf8 $path '{"formatVersion":"1","groups":{"Mine":{"hidden":true,"instances":["A","Egen"]},"Eira Kodeklubb":{"hidden":false,"instances":["C"]}}}'
    Set-InstanceGroup $inst "Eira Kodeklubb" @("A", "B") | Should -BeTrue
    $g = ConvertFrom-Json (Get-Content -Raw -LiteralPath $path)
    @($g.groups.Mine.instances) | Should -Be @("Egen")
    $g.groups.Mine.hidden | Should -BeTrue
    @($g.groups."Eira Kodeklubb".instances) | Should -Be @("A", "B", "C")
    @(Get-ChildItem -LiteralPath (Join-Path $WS_STATE "backup") -Recurse -File).Name | Should -Contain "instgroups.json"
  }

  It "skriver ikke når alt er på plass" {
    Write-Utf8 $path '{"formatVersion":"1","groups":{"Eira Kodeklubb":{"hidden":false,"instances":["A","B"]}}}'
    $before = (Get-Item -LiteralPath $path).LastWriteTimeUtc
    Set-InstanceGroup $inst "Eira Kodeklubb" @("A") | Should -BeFalse
    (Get-Item -LiteralPath $path).LastWriteTimeUtc | Should -Be $before
  }

  It "skriver ikke med -Check, men sier at noe må gjøres" {
    Write-Utf8 $path '{"formatVersion":"1","groups":{}}'
    Set-InstanceGroup $inst "Eira Kodeklubb" @("A") -Check | Should -BeTrue
    Get-Content -Raw -LiteralPath $path | Should -Be '{"formatVersion":"1","groups":{}}'
  }
}

Describe "Leting etter MultiMC" {
  BeforeEach { Reset-TestEnv }

  It "finner MultiMC uansett hvor den ligger under brukerprofilen" {
    $a = New-FakeMultiMC "Nedlastinger\MultiMC"
    $b = New-FakeMultiMC "AppData\Local\Programs\MultiMC"
    $c = New-FakeMultiMC "OneDrive\Skrivebord\Spill\MultiMC"
    New-FakeMultiMC "Prosjekt\node_modules\MultiMC" | Out-Null
    $found = @(MultiMC-Dirs -Fresh)
    $found | Should -Contain $a
    $found | Should -Contain $b
    $found | Should -Contain $c
    $found.Count | Should -Be 3
  }

  It "bruker InstanceDir fra multimc.cfg" {
    $root = New-FakeMultiMC
    Ini-Set (Join-Path $root "multimc.cfg") @{ InstanceDir = "D:/Spill/instanser" } | Out-Null
    Instances-Dir $root | Should -Be "D:/Spill/instanser"
    Ini-Set (Join-Path $root "multimc.cfg") @{ InstanceDir = "andre" } | Out-Null
    Instances-Dir $root | Should -Be (Join-Path $root "andre")
  }

  It "lister bare mapper med mmc-pack.json som instanser" {
    $root = New-FakeMultiMC
    New-FakeInstance $root "En" "fabric" "1.21.1" | Out-Null
    New-Item -ItemType Directory -Force (Join-Path $root "instances\_MMC_TEMP") | Out-Null
    @(MultiMC-Instances | ForEach-Object { $_.Id }) | Should -Be @("En")
  }

  It "kjenner Minecraft igjen i instansen på kommandolinjen til Java" {
    Mock Get-JavaCommandLines { @('"C:\Java\bin\javaw.exe" -Djava.library.path=C:/Users/x/MultiMC/instances/Min Instans/natives -cp ...') }
    Test-MinecraftRunning "C:\Users\x\MultiMC\instances\Min Instans" | Should -BeTrue
    Test-MinecraftRunning "C:\Users\x\MultiMC\instances\Min" | Should -BeFalse
  }
}

Describe "Automatisk kjøring (bare XML og snarvei, ingen oppgave registreres)" {
  BeforeEach { Reset-TestEnv }

  It "oppgaven kjører hver 6. time, og ved innlogging bare når det er bedt om" {
    $x = [xml](Task-Xml $true)
    $ns = @{ t = "http://schemas.microsoft.com/windows/2004/02/mit/task" }
    (Select-Xml -Xml $x -XPath "//t:TimeTrigger/t:Repetition/t:Interval" -Namespace $ns).Node.InnerText | Should -Be "PT6H"
    (Select-Xml -Xml $x -XPath "//t:LogonTrigger/t:UserId" -Namespace $ns).Node.InnerText | Should -Be "$env:USERDOMAIN\$env:USERNAME"
    (Select-Xml -Xml $x -XPath "//t:Principal/t:RunLevel" -Namespace $ns).Node.InnerText | Should -Be "LeastPrivilege"
    (Select-Xml -Xml $x -XPath "//t:Exec/t:Command" -Namespace $ns).Node.InnerText | Should -Match "conhost.exe$"
    (Select-Xml -Xml $x -XPath "//t:Exec/t:Arguments" -Namespace $ns).Node.InnerText | Should -Match '^--headless ".*powershell.exe" .*-File ".*\\windows-scripts\\run.ps1"$'
    Select-Xml -Xml ([xml](Task-Xml $false)) -XPath "//t:LogonTrigger" -Namespace $ns | Should -BeNullOrEmpty
  }

  It "lager oppstartssnarveien når oppgaven ikke registreres (her: testmodus)" {
    Register-Autostart
    $lnk = Join-Path $WS_STARTUP "Eirahub windows-scripts.lnk"
    Test-Path -LiteralPath $lnk | Should -BeTrue
    Unregister-Autostart
    Test-Path -LiteralPath $lnk | Should -BeFalse
  }
}

Describe "Oppdatering av installmappen" {
  BeforeEach { Reset-TestEnv }

  It "finner syntaksfeil i en ny versjon" {
    $d = Join-Path $TestDrive "ny"
    New-Item -ItemType Directory -Force "$d\lib" | Out-Null
    Set-Content -LiteralPath "$d\run.ps1" -Value "Write-Host ok"
    Set-Content -LiteralPath "$d\config.ps1" -Value '$MODULES = ""'
    Set-Content -LiteralPath "$d\lib\common.ps1" -Value "function A {"
    Find-ParseError $d | Should -Match "common.ps1"
    Set-Content -LiteralPath "$d\lib\common.ps1" -Value "function A { }"
    Find-ParseError $d | Should -BeNullOrEmpty
  }

  It "bytter mappen og tar med config.local.ps1, loggen og tilstand" {
    $dir = Join-Path $TestDrive "windows-scripts"
    New-Item -ItemType Directory -Force "$dir\tilstand", "$dir\modules" | Out-Null
    Set-Content -LiteralPath "$dir\config.local.ps1" -Value '$MODULES = "java"'
    Set-Content -LiteralPath "$dir\windows-scripts.log" -Value "gammel logg"
    Set-Content -LiteralPath "$dir\tilstand\multimc.etag" -Value "abc"
    Set-Content -LiteralPath "$dir\modules\fjernet.ps1" -Value "# borte"
    $new = Join-Path $TestDrive "ny"
    New-Item -ItemType Directory -Force "$new\modules" | Out-Null
    Set-Content -LiteralPath "$new\run.ps1" -Value "# ny"
    Replace-InstallDir $new $dir
    Get-Content -LiteralPath "$dir\run.ps1" | Should -Be "# ny"
    Get-Content -LiteralPath "$dir\config.local.ps1" | Should -Be '$MODULES = "java"'
    Get-Content -LiteralPath "$dir\windows-scripts.log" | Should -Be "gammel logg"
    Get-Content -LiteralPath "$dir\tilstand\multimc.etag" | Should -Be "abc"
    Test-Path -LiteralPath "$dir\modules\fjernet.ps1" | Should -BeFalse
    Test-Path -LiteralPath "$dir.gammel" | Should -BeFalse
  }
}
