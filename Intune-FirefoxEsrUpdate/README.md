# Intune-FirefoxEsrUpdate v1.0.1

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

En remediation för Intune som håller Mozilla Firefox ESR (maskininstallation) på senaste ESR-versionen. Den körs som SYSTEM, installerar Mozillas officiella ESR-MSI och ber användaren stänga Firefox när uppdateringen inte kan installeras för att Firefox är igång.

| Fil | Syfte |
|---|---|
| `Detect-FirefoxEsrUpdate.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = remediation behövs). Gör inga ändringar. |
| `Remediate-FirefoxEsrUpdate.ps1` | Laddar ner och installerar rätt Firefox ESR-version, eller skjuter upp och visar notis om Firefox är igång |

## Vad som görs

**Detektering.** Hittar Firefox i `C:\Program Files\Mozilla Firefox`, `C:\Program Files (x86)\Mozilla Firefox` eller den `InstallLocation` som står i avinstallationsregistret. Installationen räknas som ESR om `defaults\pref\channel-prefs.js` har kanalen `esr` eller om avinstallationsnamnet innehåller *ESR*. Versionen läses från `firefox.exe`, och språk och arkitektur från avinstallationsnamnet (t.ex. `Mozilla Firefox ESR (x64 sv-SE)`).

Senaste ESR-version hämtas från Mozillas product-details API:
`https://product-details.mozilla.org/1.0/firefox_versions.json` (fälten `FIREFOX_ESR` och `FIREFOX_ESR_NEXT`).

**Målversion.** ESR ska byta huvudversion (t.ex. 140 → 153) kontrollerat, så som standard (`$AllowMajorUpgrade = $false`):

| Installerad gren | Mål |
|---|---|
| Stöds fortfarande (`FIREFOX_ESR` eller `FIREFOX_ESR_NEXT`) | Senaste versionen i samma gren, t.ex. 153.8.0 → 153.9.0 |
| Stöds inte längre | Nyaste ESR, t.ex. 140.x → 153.9.0 |

Med `$AllowMajorUpgrade = $true` är målet alltid nyaste ESR, även under överlappsperioden när en ny ESR-gren just har släppts. Grenar som bara finns kvar för gamla Windows-versioner (t.ex. `FIREFOX_ESR115` för Windows 7/8.1) räknas inte som stödda, så en 115-installation uppgraderas.

| Läge | Exit |
|---|---|
| Senaste versionen enligt målet ovan | 0 |
| Firefox ESR är inte installerat | 0 (Firefox ESR installeras **inte** av den här remediationen) |
| Bara vanlig Firefox (inte ESR) är installerad | 0 (hanteras inte här) |
| ARM64-installation | 0 (hanteras inte) |
| Senaste versionen kan inte hämtas (internet/proxy) | 0 (rapporteras som *unverified*) |
| Äldre än målversionen | **1, remediation körs** |

**Remediation.** Laddar ner MSI:n för målversionen med samma språk och arkitektur som den installerade Firefox:
`https://archive.mozilla.org/pub/firefox/releases/<version>esr/<win64|win32>/<språk>/Firefox%20Setup%20<version>esr.msi`

Saknas språket används `$FallbackLanguage` (`sv-SE`). Den digitala signaturen kontrolleras (status `Valid`, utfärdad till `O=Mozilla Corporation`) och MSI:n installeras tyst över befintlig installation:

```
msiexec /i FirefoxEsrSetup.msi /qn /norestart INSTALL_DIRECTORY_PATH="<befintlig mapp>"
        REMOVE_DISTRIBUTION_DIR=false DESKTOP_SHORTCUT=false TASKBAR_SHORTCUT=false
```

`REMOVE_DISTRIBUTION_DIR=false` behövs, annars tar installationen bort mappen `distribution` (med t.ex. `policies.json`). Exit-koderna 0, 1641 och 3010 räknas som lyckade. Eftersom Mozillas MSI bara är ett skal runt EXE-installationen och kan svara "lyckad" även när installationen misslyckats, kontrolleras versionen på `firefox.exe` efteråt.

**När Firefox är igång.** Firefox kan inte, som Chrome, lägga en uppdatering åt sidan och byta vid omstart. Installeras den över en körande Firefox blir filer kvar tills omstart av datorn. Därför stängs Firefox **inte**, utan uppdateringen skjuts upp (`DEFERRED`) och installeras vid en senare körning när Firefox är stängt. Inloggade användare får en Windows-notis från **IT Support**, högst en gång per dygn (`$ToastIntervalHours`):

> **Firefox ESR behöver uppdateras**
> Stäng Firefox när du har möjlighet, så installeras uppdateringen automatiskt.
> [ OK ]

Med `$CloseRunningFx = $true` stängs Firefox i stället direkt (utan att fråga) och användaren får efteråt notisen *Firefox ESR har uppdaterats – Firefox stängdes för att installera en säkerhetsuppdatering. Du kan starta Firefox igen.*

Notisen visas på samma sätt som i Intune-ChromeUpdate: avsändarnamnet registreras i `HKLM\SOFTWARE\Classes\AppUserModelId\IT.Support`, `Show-FirefoxEsrUpdateToast.ps1` skrivs till `C:\Program Files\IntuneRemediations\FirefoxEsrUpdate` och körs en gång som inloggad användare via en tillfällig schemalagd aktivitet (`IntuneRemediations-FirefoxEsrUpdate-Toast`) som tas bort efteråt. Tidpunkten för senaste påminnelse sparas i `HKLM\SOFTWARE\IntuneRemediations\Intune-FirefoxEsrUpdate` (`LastDeferToast`).

## Konfiguration

| Variabel | Skript | Standard | Betydelse |
|---|---|---|---|
| `$AllowMajorUpgrade` | **Båda** (måste vara lika) | `$false` | `$true` = alltid nyaste ESR-grenen |
| `$FallbackLanguage` | Remediate | `sv-SE` | Språk om det installerade inte kan läsas eller saknar MSI |
| `$CloseRunningFx` | Remediate | `$false` | Stäng Firefox utan att fråga för att uppdatera direkt |
| `$MsiProperties` | Remediate | se ovan | Extra MSI-egenskaper |
| `$NotifyUser` | Remediate | `$true` | Visa notiser |
| `$ToastIntervalHours` | Remediate | `24` | Minsta tid mellan två "stäng Firefox"-notiser |
| `$ToastDeferTitle`, `$ToastDeferText`, `$ToastClosedTitle`, `$ToastClosedText`, `$ToastButton` | Remediate | se ovan | Notisernas text. Skriptet är ren ASCII, så å/ä/ö skrivs som `[char]`-koder (`$aa` = å, `$ae` = ä, `$oe` = ö). |
| `$ToastAppName` | Remediate | `IT Support` | Avsändarnamnet i notisen |

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Update Firefox ESR` |
| Publisher | Er organisation |
| Detection script file | `Detect-FirefoxEsrUpdate.ps1` |
| Remediation script file | `Remediate-FirefoxEsrUpdate.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skriptet signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Hourly**, t.ex. var 4:e timme |

Ett tätare schema än Daily gör att uppdateringen hinner installeras när användaren väl har stängt Firefox. Notisen begränsas ändå till en per dygn.

Loggar:
- `C:\ProgramData\IntuneRemediations\Logs\Intune-FirefoxEsrUpdate.log`
- `C:\ProgramData\IntuneRemediations\Logs\Intune-FirefoxEsrUpdate-msi.log`

## Begränsningar

- Klienten måste nå `product-details.mozilla.org` och `archive.mozilla.org` som SYSTEM (kontrollera proxy).
- Fungerar även om Firefox egen uppdatering är avstängd via policy (`DisableAppUpdate`), eftersom MSI:n installeras direkt.
- Medan uppdateringen väntar på att Firefox stängs visar Intune remediationen som *Recurred* / inte åtgärdad.
- Bara den första ESR-installationen som hittas uppdateras. Vanlig Firefox (Release) och användarinstallationer hanteras inte.
- 32-bitars Firefox ESR uppdateras med 32-bitars MSI (byts inte till 64-bitars).
- Windows on ARM hanteras inte.
- Ingen notis visas om ingen är inloggad eller om Stör ej / Fokus är på.
- Ett PowerShell-fönster kan blinka till kort när notisen visas.
- Med `$CloseRunningFx = $true` stängs Firefox hårt. Osparat arbete i formulär kan försvinna, och flikarna återställs bara om användaren väljer det.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.1 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.0 | 2026-12-17 | Första versionen |
