# Intune-DefaultBrowserEdge v1.0.1

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

En remediation för Intune som gör att http/https-länkar och .htm/.html-filer öppnas i **Microsoft Edge** i stället för Chrome. Windows tillämpar kopplingarna vid **varje inloggning**. Användaren kan byta webbläsare under sessionen, men Edge återställs vid nästa inloggning. PDF påverkas inte.

| Fil | Syfte |
|---|---|
| `Detect-DefaultBrowserEdge.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = remediation behövs). Gör inga ändringar. |
| `Remediate-DefaultBrowserEdge.ps1` | Skriver XML-filen och policyerna |
| `DefaultAssociations.xml` | Samma kopplingar, för Intune-policyn på Entra-anslutna klienter |

## Välj metod

| Klient | Använd |
|---|---|
| Hybrid- eller domänansluten | Remediation-skripten |
| Endast Entra-ansluten | Intune-policyn nedan |

Använd inte båda på samma klient. Intune-policyn har företräde.

## Vad som sätts

| Plats | Värde |
|---|---|
| `C:\Program Files\IntuneRemediations\DefaultApps\DefaultAssociations.xml` | Kopplingar till Edge |
| `HKLM\SOFTWARE\Policies\Microsoft\Windows\System` | `DefaultAssociationsConfiguration` = sökvägen till XML-filen |
| `HKLM\SOFTWARE\Policies\Microsoft\Edge` | `DefaultBrowserSettingEnabled` = 1 |
| `HKLM\SOFTWARE\Policies\Google\Chrome` | `DefaultBrowserSettingEnabled` = 0 (samma som [Intune-ChromeDefaultBrowserPrompt](../Intune-ChromeDefaultBrowserPrompt/)) |

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Default Browser Edge` |
| Publisher | Er organisation |
| Detection script file | `Detect-DefaultBrowserEdge.ps1` |
| Remediation script file | `Remediate-DefaultBrowserEdge.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skriptet signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-DefaultBrowserEdge.log`

## Intune-policy (endast Entra-anslutna)

Custom-profil för Windows 10 and later:

- OMA-URI: `./Device/Vendor/MSFT/Policy/Config/ApplicationDefaults/DefaultAssociationsConfiguration`
- Data type: String
- Value: `DefaultAssociations.xml` som Base64. Kör i mappen med filen, värdet hamnar i urklipp:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\DefaultAssociations.xml")) | Set-Clipboard
```

## Verifiera

1. Sätt Chrome som standard på en testklient och kör remediation.
2. Logga ut och in igen.
3. Kontrollera **Settings → Apps → Default apps** och öppna en länk från Outlook och Teams.

## Begränsningar

- Remediation stoppar med `FAILED` utan att ändra något om klienten inte är domänansluten, om Edge saknas eller om en annan fil/policy för standardappar redan är satt (till exempel via GPO). Lägg i så fall in Edge-raderna i den befintliga filen.
- Att ta bort remediationen i Intune tar **inte** bort inställningarna. Radera registervärdena och XML-filen ovan för att städa.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.1 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.0 | 2026-12-18 | Första versionen |
