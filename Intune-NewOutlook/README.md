# Intune-NewOutlook v1.0.1

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

En remediation för Intune som tar bort nya Outlook för Windows (`Microsoft.OutlookForWindows`) och hindrar att Windows Update installerar tillbaka den.

| Fil | Syfte |
|---|---|
| `Detect-NewOutlook.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = remediation behövs). Gör inga ändringar. |
| `Remediate-NewOutlook.ps1` | Tar bort appen och blockerar ominstallation |

## Vad som görs

1. Appx-paketet tas bort för alla befintliga användare.
2. Provisioned package tas bort, så att nya användare inte får appen.
3. Registernyckeln `HKLM\SOFTWARE\Microsoft\WindowsUpdate\Orchestrator\UScheduler_Oobe\OutlookUpdate` tas bort, så att Windows Update/OOBE inte installerar om appen.

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Remove New Outlook` |
| Publisher | Er organisation |
| Detection script file | `Detect-NewOutlook.ps1` |
| Remediation script file | `Remediate-NewOutlook.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skriptet signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-NewOutlook.log`

## Begränsningar

- Funktionsuppdateringar kan installera om appen eller återskapa registernyckeln. Det dagliga schemat tar bort dem igen.
- Knappen *Prova nya Outlook* i klassiska Outlook döljs inte av skripten, eftersom inställningen ligger per användare (HKCU). Använd Settings Catalog: **Microsoft Outlook 2016 → Hide the "Try the new Outlook" toggle**.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.1 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.0 | 2026-12-03 | Första versionen |
