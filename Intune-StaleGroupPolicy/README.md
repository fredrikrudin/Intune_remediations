# Intune-StaleGroupPolicy v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-10` – Stale Group Policy Refresh. Hittar domänanslutna klienter, ofta distansanvändare, som inte har hämtat datorpolicy på länge.

| Fil | Syfte |
|---|---|
| `Detect-StaleGroupPolicy.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |
| `Remediate-StaleGroupPolicy.ps1` | Remediationsskript (exit 0 = åtgärdat, exit 1 = misslyckat/manuell åtgärd) |

## Detektering

- Klienter som inte är domänanslutna räknas som OK.
- Läser senaste GP-körning från `Group Policy\State\Machine\Extension-List\{00000000-…}` (StartTimeHi/Lo).
- Flaggar om den är äldre än `$MaxAgeDays`.

## Remediation

- Kontrollerar att en DC går att nå (`nltest /dsgetdc`). Om ingen DC nås gör skriptet inget mer.
- Kör `gpupdate /target:computer /force`. Bara datorpolicy, så användaren får ingen fråga om utloggning eller omstart.

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$MaxAgeDays = 7
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Stale Group Policy Refresh` |
| Publisher | Er organisation |
| Detection script file | `Detect-StaleGroupPolicy.ps1` |
| Remediation script file | `Remediate-StaleGroupPolicy.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Rekommendation: kör detekteringen ensam mot en pilotgrupp i en vecka innan remediationsskriptet läggs till.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-StaleGroupPolicy.log`

## Att tänka på

- Off-network-klienter rapporteras som FAILED ("No DC reachable"). Det tyder på problem med VPN eller nätverk, inte med policy.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
