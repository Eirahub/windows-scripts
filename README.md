# windows-scripts

Minecraft-oppsettet til Eira Kodeklubb for medlemmer med egen Windows-PC: MultiMC, Java, klubbens
Halison Code-instanser med siste versjon av moden, og klubbens Minecraft-server. PC-en holder seg oppdatert selv.

**Krever Windows 10 eller 11 (64-bit). Ingen admin:** alt installeres og kjøres som deg, uten UAC-spørsmål.

Windows-utgaven av [ubuntu-scripts](https://github.com/Eirahub/ubuntu-scripts), med samme oppbygging, men bare
Minecraft-delen. Kjører ved innlogging og hver 6. time, henter først siste versjon av dette repoet og kjører så modulene.

## Installer (én gang)

1. Åpne PowerShell: trykk **Win+X** og velg **Terminal** (eller **Windows PowerShell**), eller søk etter
   PowerShell i Start-menyen. Ikke som administrator.
2. Lim inn denne kommandoen og trykk Enter:

   ```powershell
   irm https://raw.githubusercontent.com/Eirahub/windows-scripts/main/install.ps1 | iex
   ```

3. Vent til det står **Ferdig**. Første kjøring tar noen minutter (MultiMC, Java 17, 21 og 25, moden).
4. Start **MultiMC** fra Start-menyen (mappen **Minecraft MultiMC**) og logg inn med Microsoft-kontoen
   (Kontoer øverst til høyre).

MultiMC som allerede er installert blir funnet uansett hvor under brukermappen den ligger, og instanser som har moden
får alltid siste versjon. Ingenting må gjøres for hånd. Kjør kommandoen på nytt for å oppdatere installasjonen.

Kommer det en rød melding om at PowerShell er låst eller ikke får kjøre skript (vanlig på jobb- og skole-PC-er),
virker ikke oppsettet på den PC-en. Windows 7, 8 og 8.1 støttes ikke: Java 21 og 25 virker ikke der.

## Eira Minecraft

Serveren **Eira Minecraft** (`minecraft.eirahub.no`) ligger øverst i serverlisten (Flerspiller) i alle instansene.
Du kommer inn når klubben har lagt Minecraft-navnet ditt på whitelisten.

## Oppdater moden nå

Start-menyen, **Minecraft MultiMC**, **Oppdater Halison Code**. Et vindu viser hva som skjer og venter på Enter til slutt.

Eller i PowerShell:

```powershell
& "$env:LOCALAPPDATA\windows-scripts\run.ps1" -Modul halisoncode
```

(Får du feil om at skript er deaktivert, bruk
`powershell -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\windows-scripts\run.ps1" -Modul halisoncode`.)

## Instansene

Ved hver kjøring, med siste release av [Halison Code](https://github.com/halisonworks/mod-halisoncode)
(også forhåndsutgivelser så lenge `$HALISON_PRERELEASE = 1`):

1. **Alle instanser med moden** (`halisoncode-*.jar`, eller det gamle navnet `codeling-*.jar`, i `.minecraft\mods`)
   får siste release som har jar for instansens loader og Minecraft-versjon. Den gamle jaren byttes ut, og Fabric API
   holdes oppdatert på Fabric. Finnes ingen jar for den versjonen, blir instansen som den er (står i loggen).
2. **Instanser uten moden får ikke moden.** De får bare klubbens servere.
3. **Én klubbinstans per loader på nyeste versjon.** For Fabric, Forge og NeoForge (`$HALISON_LOADERS`): den nyeste
   Minecraft-versjonen siste release har jar for, i instansen `<Loader> Minecraft <versjon>`, for eksempel
   `Fabric Minecraft 26.3` og `Neoforge Minecraft 26.3`. Den har loaderen, moden og riktig Java.
   - Kommer en nyere Minecraft-versjon, lages en ny instans. Den gamle blir stående med verdenene dine og får fortsatt ny mod.
   - Moden har ikke Forge-jar ennå, så det lages ingen Forge-instans. Den kommer av seg selv når en release får Forge-jar
     (for eksempel `Forge Minecraft 1.20.1`).
   - Klubbinstansene er merket i `instance.cfg` (`EiraKlubbLoader`, `EiraKlubbMinecraft`), så du kan gi dem nytt navn.
     Sletter du en, lages den på nytt.

Instansene med moden og klubbinstansene legges i gruppen **Eira Kodeklubb** i MultiMC.

**Avvik fra ubuntu-scripts:** der får også instanser med `Halison` i navnet moden. Her gjelder bare regelen over:
en instans får moden bare hvis den har den fra før, eller er en klubbinstans.

MultiMC må være lukket når instanser lages eller gruppene endres, og Minecraft skriver serverlisten selv. Det som må
vente, står i loggen og gjøres ved neste kjøring. Filer som endres (jarer, `instgroups.json`, `servers.dat`) får backup i
`%LOCALAPPDATA%\windows-scripts\tilstand\backup` (30 dager).

Etter installasjonen er alt styrt herfra: endringer som pushes til `main` når PC-ene ved neste kjøring.

## Moduler

| Modul | Hva den gjør |
|---|---|
| `multimc` | Finner MultiMC uansett hvor den ligger under brukermappen, ellers installeres den i `%LOCALAPPDATA%\Programs\MultiMC`. Oppdateres når nedlastingen (`MULTIMC_URL`) endres, ikke mens MultiMC kjører. Setter minnet Minecraft får |
| `java` | Eclipse Temurin 17, 21 og 25 (`JAVA_VERSIONS`, `JAVA_KIND`) som zip fra Adoptium, i `%LOCALAPPDATA%\Programs\Temurin\<versjon>-jre` |
| `halisoncode` | Regelen over: siste Halison Code (og Fabric API) i instansene med moden, og én klubbinstans per loader |
| `instance-java` | Riktig Java i hver instans (26.x: 25, 1.20.5 til 1.21.x: 21, 1.17 til 1.20.4: 17) |
| `klubb` | Klubbens servere (`KLUBB_SERVERS`) øverst i serverlisten i alle instanser, og gruppen Eira Kodeklubb. Ekstra klubbinstanser i `KLUBB_INSTANCES` |
| `startmeny` | Mappen **Minecraft MultiMC** i Start-menyen med **MultiMC** og **Oppdater Halison Code** |

**Slå av/på:** rediger `$MODULES` i [config.ps1](config.ps1). En avslått modul rydder etter seg hvis den kan.

**Én PC annerledes:** skriv overstyringer i `%LOCALAPPDATA%\windows-scripts\config.local.ps1` på den PC-en
(for eksempel `$MULTIMC_MEMORY_MB = "4096"`). Filen beholdes når repoet oppdateres.

**Ny modul:** lag `modules\<navn>.ps1` med en eller begge funksjonene

- `Run-Part`: kjøres ved hver kjøring
- `Uninstall-Part`: kjøres når modulen er slått av, og ved avinstallering

og legg navnet til i `$MODULES`. Hjelpefunksjoner (`Log`, `MultiMC-Dirs`, `MultiMC-Instances`, `Ini-Set`,
`New-MultiMCInstance` osv.) ligger i [lib/common.ps1](lib/common.ps1). En modul som feiler stopper ikke de andre.

## På PC-en

```powershell
$ws = "$env:LOCALAPPDATA\windows-scripts"
powershell -NoProfile -ExecutionPolicy Bypass -File "$ws\run.ps1"            # kjør alt nå
Get-Content "$ws\windows-scripts.log" -Tail 40                                 # hva skjedde
powershell -NoProfile -ExecutionPolicy Bypass -File "$ws\run.ps1" -Status    # moduler, oppgave, MultiMC
```

Automatisk kjøring: en planlagt oppgave **Eirahub windows-scripts (brukernavn)** i Oppgaveplanlegging, ved innlogging og
hver 6. time. Får ikke brukeren lage innloggings-triggeren uten admin, kjøres den i stedet ved innlogging fra en snarvei i
Oppstart-mappen (`shell:startup`), og oppgaven bare hver 6. time. Kjøringen i bakgrunnen viser ikke vindu
(`conhost.exe --headless`).

## Fjern igjen

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/Eirahub/windows-scripts/main/install.ps1))) -Avinstaller
```

Fjerner oppgaven, oppstartssnarveien, Start-meny-mappen og `%LOCALAPPDATA%\windows-scripts` (med loggen og backupen).
MultiMC, Java, instanser og mods blir stående.

## Teste på en ekte PC (vanlig bruker uten admin, Windows 10 og 11)

Gjøres på én Windows 10-PC (22H2) og én Windows 11-PC, med en **vanlig bruker** (ikke administrator):

1. **Installer:** lim inn installasjonskommandoen i PowerShell. Det skal ikke komme noe UAC-spørsmål. Sjekk at
   det står Ferdig, og at `%LOCALAPPDATA%\Programs\MultiMC`, `%LOCALAPPDATA%\Programs\Temurin\17-jre`, `21-jre` og
   `25-jre` finnes. Start MultiMC, logg inn, start `Fabric Minecraft 26.3` og `Neoforge Minecraft 26.3`: Halison Code
   skal være lastet, og Eira Minecraft øverst i serverlisten.
2. **Automatisk kjøring:** `run.ps1 -Status` viser oppgaven og hvilke utløsere den har (`Logon, Time`, eller bare
   `Time` og en snarvei i Oppstart). Logg ut og inn: etter et minutt skal loggen ha en ny `=== Start ===`, uten at
   noe vindu blinket. I Oppgaveplanlegging: høyreklikk oppgaven, **Kjør**, og sjekk loggen igjen.
3. **Hver 6. time:** se at oppgaven har neste kjøretid i `-Status`, eller la PC-en stå og sjekk loggen.
4. **Oppdater Halison Code** fra Start-menyen: et vindu viser loggen og venter på Enter.
5. **MultiMC åpen:** kjør `run.ps1` med MultiMC åpen. Loggen skal si at instanser og grupper venter, og ingenting
   skal være ødelagt når MultiMC lukkes. Kjør igjen med MultiMC lukket.
6. **Minecraft i gang:** start en instans, kjør `run.ps1`. Den instansen hoppes over (serverlisten og jaren).
7. **Avinstaller:** kjør avinstalleringskommandoen. Oppgaven, snarveiene og `%LOCALAPPDATA%\windows-scripts`
   skal være borte, MultiMC, Java og instansene skal være der.
8. **Låst PC:** på en PC med låst språkmodus skal installasjonen stoppe med en tydelig melding før noe lastes ned.

## Utvikling

- Testene bruker [Pester 5](https://pester.dev): `powershell -NoProfile -File tests\kjor-tester.ps1` og
  `pwsh -NoProfile -File tests\kjor-tester.ps1` (Windows har bare Pester 3.4 innebygd, se toppen av
  [tests/kjor-tester.ps1](tests/kjor-tester.ps1)). Testene skriver bare i en midlertidig mappe og rører ikke
  MultiMC, Start-menyen eller Oppgaveplanlegging på maskinen.
- Alle stier kan overstyres med `WS_LOCALAPPDATA`, `WS_APPDATA` og `WS_USERPROFILE`, og `WS_NO_TASK=1` hopper over
  Oppgaveplanlegging. Slik kan `run.ps1` prøves mot en testmappe.
- `.ps1`-filene er UTF-8 **med** BOM (ellers leser Windows PowerShell 5.1 æøå feil), unntatt `install.ps1`, som er
  **uten** BOM fordi `irm | iex` ikke tåler BOM. `install.ps1` bruker aldri `exit`, fordi den kjører i brukerens vindu.
- `target_for`-tabellen (`Target-For` i [modules/halisoncode.ps1](modules/halisoncode.ps1)), valg av jar og Java-regelen
  holdes i takt med `modules/halisoncode.sh` og `modules/instance-java.sh` i ubuntu-scripts og `scripts/setup-multimc.ps1`
  i mod-repoet.
- Ikonet [files/halisoncode.ico](files/halisoncode.ico) lages fra mod-repoets `icon.png` med
  [tools/lag-ikon.ps1](tools/lag-ikon.ps1).

## Sikkerhet

PC-ene kjører det som ligger på `main`, som medlemmets egen bruker. Alle med skrivetilgang til dette repoet kan dermed
kjøre kode på medlemmenes PC-er. Hold tilgangen liten og slå på branch protection for `main`. Legg aldri passord eller
tokens her: repoet er offentlig.
