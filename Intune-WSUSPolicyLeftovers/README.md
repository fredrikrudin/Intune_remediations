# Intune-WSUSPolicyLeftovers v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-01` – WSUS Policy Cleanup. Hittar och tar bort kvarlämnade WSUS-, GPO- och ConfigMgr-värden under `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate` som blockerar **Windows Update for Business** (WUfB) efter att co-management-arbetsbelastningen *Windows Update policies* har flyttats till Intune.

| Fil | Syfte |
|---|---|
| `Detect-WSUSPolicyLeftovers.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |
| `Remediate-WSUSPolicyLeftovers.ps1` | Remediationsskript (exit 0 = åtgärdat, exit 1 = misslyckat/manuell åtgärd) |

## Detektering

- Läser nyckeln `WindowsUpdate` och undernyckeln `AU`.
- Flaggar WSUS-pekare (`WUServer`, `WUStatusServer`, `UpdateServiceUrlAlternate`), dual scan- och internetblockerande värden, äldre GPO-värden för deferral/target version, `SetPolicyDrivenUpdateSourceFor*` = 1 samt `AU\UseWUServer` = 1 och `AU\NoAutoUpdate` = 1.

## Remediation

- Exporterar nyckeln till en `.reg`-backup i `C:\ProgramData\IntuneRemediations\Backup`.
- Tar bort **endast** de flaggade värdena, inte hela nycklar.
- Startar om `wuauserv` och startar en ny sökning med `UsoClient StartScan`.
- Kontrollerar igen. Exit 1 om värden finns kvar eller har kommit tillbaka.

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$WUValuesAny  = @(...)   # tas bort om de finns
$WUValuesOne  = @(...)   # tas bort om = 1
$AUValuesOne  = @('UseWUServer','NoAutoUpdate')
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `WSUS Policy Cleanup` |
| Publisher | Er organisation |
| Detection script file | `Detect-WSUSPolicyLeftovers.ps1` |
| Remediation script file | `Remediate-WSUSPolicyLeftovers.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Rekommendation: kör detekteringen ensam mot en pilotgrupp i en vecka innan remediationsskriptet läggs till.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-WSUSPolicyLeftovers.log`

## Att tänka på

- Tilldela **endast** klienter där arbetsbelastningen Windows Update är flyttad till Intune och WUfB-ringar är tilldelade.
- Om en domän-GPO fortfarande sätter värdena kommer de tillbaka vid nästa GP-uppdatering och rapporteras som *recurred*. Rätta GPO:n vid källan.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
