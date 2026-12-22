# Intune-OfficeC2RUpdateHealth v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-07` – Microsoft 365 Apps Update Health. Stöd för flytten av arbetsbelastningen *Office Click-to-Run apps*. ConfigMgr sätter `OfficeMgmtCOM = 1`, vilket gör att Office väntar på uppdateringar från ConfigMgr och blockerar uppdateringar från CDN/Intune.

| Fil | Syfte |
|---|---|
| `Detect-OfficeC2RUpdateHealth.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |
| `Remediate-OfficeC2RUpdateHealth.ps1` | Remediationsskript (exit 0 = åtgärdat, exit 1 = misslyckat/manuell åtgärd) |

## Detektering

- Klienter utan Click-to-Run räknas som OK.
- Flaggar `OfficeMgmtCOM` = 1 under `HKLM\SOFTWARE\Policies\Microsoft\office\16.0\common\officeupdate`.
- Flaggar `ClickToRunSvc` om den inte körs.
- Flaggar fel uppdateringskanal om `$DesiredChannel` är satt.

## Remediation

- Tar bort `OfficeMgmtCOM` och startar `ClickToRunSvc`.
- Byter kanal med `OfficeC2RClient.exe /changesetting` om en policy (`updatebranch`) inte säger något annat. Vid konflikt rapporteras MANUAL ACTION.
- Startar en tyst uppdateringskontroll (`/frequentupdate SCHEDULEDTASK`).

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$CheckOfficeMgmtCOM = $true
$DesiredChannel     = ''   # t.ex. 'MonthlyEnterprise'. Tom = endast rapport
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Microsoft 365 Apps Update Health` |
| Publisher | Er organisation |
| Detection script file | `Detect-OfficeC2RUpdateHealth.ps1` |
| Remediation script file | `Remediate-OfficeC2RUpdateHealth.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Rekommendation: kör detekteringen ensam mot en pilotgrupp i en vecka innan remediationsskriptet läggs till.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-OfficeC2RUpdateHealth.log`

## Att tänka på

- Giltiga kanaler: `Current`, `MonthlyEnterprise`, `SemiAnnual`, `SemiAnnualPreview`, `CurrentPreview`, `BetaChannel`.
- Aktivera först när Office-arbetsbelastningen är flyttad.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
