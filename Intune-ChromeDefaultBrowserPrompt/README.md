# Intune-ChromeDefaultBrowserPrompt v1.0.1

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

En remediation för Intune som hindrar **Google Chrome** från att kontrollera om den är standardwebbläsare och från att be om att bli det. Den sätter `DefaultBrowserSettingEnabled` = 0 (REG_DWORD) i `HKLM\SOFTWARE\Policies\Google\Chrome`. Övriga Chrome-policyer påverkas inte.

| Fil | Syfte |
|---|---|
| `Detect-ChromeDefaultBrowserPrompt.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = remediation behövs). Gör inga ändringar. |
| `Remediate-ChromeDefaultBrowserPrompt.ps1` | Sätter policyn |

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Chrome Default Browser Prompt` |
| Publisher | Er organisation |
| Detection script file | `Detect-ChromeDefaultBrowserPrompt.ps1` |
| Remediation script file | `Remediate-ChromeDefaultBrowserPrompt.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skriptet signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-ChromeDefaultBrowserPrompt.log`

## Verifiera

Starta om Chrome och öppna `chrome://policy`. `DefaultBrowserSettingEnabled` ska vara `false`.

## Begränsningar

- Byter inte standardwebbläsare. Använd [Intune-DefaultBrowserEdge](../Intune-DefaultBrowserEdge/) för det. Den sätter även det här värdet, så klienter som får den behöver inte den här.
- Att ta bort remediationen i Intune tar **inte** bort policyn. Radera registervärdet för att städa.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.1 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.0 | 2026-12-18 | Första versionen |
