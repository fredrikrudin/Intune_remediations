# Intune-WindowsLAPSHealth v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-12` – Windows LAPS Health. Kontrollerar att Windows LAPS är konfigurerat och att lösenordet roteras och sparas i katalogen.

> **Endast detektering.** Ladda upp detekteringsskriptet utan remediationsskript.

| Fil | Syfte |
|---|---|
| `Detect-WindowsLAPSHealth.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |

## Detektering

- Policy från CSP (`HKLM\SOFTWARE\Microsoft\Policies\LAPS`) eller GPO. `BackupDirectory` = 0 flaggas.
- Lyckat backup-event inom `PasswordAgeDays` + `$GraceDays`: **10029** (Entra ID) eller **10018** (AD) i `Microsoft-Windows-LAPS/Operational`.
- Flaggar äldre Microsoft LAPS (AdmPwd CSE) som fortfarande är installerat.

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$GraceDays        = 2
$ReportLegacyLAPS = $true
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Windows LAPS Health` |
| Publisher | Er organisation |
| Detection script file | `Detect-WindowsLAPSHealth.ps1` |
| Remediation script file | *(ingen)* |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Resultatet visas i kolumnen *Pre-remediation detection output* (Device status). Den kan exporteras.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-WindowsLAPSHealth.log`

## Att tänka på

- Felsök med `Get-LapsDiagnostics` eller event 10005, 10017 och 10025–10028.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
