# Felles innstillinger for alle PC-ene.
# Endringer her når PC-ene ved neste kjøring (innlogging eller hver 6. time).
# Én PC kan overstyre hva som helst i config.local.ps1 i installmappen (%LOCALAPPDATA%\windows-scripts).

# Moduler som kjøres, i denne rekkefølgen. Fjern et navn for å slå av modulen.
# En avslått modul rydder etter seg hvis den kan (f.eks. fjerner startmeny Start-meny-mappen).
# Tilgjengelige: se mappen modules\.
$MODULES = "multimc java halisoncode instance-java klubb startmeny"

# Hvor PC-ene henter siste versjon av dette repoet
$REPO_ZIP = "https://codeload.github.com/Eirahub/windows-scripts/zip/refs/heads/main"

# --- multimc: finn eller installer MultiMC for brukeren, og oppdater den ---
$MULTIMC_URL = "https://files.multimc.org/downloads/mmc-stable-win32.zip"
$MULTIMC_NEW_DIR = "Programs\MultiMC"   # relativt til %LOCALAPPDATA%, brukes hvis MultiMC mangler
$MULTIMC_MEMORY_MB = ""                 # minne til Minecraft i MB, tom = en tredel av RAM (2048 til 4096)

# --- java: Eclipse Temurin som zip fra Adoptium, i %LOCALAPPDATA%\Programs\Temurin\<versjon>-<type> ---
$JAVA_VERSIONS = "17 21 25"
$JAVA_KIND = "jre"                      # jre eller jdk

# --- instance-java: gi hver MultiMC-instans riktig Java (17, 21 eller 25) ---
# (ingen innstillinger, bruker JAVA_KIND over)

# --- halisoncode: siste Halison Code-mod (og Fabric API) i MultiMC-instansene ---
# Instanser som har moden får siste versjon. I tillegg én klubbinstans per loader på nyeste
# Minecraft-versjon moden finnes for, f.eks. "Fabric Minecraft 26.3".
$HALISON_REPO = "halisonworks/mod-halisoncode"
$HALISON_PRERELEASE = 1                 # 1 = ta med forhåndsutgivelser (alle releases hittil er det)
$HALISON_FABRIC_API = 1                 # 1 = hent også Fabric API til Fabric-instanser
$HALISON_LOADERS = "fabric forge neoforge"   # én klubbinstans per loader, når siste release har jar for den

# --- klubb: klubbens servere i alle instanser, og gruppen i MultiMC ---
# Én per linje, "Navn|adresse" (adresse uten port bruker 25565). Står øverst i serverlisten.
$KLUBB_SERVERS = "
Eira Minecraft|minecraft.eirahub.no
"
$KLUBB_GROUP = "Eira Kodeklubb"
# Flere klubbinstanser som lages hvis de mangler, én per linje: "Navn|loader|Minecraft-versjon",
# loader er vanilla, fabric, forge eller neoforge. Får ikke Halison Code. Eksempel:
#   Eira Vanilla 1.21.11|vanilla|1.21.11
$KLUBB_INSTANCES = ""
