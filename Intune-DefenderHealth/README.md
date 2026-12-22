# Intune-DefenderHealth v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-05` – Defender Health. Stöd för flytten av arbetsbelastningen *Endpoint Protection*. Kontrollerar att Microsoft Defender Antivirus är aktivt och uppdaterat och att SCEP-klienten är borttagen.

| Fil | Syfte |
|---|---|
| `Detect-DefenderHealth.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |
| `Remediate-DefenderHealth.ps1` | Remediationsskript (exit 0 = åtgärdat, exit 1 = misslyckat/manuell åtgärd) |

## Detektering

- `AMRunningMode` ≠ Normal (om inte `$AllowPassiveMode`).
- AM-tjänst, AV eller realtidsskydd avstängt.
- Signaturer äldre än `$MaxSigAgeHours`.
- Tamper Protection av (om `$RequireTamper`).
- Kvarlämnad *System Center Endpoint Protection* eller *Microsoft Security Client*.

## Remediation

- Startar `WinDefend`.
- Uppdaterar signaturerna med `Update-MpSignature`. Om det misslyckas används `MpCmdRun -SignatureUpdate -MMPC`.
- Försöker slå på realtidsskyddet.
- Avinstallerar SCEP med `Setup.exe /x /s /disableslowdown` (om `$RemoveSCEP`).
- Tamper Protection ändras **inte**. Den styrs från tenanten.

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$MaxSigAgeHours   = 48
$RequireTamper    = $true
$AllowPassiveMode = $false
$CheckSCEP        = $true
$RemoveSCEP       = $true   # endast remediation
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Defender Health` |
| Publisher | Er organisation |
| Detection script file | `Detect-DefenderHealth.ps1` |
| Remediation script file | `Remediate-DefenderHealth.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Var 8:e timme** |

Rekommendation: kör detekteringen ensam mot en pilotgrupp i en vecka innan remediationsskriptet läggs till.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-DefenderHealth.log`

## Att tänka på

- **Slå av `$RemoveSCEP`** tills EP-arbetsbelastningen är flyttad och klientinställningen *Manage Endpoint Protection client* i ConfigMgr är **No**. Annars installerar ConfigMgr om SCEP.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
