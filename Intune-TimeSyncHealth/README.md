# Intune-TimeSyncHealth v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-11` – Time Sync Health. Klockavvikelse slår ut Kerberos (5 minuters tolerans), validering av Entra-token och certifikatkontroller.

| Fil | Syfte |
|---|---|
| `Detect-TimeSyncHealth.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |
| `Remediate-TimeSyncHealth.ps1` | Remediationsskript (exit 0 = åtgärdat, exit 1 = misslyckat/manuell åtgärd) |

## Detektering

- `W32Time` får inte saknas eller vara Disabled.
- Mäter verklig avvikelse med `w32tm /stripchart` mot domänen (DC). Om ingen DC svarar används `$PublicPeer`. Fungerar med både svensk och engelsk språkinställning.
- Flaggar om avvikelsen är större än `$MaxSkewSeconds`. Om ingen referens nås rapporteras *unmeasured* utan att flaggas.

## Remediation

- Sätter `W32Time` till Automatic och konfigurerar källan: `domhier` för domänanslutna klienter, annars `$NonDomainPeers`.
- Startar om tjänsten och kör `w32tm /resync /force`.
- Mäter igen.

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$MaxSkewSeconds = 60
$PublicPeer     = 'time.windows.com'
$NonDomainPeers = 'time.windows.com,0x9'   # remediation
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Time Sync Health` |
| Publisher | Er organisation |
| Detection script file | `Detect-TimeSyncHealth.ps1` |
| Remediation script file | `Remediate-TimeSyncHealth.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Rekommendation: kör detekteringen ensam mot en pilotgrupp i en vecka innan remediationsskriptet läggs till.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-TimeSyncHealth.log`

## Att tänka på

- Byt `time.windows.com` mot en intern NTP-källa om en sådan används.
- En GPO som styr NTP har företräde framför `w32tm /config`.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
