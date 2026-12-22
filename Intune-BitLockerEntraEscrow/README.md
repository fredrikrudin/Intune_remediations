# Intune-BitLockerEntraEscrow v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-06` – BitLocker Escrow to Entra ID. Klienter som krypterades under MBAM/ConfigMgr har ofta återställningsnyckeln enbart i MBAM eller AD. Den här remediationen ser till att nyckeln också finns i Entra ID/Intune.

| Fil | Syfte |
|---|---|
| `Detect-BitLockerEntraEscrow.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |
| `Remediate-BitLockerEntraEscrow.ps1` | Remediationsskript (exit 0 = åtgärdat, exit 1 = misslyckat/manuell åtgärd) |

## Detektering

- Gäller krypterade OS-volymer och fasta datavolymer (`$IncludeDataVolumes`). Flyttbara diskar ignoreras.
- Flaggar volymer som saknar ett RecoveryPassword-skydd.
- Ett skydd räknas som sparat om markören `HKLM\SOFTWARE\IntuneRemediations\BitLockerEscrow\<Id>` finns **eller** om event 845 med skyddets ID finns i BitLocker-loggarna.
- Okrypterade klienter rapporteras men flaggas inte. Kryptering hanteras av policy.

## Remediation

- Kräver att klienten är Entra- eller hybrid-ansluten. Annars rapporteras **MANUAL ACTION**.
- Lägger till ett RecoveryPassword-skydd om det saknas.
- Kör `BackupToAAD-BitLockerKeyProtector` och skriver markören när den lyckas.
- Tar aldrig bort eller roterar befintliga skydd och loggar aldrig lösenordet.

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$IncludeDataVolumes = $true
$MarkerKey          = 'HKLM:\SOFTWARE\IntuneRemediations\BitLockerEscrow'
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `BitLocker Escrow to Entra ID` |
| Publisher | Er organisation |
| Detection script file | `Detect-BitLockerEntraEscrow.ps1` |
| Remediation script file | `Remediate-BitLockerEntraEscrow.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Rekommendation: kör detekteringen ensam mot en pilotgrupp i en vecka innan remediationsskriptet läggs till.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-BitLockerEntraEscrow.log`

## Att tänka på

- Verifiera i Intune under *Devices → \<enhet\> → Recovery keys* eller i Entra ID under *Devices → BitLocker keys*.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
