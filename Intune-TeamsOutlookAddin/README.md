# Intune-TeamsOutlookAddin v1.1.1

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

En remediation för Intune som aktiverar **Teams-mötestillägget** (`TeamsAddin.FastConnect`) i **klassiska Outlook** när det har inaktiverats. Nya Outlook har Teams-möten inbyggt och använder inte tillägget.

| Fil | Syfte |
|---|---|
| `Detect-TeamsOutlookAddin.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = remediation behövs). Gör inga ändringar. |
| `Remediate-TeamsOutlookAddin.ps1` | Aktiverar tillägget och ber användaren starta om Outlook |

## Vad den gör

| Kontroll | Åtgärd (HKCU) |
|---|---|
| `LoadBehavior` är 3 | Sätter värdet till 3 |
| Tillägget finns i `DoNotDisableAddinList` | Lägger till det med värdet 1, så att Outlook inte inaktiverar det igen |
| Tillägget finns inte i `DisabledItems` eller `CrashingAddinList` | Tar bort enbart Teams-posterna |

Outlook stängs aldrig. Om tillägget var avstängt (fel `LoadBehavior` eller listat i `DisabledItems`/`CrashingAddinList`) och Outlook är igång visas en notis (toast) från "Swedavia IT" som ber användaren starta om Outlook. Notisen är på svenska i svenskt Windows, annars på engelska. Avsändaren ändras i `$ToastSender` och texten i `Get-ToastXml`.

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Swedavia - Teams Outlook Add-in` |
| Publisher | Swedavia |
| Detection script file | `Detect-TeamsOutlookAddin.ps1` |
| Remediation script file | `Remediate-TeamsOutlookAddin.ps1` |
| Run this script using the logged-on credentials | **Yes** (inställningarna är per användare) |
| Enforce script signature check | No (eller Yes om skripten signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Pilotgrupp först, schema **Daily** |

Att tillägget bara saknades i `DoNotDisableAddinList` ger ingen notis, eftersom det då redan laddas.

Ingen lokal loggfil skrivs, eftersom skripten körs som användaren. Resultatet syns i Intune.

## Resultat som kräver manuell åtgärd

| Utdata | Åtgärd |
|---|---|
| `Add-in not installed`, `registration incomplete` eller `DLL is missing` | Reparera eller installera om tillägget eller nya Teams |
| `Blocked by policy` | Ändra Outlooks tilläggspolicy i Intune eller GPO |

## Begränsningar

- Installerar inte tillägget om det saknas.
- Aktiverar tillägget även för användare som har stängt av det själva.
- Vid Stör ej kan notisen hamna direkt i meddelandecentret.
- Skripten är testade mot ett simulerat register, men inte på klient ännu. Notisen är inte testad i Windows.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.1.1 | 2026-12-22 | Notis bara när tillägget faktiskt var avstängt |
| 1.1.0 | 2026-12-22 | Notis som ber användaren starta om Outlook |
| 1.0.0 | 2026-12-22 | Första versionen |
