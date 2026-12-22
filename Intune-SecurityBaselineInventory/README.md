# Intune-SecurityBaselineInventory v1.0.2

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

`REM-13` – Security Baseline Inventory. Samlar in data som Intune inte inventerar själv. Resultatet visas i kolumnen *Pre-remediation detection output* och kan exporteras till CSV.

> **Endast detektering.** Ladda upp detekteringsskriptet utan remediationsskript.

| Fil | Syfte |
|---|---|
| `Detect-SecurityBaselineInventory.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = problem) |

## Detektering

- TPM-version och status, Secure Boot (On/Off/Unsupported).
- Om **Windows UEFI CA 2023** finns i UEFI-db. Microsofts Secure Boot-CA:er från 2011 började gå ut i juni 2026.
- VBS-status, BIOS-version och datum, modell, OS-build + UBR.
- Flaggar TPM < 2.0, Secure Boot ej On, saknad CA 2023 och BIOS äldre än `$MaxBiosAgeDays`.

## Konfiguration

Redigera regionen **Configuration** överst i skripten. Värden som finns i båda skripten måste vara identiska.

```powershell
$CheckCA2023    = $true
$MaxBiosAgeDays = 730   # 0 = flagga inte BIOS-ålder
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Security Baseline Inventory` |
| Publisher | Er organisation |
| Detection script file | `Detect-SecurityBaselineInventory.ps1` |
| Remediation script file | *(ingen)* |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Weekly** |

Resultatet visas i kolumnen *Pre-remediation detection output* (Device status). Den kan exporteras.

## Utdata och logg

Varje rad till Intune börjar med `v1.0.2 | <STATUS> | …`, där STATUS är `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` eller `ERROR`.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-SecurityBaselineInventory.log`

## Att tänka på

- Exit 1 används bara för att det ska gå att filtrera fram "with issues" i rapporten.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.2 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.1 | 2026-12-03 | Loggsökväg anpassad till repo-standard |
| 1.0.0 | 2026-11-25 | Första versionen |
