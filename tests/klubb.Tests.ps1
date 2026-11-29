# Klubbservere i servers.dat (NBT) og gruppen i MultiMC: lib\nbt.ps1 og modules\klubb.ps1.

BeforeAll {
  . (Join-Path $PSScriptRoot "Felles.ps1")
  . (Join-Path $REPO "modules\klubb.ps1")

  # servers.dat slik Minecraft skriver den: ("navn", "ip", flere tagger)
  function New-ServersDat([string]$Path, [object[]]$Entries) {
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($e in $Entries) {
      $c = Nbt-NewCompound
      $c.Add((Nbt-Tag 8 "name" $e[0]))
      $c.Add((Nbt-Tag 8 "ip" $e[1]))
      if ($e.Count -gt 2) { $c.Add((Nbt-Tag 8 "icon" $e[2])) }
      $c.Add((Nbt-Tag 1 "acceptTextures" ([sbyte]1)))
      $items.Add($c)
    }
    $root = Nbt-Tag 10 "" (Nbt-NewCompound)
    $root.Value.Add((Nbt-Tag 9 "servers" ([pscustomobject]@{ ElemType = 10; Items = $items })))
    New-Item -ItemType Directory -Force (Split-Path -Parent $Path) | Out-Null
    [IO.File]::WriteAllBytes($Path, (Write-Nbt $root))
  }

  # ("navn", "ip") for hver server i filen
  function Read-Servers([string]$Path) {
    $root = Read-Nbt ([IO.File]::ReadAllBytes($Path))
    foreach ($e in (Nbt-Get $root.Value "servers").Value.Items) { , @((Nbt-Get $e "name").Value, (Nbt-Get $e "ip").Value) }
  }

  $CLUB = @(@{ Name = "Eira Minecraft"; Ip = "minecraft.eirahub.no" })
}

Describe "NBT" {
  It "leser og skriver alle taggtyper uten å endre bytene" {
    $root = Nbt-Tag 10 "" (Nbt-NewCompound)
    $c = $root.Value
    $c.Add((Nbt-Tag 1 "b" ([sbyte]-5)))
    $c.Add((Nbt-Tag 2 "s" ([int16]-300)))
    $c.Add((Nbt-Tag 3 "i" 123456789))
    $c.Add((Nbt-Tag 4 "l" ([long]-9000000000)))
    $c.Add((Nbt-Tag 5 "f" ([single]1.5)))
    $c.Add((Nbt-Tag 6 "d" ([double]-2.25)))
    $c.Add((Nbt-Tag 7 "ba" ([byte[]](1, 2, 255))))
    $c.Add((Nbt-Tag 8 "str" "Blåbær og 🎮 og `0 null"))
    $c.Add((Nbt-Tag 11 "ia" ([int[]](1, -1))))
    $c.Add((Nbt-Tag 12 "la" ([long[]](5, -5))))
    $strings = New-Object System.Collections.Generic.List[object]; $strings.Add("a"); $strings.Add("ø")
    $c.Add((Nbt-Tag 9 "liste" ([pscustomobject]@{ ElemType = 8; Items = $strings })))
    $c.Add((Nbt-Tag 9 "tom" ([pscustomobject]@{ ElemType = 0; Items = (New-Object System.Collections.Generic.List[object]) })))
    $bytes = Write-Nbt $root
    $again = Read-Nbt $bytes
    (Nbt-Get $again.Value "str").Value | Should -Be "Blåbær og 🎮 og `0 null"
    (Nbt-Get $again.Value "b").Value | Should -Be -5
    (Nbt-Get $again.Value "l").Value | Should -Be -9000000000
    (Nbt-Get $again.Value "liste").Value.Items.ToArray() | Should -Be @("a", "ø")
    [Convert]::ToBase64String((Write-Nbt $again)) | Should -Be ([Convert]::ToBase64String($bytes))
  }

  It "skriver strenger som Java (modified UTF-8: null som C0 80, emoji som to surrogater)" {
    $root = Nbt-Tag 10 "" (Nbt-NewCompound)
    $root.Value.Add((Nbt-Tag 8 "s" "`0🎮"))
    $b = Write-Nbt $root
    # 10, navn (0 0), type 8, navn "s" (0 1 73), lengde 0 8, C0 80, ED A0 BC ED BE AE, slutt 0
    [BitConverter]::ToString($b) | Should -Be "0A-00-00-08-00-01-73-00-08-C0-80-ED-A0-BC-ED-BE-AE-00"
  }

  It "nekter komprimert NBT" {
    { Read-Nbt ([byte[]](0x1F, 0x8B, 8, 0)) } | Should -Throw "*komprimert*"
  }
}

Describe "servers.dat" {
  BeforeEach {
    Reset-TestEnv
    $script:game = Join-Path $TestDrive "inst\.minecraft"
    $script:dat = Join-Path $game "servers.dat"
  }

  It "lager filen med klubbserveren når den mangler" {
    Update-ServersDat $game $CLUB @() "inst" | Should -Be "laget"
    $s = @(Read-Servers $dat)
    $s.Count | Should -Be 1
    $s[0] | Should -Be @("Eira Minecraft", "minecraft.eirahub.no")
  }

  It "legger ikke inn serveren to ganger når adressen finnes (også med :25565 og store bokstaver)" {
    New-ServersDat $dat @(, @("Min kopi", "Minecraft.Eirahub.no:25565"))
    $before = [IO.File]::ReadAllBytes($dat)
    Update-ServersDat $game $CLUB @() "inst" | Should -BeNullOrEmpty
    [Convert]::ToBase64String([IO.File]::ReadAllBytes($dat)) | Should -Be ([Convert]::ToBase64String($before))
  }

  It "legger klubbserveren øverst og beholder medlemmets egne servere med alle tagger" {
    New-ServersDat $dat @(@("Hypixel", "mc.hypixel.net", "aWNvbg=="), @("Venn", "192.168.1.20:25570"))
    Update-ServersDat $game $CLUB @() "inst" | Should -Be "endret"
    $s = @(Read-Servers $dat)
    $s.Count | Should -Be 3
    $s[0] | Should -Be @("Eira Minecraft", "minecraft.eirahub.no")
    $s[1] | Should -Be @("Hypixel", "mc.hypixel.net")
    $s[2] | Should -Be @("Venn", "192.168.1.20:25570")
    $root = Read-Nbt ([IO.File]::ReadAllBytes($dat))
    $hyp = (Nbt-Get $root.Value "servers").Value.Items[1]
    (Nbt-Get $hyp "icon").Value | Should -Be "aWNvbg=="
    (Nbt-Get $hyp "acceptTextures").Value | Should -Be 1
    @(Get-ChildItem -LiteralPath (Join-Path $WS_STATE "backup") -Recurse -File).Name | Should -Contain "servers.dat"
  }

  It "bytter ut den gamle oppføringen når klubbserveren har fått ny adresse" {
    New-ServersDat $dat @(@("Eira Minecraft", "gammel.eirahub.no"), @("Egen", "egen.example.org"))
    Update-ServersDat $game $CLUB @("gammel.eirahub.no") "inst" | Should -Be "endret"
    $s = @(Read-Servers $dat)
    $s.Count | Should -Be 2
    $s[0] | Should -Be @("Eira Minecraft", "minecraft.eirahub.no")
    $s[1] | Should -Be @("Egen", "egen.example.org")
  }

  It "legger flere klubbservere øverst i rekkefølgen fra KLUBB_SERVERS" {
    New-ServersDat $dat @(, @("Egen", "egen.example.org"))
    $two = @(@{ Name = "En"; Ip = "en.example" }, @{ Name = "To"; Ip = "to.example" })
    Update-ServersDat $game $two @() "inst" | Out-Null
    @(Read-Servers $dat | ForEach-Object { $_[0] }) | Should -Be @("En", "To", "Egen")
  }
}

Describe "klubb-modulen" {
  BeforeEach {
    Reset-TestEnv
    $script:mmc = New-FakeMultiMC
    Mock Test-MultiMCRunning { $false }
    Mock Test-MinecraftRunning { $false }
    Mock Get-LoaderVersion { "1.2.3" }
    $KLUBB_SERVERS = "Eira Minecraft|minecraft.eirahub.no"
    $KLUBB_INSTANCES = ""
  }

  It "gir alle instanser klubbserveren, og husker adressen" {
    $a = New-FakeInstance $mmc "Med mod" "fabric" "26.3" @("halisoncode-fabric-26.3-0.0.7.jar")
    $b = New-FakeInstance $mmc "Uten mod" "vanilla" "1.21.11"
    Run-Part
    @(Read-Servers (Join-Path $a ".minecraft\servers.dat"))[0][1] | Should -Be "minecraft.eirahub.no"
    @(Read-Servers (Join-Path $b ".minecraft\servers.dat"))[0][1] | Should -Be "minecraft.eirahub.no"
    Read-AddedAddresses | Should -Be @("minecraft.eirahub.no")
  }

  It "bytter adressen i alle instanser når KLUBB_SERVERS endres" {
    $a = New-FakeInstance $mmc "A" "fabric" "26.3"
    Run-Part
    $KLUBB_SERVERS = "Eira Minecraft|mc.eirahub.no"
    Run-Part
    $s = @(Read-Servers (Join-Path $a ".minecraft\servers.dat"))
    $s.Count | Should -Be 1
    $s[0][1] | Should -Be "mc.eirahub.no"
  }

  It "hopper over en instans der Minecraft kjører" {
    Mock Test-MinecraftRunning { $true }
    $a = New-FakeInstance $mmc "Spiller" "fabric" "26.3"
    Run-Part
    Test-Path -LiteralPath (Join-Path $a ".minecraft\servers.dat") | Should -BeFalse
    ($LOGS -join "`n") | Should -Match "Minecraft kjører i 1 instanser"
  }

  It "legger instanser med moden og klubbinstansene i gruppen, ikke de andre" {
    New-FakeInstance $mmc "Med mod" "fabric" "26.3" @("halisoncode-fabric-26.3-0.0.7.jar") | Out-Null
    New-FakeInstance $mmc "Klubb" "neoforge" "26.3" @() @{ EiraKlubbLoader = "neoforge"; EiraKlubbMinecraft = "26.3" } | Out-Null
    New-FakeInstance $mmc "Egen" "fabric" "26.3" | Out-Null
    Run-Part
    $g = ConvertFrom-Json (Get-Content -Raw -LiteralPath (Join-Path $mmc "instances\instgroups.json"))
    @($g.groups."Eira Kodeklubb".instances) | Should -Be @("Klubb", "Med mod")
  }

  It "endrer ikke instgroups.json mens MultiMC kjører" {
    Mock Test-MultiMCRunning { $true }
    New-FakeInstance $mmc "Med mod" "fabric" "26.3" @("halisoncode-fabric-26.3-0.0.7.jar") | Out-Null
    Run-Part
    Test-Path -LiteralPath (Join-Path $mmc "instances\instgroups.json") | Should -BeFalse
    ($LOGS -join "`n") | Should -Match "MultiMC kjører, legger instansene i gruppen"
  }

  It "lager instansene i KLUBB_INSTANCES én gang, også om de får nytt navn" {
    $KLUBB_INSTANCES = "Eira Vanilla 1.21.11|vanilla|1.21.11"
    Run-Part
    $i = @(MultiMC-Instances | Where-Object { $_.Id -eq "Eira Vanilla 1.21.11" })
    $i.Count | Should -Be 1
    Ini-Set (Join-Path $i[0].Path "instance.cfg") @{ name = "Annet navn" } | Out-Null
    $WS_CACHE.Clear()
    Run-Part
    @(MultiMC-Instances).Count | Should -Be 1
    $g = ConvertFrom-Json (Get-Content -Raw -LiteralPath (Join-Path $mmc "instances\instgroups.json"))
    @($g.groups."Eira Kodeklubb".instances) | Should -Be @("Eira Vanilla 1.21.11")
  }
}
