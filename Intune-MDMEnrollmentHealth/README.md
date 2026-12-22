# Intune-MDMEnrollmentHealth v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-02` – MDM Enrollment Health. Hittar klienter där MDM-kanalen (OMA-DM) är trasig trots att Intune Management Extension fungerar. IME har en egen kanal, och remediations körs via den.

| Fil | Syfte |
|---|---|
| `Detect-MDMEnrollmentHealth.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |
| `Remediate-MDMEnrollmentHealth.ps1` | Remediationsskript (exit 0 = åtgärdat, exit 1 = misslyckat/manuell åtgärd) |

## Detektering

- Intune-enrollment under `HKLM\SOFTWARE\Microsoft\Enrollments` (ProviderID `MS DM Server`) med `EnrollmentState` = 1.
- Schemalagda uppgifter under `\Microsoft\Windows\EnterpriseMgmt\<GUID>\`.
- Certifikatet *Microsoft Intune MDM Device CA* i `LocalMachine\My`. Det får inte gå ut inom `$CertWarnDays` dagar.
- Senaste lyckade OMA-DM-synk (`ServerLastSuccessTime`), högst `$MaxSyncAgeHours` timmar gammal.
- `dmwappushservice` får inte vara Disabled.

## Remediation

- Aktiverar `dmwappushservice` (Manual) och startar den.
- Tvingar en MDM-synk via uppgiften `PushLaunch`.
- Saknad enrollment, saknade uppgifter eller ett utgånget certifikat rapporteras som **MANUAL ACTION**. Skriptet gör aldrig unenroll eller re-enroll automatiskt.

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$CertWarnDays    = 30
$MaxSyncAgeHours = 72
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `MDM Enrollment Health` |
| Publisher | Er organisation |
| Detection script file | `Detect-MDMEnrollmentHealth.ps1` |
| Remediation script file | `Remediate-MDMEnrollmentHealth.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Var 8:e timme** |

Rekommendation: kör detekteringen ensam mot en pilotgrupp i en vecka innan remediationsskriptet läggs till.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-MDMEnrollmentHealth.log`

## Att tänka på

- Re-enrollment ska vara en styrd åtgärd från servicedesk, inte automatisk.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
