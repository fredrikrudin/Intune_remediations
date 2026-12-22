# Intune-HybridJoinPRT v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-03` – Hybrid Join / PRT Health. Ger en rapport över klienter och användare som kommer att få problem med SSO eller Conditional Access, innan arbetsbelastningar flyttas. Primary Refresh Token (PRT) är per användare och skriptet körs därför i användarkontext.

> **Endast detektering.** Ladda upp detekteringsskriptet utan remediationsskript.

| Fil | Syfte |
|---|---|
| `Detect-HybridJoinPRT.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |

## Detektering

- Tolkar `dsregcmd /status`.
- Flaggar `AzureAdJoined` ≠ YES, `DomainJoined` ≠ YES (om `$RequireDomainJoin`), `AzureAdPrt` ≠ YES och `DeviceAuthStatus` ≠ SUCCESS.

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$RequireDomainJoin = $true   # $false för molnbaserade (Entra joined) klienter
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Hybrid Join / PRT Health` |
| Publisher | Er organisation |
| Detection script file | `Detect-HybridJoinPRT.ps1` |
| Remediation script file | *(ingen)* |
| Run this script using the logged-on credentials | **Yes** (körs som inloggad användare) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Resultatet visas i kolumnen *Pre-remediation detection output* (Device status). Den kan exporteras.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `%TEMP%\IntuneRemediations\Logs\Intune-HybridJoinPRT.log`

## Att tänka på

- Ingen remediation. Åtgärder för join och PRT (`dsregcmd /leave`, ny join, synk av enhetsobjekt) görs av servicedesk.
- Loggen skrivs till `%TEMP%` eftersom skriptet körs som användare.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
