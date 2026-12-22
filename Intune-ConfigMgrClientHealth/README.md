# Intune-ConfigMgrClientHealth v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-04` – ConfigMgr Client Health. Så länge klienterna är co-managed blir arbetsbelastningar som inte är flyttade ohanterade om ConfigMgr-klienten är trasig.

| Fil | Syfte |
|---|---|
| `Detect-ConfigMgrClientHealth.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |
| `Remediate-ConfigMgrClientHealth.ps1` | Remediationsskript (exit 0 = åtgärdat, exit 1 = misslyckat/manuell åtgärd) |

## Detektering

- Tjänsten `CcmExec` finns och körs. Om den saknas och `$ClientExpected = $false` räknas klienten som OK.
- WMI-namnrymden `root\ccm` svarar (`SMS_Client`). Klientversionen rapporteras.
- Senaste Machine Policy Retrieval är högst `$MaxPolicyAgeDays` dagar gammal.

## Remediation

- Sätter `CcmExec` till Automatic och startar tjänsten.
- Kör inbyggda `ccmrepair.exe` om WMI inte svarar (`$AllowCcmRepair`).
- Startar Machine Policy Retrieval och Evaluation.
- En saknad klient rapporteras som **MANUAL ACTION**. Installera om den med ordinarie metod.

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$ClientExpected   = $true   # $false när ConfigMgr avvecklas
$MaxPolicyAgeDays = 7
$AllowCcmRepair   = $true   # endast remediation
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `ConfigMgr Client Health` |
| Publisher | Er organisation |
| Detection script file | `Detect-ConfigMgrClientHealth.ps1` |
| Remediation script file | `Remediate-ConfigMgrClientHealth.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Rekommendation: kör detekteringen ensam mot en pilotgrupp i en vecka innan remediationsskriptet läggs till.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-ConfigMgrClientHealth.log`

## Att tänka på

- Sätt `$ClientExpected = $false` när ConfigMgr-klienten avinstalleras.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
