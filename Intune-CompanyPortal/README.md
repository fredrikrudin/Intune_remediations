# Intune-CompanyPortal v1.0.1

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

En remediation för Intune som ser till att Intune Company Portal (`Microsoft.CompanyPortal`) finns på klienten. Den körs som SYSTEM och installerar **utan winget**, så att den även fungerar där winget är blockerat.

| Fil | Syfte |
|---|---|
| `Detect-CompanyPortal.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = remediation behövs). Gör inga ändringar. |
| `Remediate-CompanyPortal.ps1` | Installerar Company Portal med metod A, annars metod B |

## Vad som görs

**Metod A, offline-paket (förstahandsval).** Används om `$OfflineSource` är satt. Offline-paketet för Company Portal och dess beroenden installeras för alla användare med `Add-AppxProvisionedPackage`. Kräver varken winget eller åtkomst till Microsoft Store.

**Metod B, MDM WMI-bryggan (reserv).** Anropar `StoreInstallMethod` på `MDM_EnterpriseModernAppManagement_AppInstallation01_01` (EnterpriseModernAppManagement CSP), på samma sätt som en MDM-server startar en Store-installation. Kräver inte winget, men klienten måste nå Microsoft Stores tjänster. Appen kan hamna per användare i stället för provisioned.

## Konfiguration

| Variabel | Skript | Standard | Betydelse |
|---|---|---|---|
| `$OfflineSource` | Remediate | `''` | Mapp (lokal eller UNC) eller HTTPS-länk till en .zip för metod A. Tom = metod A hoppas över. |
| `$RequireProvisioned` | **Båda** (måste vara lika) | `$false` | `$true` = bara provisioned (alla användare) räknas som compliant. `$false` = installerad för minst en användare räcker. |
| `$StoreWaitMinutes` | Remediate | `10` | Hur länge metod B väntar på installationen. |

### Källa för offline-paketet

- **UNC**, t.ex. `\\filserver\Software$\CompanyPortal`. SYSTEM ansluter som datorkontot, så ge *Domain Computers* läsrätt. Kräver kontakt med filservern.
- **HTTPS-länk till .zip**, t.ex. Azure Blob med en SAS-URL med bara läsrätt. Fungerar även på klienter som bara är Entra-anslutna. Länken skrivs inte till loggen.

Mappen eller zip-filen ska innehålla `Microsoft.CompanyPortal_*.appxbundle`/`.msixbundle`, beroendepaketen (`Microsoft.UI.Xaml`, `Microsoft.VCLibs`, `Microsoft.NET.Native.*`) för x64 (och arm64 vid behov), och gärna licensfilen (`.xml`). Utan licensfil används `-SkipLicense`.

Hämta paketet en gång på en dator där winget är tillåtet, med ett konto som har admin-rättigheter i Intune:

```powershell
winget download --id 9WZDNCRFJ3PZ --source msstore --download-directory C:\Temp\CompanyPortal
```

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Install Company Portal` |
| Publisher | Er organisation |
| Detection script file | `Detect-CompanyPortal.ps1` |
| Remediation script file | `Remediate-CompanyPortal.ps1` |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skriptet signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-CompanyPortal.log`

## Begränsningar

- Apptypen *Microsoft Store app (new)* i Intune använder winget i bakgrunden och kan därför stoppas av samma blockering. Använd hellre offline-paketet som en **Win32-app** som huvudsaklig distribution, med den här remediationen som skyddsnät.
- Metod B bygger på samma teknik som Oliver Kieselbach beskrivit. Andra har rapporterat att den ibland kräver inloggning eller bara installerar i en användares profil. Därför är `$RequireProvisioned` som standard `$false`.
- Om nätverket blockerar Microsoft Store fungerar bara metod A.
- Offline-paketet måste uppdateras ibland. Därefter uppdaterar Company Portal sig själv via Store, om Store-uppdateringar är tillåtna.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.1 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.0 | 2026-12-17 | Första versionen |
