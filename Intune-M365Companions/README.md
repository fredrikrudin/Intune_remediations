# Intune-M365Companions v1.0.1

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

En remediation för Intune som tar bort Microsoft 365 Companion-apparna (People, Files och Calendar), Appx-paketet `Microsoft.M365Companions`.

| Fil | Syfte |
|---|---|
| `Detect-M365Companions.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = remediation behövs). Gör inga ändringar. |
| `Remediate-M365Companions.ps1` | Tar bort apparna |

## Vad som görs

1. Appx-paketet tas bort för alla befintliga användare.
2. Provisioned package tas bort, så att nya användare inte får apparna.

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Remove M365 Companion apps` |
| Publisher | Er organisation |
| Detection script file | `Detect-M365Companions.ps1` |
| Remediation script file | `Remediate-M365Companions.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skriptet signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-M365Companions.log`

## Begränsningar

- Microsoft installerar Companion-apparna automatiskt på klienter med Microsoft 365-appar. Stäng av automatisk installation i **Microsoft 365 Apps admin center** (inställningen för Microsoft 365 companion apps under Modern App Settings), annars kommer apparna tillbaka och tas bort igen vid varje körning.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.1 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.0 | 2026-12-03 | Första versionen (ersätter tidigare fristående detekteringsskript) |
