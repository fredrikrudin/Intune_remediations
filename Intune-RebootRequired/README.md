# Intune-RebootRequired v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-08` – Reboot / Uptime Notification. Visar en toast-notis för användaren när datorn inte har startats om på länge eller har uppdateringar som väntar på omstart. Datorn startas **aldrig** om automatiskt.

| Fil | Syfte |
|---|---|
| `Detect-RebootRequired.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |
| `Remediate-RebootRequired.ps1` | Remediationsskript (exit 0 = åtgärdat, exit 1 = misslyckat/manuell åtgärd) |

## Detektering

- Uptime > `$MaxUptimeDays` (från `LastBootUpTime`).
- Väntande omstart: `CBS\RebootPending` eller `WindowsUpdate\Auto Update\RebootRequired`.

## Remediation

- Visar en toast av typen *reminder*, som ligger kvar tills användaren stänger den, med IT Support som avsändare.

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$MaxUptimeDays        = 7
$IncludePendingReboot = $true
$ToastTitle = 'IT Support: Please restart your computer'   # remediation
$ToastBody  = '...'
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Reboot / Uptime Notification` |
| Publisher | Er organisation |
| Detection script file | `Detect-RebootRequired.ps1` |
| Remediation script file | `Remediate-RebootRequired.ps1` |
| Run this script using the logged-on credentials | **Yes** (körs som inloggad användare) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily (under arbetstid)** |

Rekommendation: kör detekteringen ensam mot en pilotgrupp i en vecka innan remediationsskriptet läggs till.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `%TEMP%\IntuneRemediations\Logs\Intune-RebootRequired.log`

## Att tänka på

- Med snabbstart (Fast Startup) nollställer *Stäng av* inte uptime. Det gör bara *Starta om*.
- Status blir *recurred* tills användaren startar om. Det är förväntat.
- Texten är på engelska. Översätt i skriptet om du vill (spara som UTF-8 om du använder å, ä, ö).
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
