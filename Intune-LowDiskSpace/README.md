# Intune-LowDiskSpace v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-09` – Disk Space Cleanup. Frigör utrymme på systemdisken utan att röra användardata.

| Fil | Syfte |
|---|---|
| `Detect-LowDiskSpace.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |
| `Remediate-LowDiskSpace.ps1` | Remediationsskript (exit 0 = åtgärdat, exit 1 = misslyckat/manuell åtgärd) |

## Detektering

- Flaggar om ledigt utrymme är under `$MinFreeGB` **eller** under `$MinFreePercent` procent.

## Remediation

- Rensar `C:\Windows\Temp` och varje profils `AppData\Local\Temp` (filer äldre än `$TempAgeDays` dagar).
- Rensar `SoftwareDistribution\Download`. Tjänsterna stoppas och startas igen.
- Rensar Delivery Optimization-cachen och WER-rapporter.
- ConfigMgr-cache: rensar via API (objekt äldre än `$CcmCacheAgeDays`), eller tar bort en kvarlämnad `ccmcache`-mapp om klienten är borta.
- Rör **aldrig** Dokument, Hämtade filer, Skrivbord, OneDrive eller Papperskorgen.

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$MinFreeGB       = 10
$MinFreePercent  = 10
$TempAgeDays     = 7    # remediation
$CcmCacheAgeDays = 14   # remediation
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Disk Space Cleanup` |
| Publisher | Er organisation |
| Detection script file | `Detect-LowDiskSpace.ps1` |
| Remediation script file | `Remediate-LowDiskSpace.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Rekommendation: kör detekteringen ensam mot en pilotgrupp i en vecka innan remediationsskriptet läggs till.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-LowDiskSpace.log`

## Att tänka på

- Om det fortfarande är fullt efter rensningen (exit 1) beror det troligen på användardata. Det kräver manuell uppföljning.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
