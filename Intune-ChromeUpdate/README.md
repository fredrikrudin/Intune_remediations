# Intune-ChromeUpdate v1.1.1

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

En remediation för Intune som håller Google Chrome (maskininstallation i Program Files) på senaste Stable-versionen. Den körs som SYSTEM, installerar Googles officiella Enterprise-MSI och visar en notis till användaren när Chrome behöver startas om.

| Fil | Syfte |
|---|---|
| `Detect-ChromeUpdate.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = remediation behövs). Gör inga ändringar. |
| `Remediate-ChromeUpdate.ps1` | Laddar ner och installerar senaste Chrome, och visar notis vid behov |

## Vad som görs

**Detektering.** Läser versionen på `chrome.exe` i Program Files och på `new_chrome.exe` (en uppdatering som väntar på att Chrome startas om). Senaste Stable-version hämtas från Googles VersionHistory API:
`https://versionhistory.googleapis.com/v1/chrome/platforms/win64/channels/stable/versions/all/releases?filter=endtime=none`

| Läge | Exit |
|---|---|
| Senaste versionen | 0 |
| Uppdaterad, väntar på omstart av Chrome | 0 |
| Chrome är inte installerat | 0 (Chrome installeras **inte** av den här remediationen) |
| Senaste versionen kan inte hämtas (internet/proxy) | 0 (rapporteras som *unverified*) |
| Äldre än senaste Stable | **1, remediation körs** |

**Remediation.** Laddar ner `https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi`, kontrollerar den digitala signaturen (status `Valid`, utfärdad till `O=Google LLC`) och installerar tyst med `msiexec /qn /norestart`. Exit-koderna 0, 1641 och 3010 räknas som lyckade. Chrome stängs **inte**. Är Chrome igång läggs uppdateringen klar och används nästa gång användaren startar om webbläsaren.

**Notis till användaren.** När uppdateringen väntar på omstart får inloggade användare en Windows-notis från **IT Support**:

> **Google Chrome har uppdaterats**
> Starta om Chrome för att slutföra uppdateringen. Dina flikar öppnas igen automatiskt.
> [ OK ]

Notisen ligger kvar tills användaren klickar OK och hamnar sedan i Meddelandecenter. SYSTEM kan inte visa notiser direkt i en användares session, så skriptet registrerar avsändarnamnet (`HKLM\SOFTWARE\Classes\AppUserModelId\IT.Support`), skriver `Show-ChromeUpdateToast.ps1` till `C:\Program Files\IntuneRemediations\ChromeUpdate` och kör det en gång som inloggad användare via en tillfällig schemalagd aktivitet (`IntuneRemediations-ChromeUpdate-Toast`) som tas bort efteråt.

## Konfiguration

| Variabel | Skript | Standard | Betydelse |
|---|---|---|---|
| `$NotifyUser` | Remediate | `$true` | Visa notis när Chrome behöver startas om |
| `$ToastTitle`, `$ToastText`, `$ToastButton` | Remediate | se ovan | Notisens text. Skriptet är ren ASCII, så å/ä/ö skrivs som `[char]`-koder (`$oe` = ö). |
| `$ToastAppName` | Remediate | `IT Support` | Avsändarnamnet i notisen |

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Update Google Chrome` |
| Publisher | Er organisation |
| Detection script file | `Detect-ChromeUpdate.ps1` |
| Remediation script file | `Remediate-ChromeUpdate.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skriptet signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Loggar:
- `C:\ProgramData\IntuneRemediations\Logs\Intune-ChromeUpdate.log`
- `C:\ProgramData\IntuneRemediations\Logs\Intune-ChromeUpdate-msi.log`

## Begränsningar

- Klienten måste nå `versionhistory.googleapis.com` och `dl.google.com` som SYSTEM (kontrollera proxy).
- Fungerar även om Google Update är avstängt via policy (`UpdateDefault` = 0), eftersom MSI:n installeras direkt.
- En befintlig 32-bitars Chrome ersätts med 64-bitars.
- Användarinstallationer (`%LocalAppData%\Google\Chrome`) hanteras inte.
- Windows on ARM hanteras inte (x64-MSI:n används).
- Ingen notis visas om ingen är inloggad, om Chrome inte var igång (uppdateringen gäller redan) eller om Stör ej / Fokus är på.
- Ett PowerShell-fönster kan blinka till kort när notisen visas.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.1.1 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.1.0 | 2026-12-17 | Notis till inloggad användare när Chrome behöver startas om. Arbetsmappen flyttad till `C:\Program Files\IntuneRemediations\ChromeUpdate` (bara admin kan skriva) |
| 1.0.0 | 2026-12-17 | Första versionen |
