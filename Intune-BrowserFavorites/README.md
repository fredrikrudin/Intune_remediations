# Intune-BrowserFavorites v1.0.1

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

En remediation för Intune som lägger ut standardfavoriter i **Microsoft Edge** och **Google Chrome** för alla användare på klienten. Den använder webbläsarnas egna policyer för hanterade favoriter. Favoriterna visas som en låst mapp (standardnamn *Company*) i favoritfältet. Användarna kan inte ändra eller ta bort mappen, men deras egna favoriter påverkas inte.

> **Obs:** Favoritlistan i v1.0.1 är exempellänkar. Byt ut den mot den riktiga listan innan utrullning.

| Fil | Syfte |
|---|---|
| `Detect-BrowserFavorites.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = remediation behövs) |
| `Remediate-BrowserFavorites.ps1` | Skriver policyerna till registret |

## Vad som sätts

| Webbläsare | Registernyckel (HKLM) | Värde | Typ |
|---|---|---|---|
| Edge | `SOFTWARE\Policies\Microsoft\Edge` | `ManagedFavorites` | REG_SZ (JSON) |
| Edge | `SOFTWARE\Policies\Microsoft\Edge` | `FavoritesBarEnabled` = 1 | REG_DWORD (valfritt) |
| Chrome | `SOFTWARE\Policies\Google\Chrome` | `ManagedBookmarks` | REG_SZ (JSON) |
| Chrome | `SOFTWARE\Policies\Google\Chrome` | `BookmarkBarEnabled` = 1 | REG_DWORD (valfritt) |

## Konfiguration

Redigera regionen **Configuration** överst i skripten:

```powershell
$FolderName = 'Company'
$Favorites  = @(
    [ordered]@{ name = 'Intranet'; url = 'https://intranet.example.com' }
    [ordered]@{ name = 'Tools'; children = @(
        [ordered]@{ name = 'My Apps'; url = 'https://myapps.microsoft.com' }
    )}
)
$ShowFavoritesBar = $true
```

- `name` + `url` är en favorit.
- `name` + `children` är en undermapp. Undermappar kan nästlas.
- `$ShowFavoritesBar = $false` lämnar inställningen för favoritfältet orörd.

**Konfigurationen måste vara identisk i båda skripten.** Detekteringen jämför den sparade JSON-strängen exakt. När listan ändras blir klienten non-compliant och den nya listan läggs ut vid nästa körning. Höj versionen i båda skripten och i versionshistoriken nedan.

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Browser Favorites` |
| Publisher | Er organisation |
| Detection script file | `Detect-BrowserFavorites.ps1` |
| Remediation script file | `Remediate-BrowserFavorites.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skriptet signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

## Verifiera

1. Kör `Remediate-BrowserFavorites.ps1` som administratör på en testklient.
2. Öppna `edge://policy` och `chrome://policy` och klicka **Reload policies**.
3. Kontrollera att `ManagedFavorites` och `ManagedBookmarks` har status **OK**.
4. Mappen syns i favoritfältet direkt eller efter nästa policyuppdatering (cirka 15 min) eller omstart av webbläsaren.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-BrowserFavorites.log`

## Begränsningar

- **Kombinera inte** med Settings Catalog-policyerna *Configure favorites* (Edge) eller *Managed Bookmarks* (Chrome). Båda metoderna skriver samma registervärden och skriver över varandra.
- Favoriterna är *hanterade* och kan inte redigeras av användaren. För redigerbara standardfavoriter som läggs ut en gång krävs en annan metod (skript i användarkontext eller `initial_preferences`).
- Att ta bort remediationen i Intune tar **inte** bort favoriterna. Radera registervärdena ovan för att städa.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.1 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.0 | 2026-11-25 | Första versionen (exempellänkar) |
