# Intune-StaleProfiles v1.0.1

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

En remediation för Intune som städar gamla användarprofiler och kvarlämnade filer på delade Windows 11-datorer. Profiler som inte använts på ett visst antal dagar tas bort, liksom trasiga profilposter i registret, föräldralösa mappar i `C:\Users`, TEMP-profiler och gamla filer i `C:\Windows\Temp`.

> **Obs:** Remediationen levereras med `$DryRun = $true`. Då loggas bara vad som *skulle* tas bort. Pilota, granska loggen och sätt sedan `$DryRun = $false`.

| Fil | Syfte |
|---|---|
| `Detect-StaleProfiles.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = remediation behövs). Gör inga ändringar. |
| `Remediate-StaleProfiles.ps1` | Tar bort gamla profiler och kvarlämnade filer |

## Vad som städas

| Område | Villkor | Hur |
|---|---|---|
| Användarprofiler (AD `S-1-5-21-*` och Entra ID `S-1-12-1-*`) | Inte använd på `$MaxProfileAgeDays` dagar | `Win32_UserProfile` (tar bort mapp och registerpost). Fallback: robocopy-radering + borttagning av registernyckeln. |
| `ProfileList` i registret | `.bak`-nycklar och poster vars mapp saknas | Nyckeln tas bort |
| `C:\Users\<mapp>` | Mapp utan profilpost, äldre än `$MaxProfileAgeDays` | Mappen tas bort |
| `C:\Users\TEMP*` | TEMP-profil som inte används | Mappen tas bort |
| `C:\Windows\Temp` | Filer äldre än `$MaxTempAgeDays` dagar | Filerna tas bort (låsta filer hoppas över) |

**Profilens ålder** läses från `LocalProfileUnloadTime`/`LocalProfileLoadTime` i `ProfileList`. `Win32_UserProfile.LastUseTime` och tidsstämpeln på `NTUSER.DAT` används inte, eftersom antivirus, Windows Update och indexering uppdaterar dem och får alla profiler att se nyanvända ut. `NTUSER.DAT` används bara som reserv om registervärdena saknas.

**Rörs aldrig:** inloggade profiler, systemprofiler, inbyggda Administrator (`*-500`), mappar som matchar `$ExcludedUsers` och TEMP-profiler med låst `NTUSER.DAT`.

## Konfiguration

Redigera regionen **CONFIG** överst i skripten:

```powershell
$MaxProfileAgeDays = 30
$MaxTempAgeDays    = 7
$ExcludedUsers     = @(
    'Administrator', 'Public', 'Default', 'Default User', 'All Users',
    'defaultuser*', 'WDAGUtilityAccount', 'svc_*'
)
$CleanWindowsTemp  = $true
```

Endast i remediationen:

```powershell
$DryRun           = $true   # sätt till $false efter pilot
$MaxDeletesPerRun = 25      # säkerhetsspärr per körning
```

**CONFIG-regionen måste vara identisk i båda skripten.** Annars kan detekteringen flagga klienter som remediationen inte åtgärdar. `$MaxDeletesPerRun` skyddar mot att t.ex. en felaktig systemklocka gör att allt ser gammalt ut. Det som blir kvar tas vid nästa körning.

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Stale Profiles Cleanup` |
| Publisher | Er organisation |
| Detection script file | `Detect-StaleProfiles.ps1` |
| Remediation script file | `Remediate-StaleProfiles.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skriptet signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med delade datorer, schema **Daily** (gärna nattetid, inloggade profiler hoppas över) |

## Verifiera

1. Kör `Detect-StaleProfiles.ps1` som administratör (helst som SYSTEM via `psexec -s`) på en testklient och kontrollera utdata.
2. Kör `Remediate-StaleProfiles.ps1` med `$DryRun = $true` och granska loggen.
3. Sätt `$DryRun = $false`, kör igen och kontrollera att detekteringen därefter är compliant.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-StaleProfiles.log` (roteras vid 5 MB)

## Begränsningar

- **Kombinera inte** med policyn *Delete user profiles older than a specified number of days* eller Storage Sense-regler för profiler. De städar i så fall samtidigt med olika logik.
- Borttagna profiler kan inte återställas. Lokala filer som inte synkats till OneDrive försvinner.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.1 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.0 | 2026-11-25 | Första versionen |
