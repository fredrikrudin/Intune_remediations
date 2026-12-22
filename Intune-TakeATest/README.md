# Intune-TakeATest v1.0.1

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

En remediation för Intune som sätter en delad Windows-klient i **Take a Test** i kioskläge. Efter utloggning syns ett testkonto på inloggningsskärmen. När man loggar in med det startar appen Take a Test i låst läge med det konfigurerade prov-URL:et, och inga andra appar kan köras.

Skripten sätter SecureAssessment-CSP:n lokalt via MDM WMI-bryggan (`root\cimv2\mdm\dmmap`, klassen `MDM_SecureAssessment`), på samma sätt som en OMA-URI-profil i Intune.

| Fil | Syfte |
|---|---|
| `Detect-TakeATest.ps1` | Detekteringsskript (exit 0 = compliant, exit 1 = remediation behövs) |
| `Remediate-TakeATest.ps1` | Sätter inställningarna och skapar vid behov ett lokalt testkonto |

## Vad som sätts

| CSP-nod | WMI-egenskap | Värde |
|---|---|---|
| `./Vendor/MSFT/SecureAssessment/LaunchURI` | `LaunchURI` | Prov-URL |
| `./Vendor/MSFT/SecureAssessment/TesterAccount` | `TesterAccount` | Testkonto |
| `./Vendor/MSFT/SecureAssessment/AllowScreenMonitoring` | `AllowScreenMonitoring` | Valfri |
| `./Vendor/MSFT/SecureAssessment/RequirePrinting` | `RequirePrinting` | Valfri |
| `./Vendor/MSFT/SecureAssessment/AllowTextSuggestions` | `AllowTextSuggestions` | Valfri |

## Konfiguration

Redigera regionen **Configuration** överst i skripten:

```powershell
$LaunchURI       = 'https://forms.office.com/your-test-url'
$TesterAccount   = 'TestAccount'   # Lokalt: 'TestAccount' | Entra: 'AzureAD\user@domain.com' | AD: 'DOMAIN\user'
$CreateLocalUser = $true           # Skapar lokalt konto om det saknas (bara lokala konton)

# Endast i Remediate-TakeATest.ps1. $null = lämna orört.
$AllowScreenMonitoring = $false
$RequirePrinting       = $false
$AllowTextSuggestions  = $false
$Remove                = $false    # $true = ta bort konfigurationen
```

**`$LaunchURI`, `$TesterAccount` och `$CreateLocalUser` måste vara identiska i båda skripten.** Annars flaggar detekteringen klienten varje gång. Höj versionen i båda skripten och i versionshistoriken nedan vid ändring.

Det lokala kontot skapas **utan lösenord** (som när kontot läggs upp via Inställningar) och läggs i gruppen Users.

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Take a Test` |
| Publisher | Er organisation |
| Detection script file | `Detect-TakeATest.ps1` |
| Remediation script file | `Remediate-TakeATest.ps1` |
| Run this script using the logged-on credentials | **No** (måste köras som SYSTEM) |
| Enforce script signature check | No (eller Yes om skriptet signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | **Enhetsgrupp** med provdatorerna, schema **Daily** eller **Hourly** |

Alternativ: `Remediate-TakeATest.ps1` kan läggas ut ensamt som **Platform script** med samma inställningar. Det körs då bara en gång per klient.

## Verifiera

1. Kör `Remediate-TakeATest.ps1` som SYSTEM på en testklient, till exempel med `psexec -s -i powershell`.
2. Kontrollera värdena:
   ```powershell
   Get-CimInstance -Namespace root\cimv2\mdm\dmmap -ClassName MDM_SecureAssessment |
       Select-Object LaunchURI, TesterAccount
   ```
3. Logga ut. Testkontot ska synas på inloggningsskärmen, och inloggning ska öppna Take a Test.

Logg: `C:\ProgramData\IntuneRemediations\Logs\Intune-TakeATest.log`

## Ta bort

1. Ta bort tilldelningen av remediationen så att den inte lägger tillbaka inställningen.
2. Sätt `$Remove = $true` i `Remediate-TakeATest.ps1` och lägg ut det som **Platform script**.
3. Ett lokalt konto som skriptet skapat tas **inte** bort. Ta bort det manuellt med `Remove-LocalUser TestAccount` vid behov.

## Begränsningar

- **Kombinera inte** med en OMA-URI- eller Education-profil (Secure assessment) för SecureAssessment på samma klienter. De skriver samma inställningar.
- **Shared PC mode:** se till att inställningarna för radering av konton inte tar bort det lokala testkontot.
- **Tomma lösenord:** om en säkerhetsbaslinje blockerar inloggning med tomt lösenord går det inte att logga in med det lokala kontot. Använd då ett Entra ID- eller domänkonto och sätt `$CreateLocalUser = $false`.
- **Entra ID-/domänkonto:** kontot måste få logga in på klienten. Conditional Access eller MFA kan blockera det.
- Skripten är inte testade på klient ännu.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.1 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
| 1.0.0 | 2026-12-03 | Första versionen |
