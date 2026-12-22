# Intune-OracleJava v1.1.1

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

En remediation för Intune som hittar Oracle Java (JRE/JDK) på klienterna och kan avinstallera det. Detekteringsskriptet går att köra ensamt som ren inventering.

| Fil | Syfte |
|---|---|
| `Detect-OracleJava.ps1` | Detekteringsskript som körs på klienten |
| `Remediate-OracleJava.ps1` | Avinstallerar Oracle Java |
| `Get-OracleJavaReport.ps1` | Exporterar resultatet från Intune till CSV via Microsoft Graph |

## Vad som letas efter

1. **Registret (Uninstall).** Skriptet läser HKLM 64-bit, HKLM 32-bit (WOW6432Node) och inladdade användarhives. En post räknas som träff när `Publisher` innehåller *Oracle* och `DisplayName` ser ut som Java, till exempel *Java 8 Update 401*, *Java(TM) SE Development Kit 17* eller *Java SE Development Kit 8*. *Java Auto Updater* räknas inte.
2. **Disken.** Skriptet letar efter `java.exe` i `<JAVA_HOME>\bin\` där filens *CompanyName* är Oracle. Det läser också JDK/JRE-filen `release`, som ger version, arkitektur och byggtyp.
   - Standardläget söker i `Program Files\Java`, `Program Files\Oracle` och deras motsvarigheter under `Program Files (x86)`.
   - Om `$DeepScan = $true` sätts i skriptet söks hela Program Files (x64/x86) och mapparna i roten av C:\ också igenom. Det tar längre tid men hittar även JRE:er som följer med andra program.
   - `javapath`-stubbarna under Common Files hoppas över.

Träffar från registret och disken slås ihop när de har samma installationsmapp.

**Byggtyp (`Build`):**
- `commercial` betyder `BUILD_TYPE="commercial"` i release-filen, alltså Oracle JDK/JRE. Det är dessa installationer som är licensrelevanta.
- `openjdk?` betyder att Oracle står som implementor men att commercial-flaggan saknas. Det är troligen ett Oracle OpenJDK-bygge (GPL).
- `unknown` betyder att release-filen saknas, till exempel för en träff som bara finns i registret.

Andra OpenJDK-distributioner (Microsoft, Adoptium/Temurin, Corretto, Azul) räknas **inte**.

## Avinstallation (Remediate-OracleJava.ps1)

**Det här tas bort:**
- Alla Oracle Java-produkter som är registrerade i Uninstall (HKLM 64/32-bit). Oracle har installationsprogram bara för Oracle JDK/JRE. Oracle OpenJDK finns bara som zip. Därför är allt som är registrerat ett commercial-bygge.
  - MSI-produkter avinstalleras med `msiexec /x {ProductCode} /qn /norestart` och loggas i `Intune-OracleJava-msi-<GUID>.log`.
  - Andra produkter avinstalleras med `QuietUninstallString` om den finns. Annars loggas produkten som **MANUAL** och räknas som fel.
- *Java Auto Updater*, som Java 8 lämnar kvar. Om den här avinstallationen misslyckas räknas det inte som fel.
- Döda `...\Oracle\Java\javapath`-poster i maskinens PATH.
- *(Valfritt)* Oregistrerade mappar under `Program Files\Java` med `BUILD_TYPE="commercial"`.

**Det här tas inte bort:** Oracle OpenJDK, andra leverantörers Java, installationer som matchar ett undantag och per-användarinstallationer. Per-användarinstallationer loggas som MANUAL.

**Inställningar högst upp i skriptet:**

| Variabel | Standard | Beskrivning |
|---|---|---|
| `$ExcludeNamePattern` | `''` | Regex mot namnet. Matchande installationer behålls. |
| `$ExcludePathPattern` | `''` | Regex mot installationssökvägen. Matchande installationer behålls. |
| `$StopJavaProcesses` | `$true` | Stoppar java/javaw/javaws/jp2launcher som körs **från mappen som tas bort**. |
| `$RemoveAutoUpdater` | `$true` | Tar bort Java Auto Updater. |
| `$RemoveDiskOnlyCommercial` | `$false` | Raderar oregistrerade commercial-mappar under Program Files\Java. |
| `$MsiTimeoutMinutes` | `15` | Timeout per avinstallation. |

> **Viktigt:** Undantagen (`$ExcludeNamePattern` och `$ExcludePathPattern`) finns i **båda** skripten och måste vara likadana. Annars flaggar detekteringen en installation som remedieringen sparar, och klienten blir *Failed*.

Remedieringen avslutar med exit 0 när allt lyckades, även om en omstart krävs (3010). Den avslutar med exit 1 om något misslyckades eller kräver manuell åtgärd. Intune kör sedan detekteringen igen och visar *Fixed*, *Failed* eller *Recurred*.

Om `$RemoveDiskOnlyCommercial` är avstängt eller `$DeepScan` är påslaget kan detekteringen hitta Java som remedieringen inte tar bort, till exempel en JRE som följer med ett annat program. De klienterna hamnar som *Failed*. Det är avsiktligt, eftersom de behöver hanteras manuellt eller läggas till som undantag.

## Resultat

| Exit | Intune-status | Output |
|---|---|---|
| 0 | Without issues | `OK: No Oracle Java found` |
| 1 | With issues | `FOUND 2 \|\| Java 8 Update 401 (64-bit) \| 8.0.4010.7 (java 1.8.0_401) \| x64 \| commercial \| C:\Program Files\Java\jre-1.8 \|\| ...` |
| 1 | With issues | `ERROR: <meddelande>` |

Intune sparar högst 2048 tecken. Om outputen är längre kortas den och slutar med `...`.

Skriptet skriver också lokalt på klienten:
- `C:\ProgramData\IntuneRemediations\Logs\Intune-OracleJava.log`, som roteras vid 1 MB
- `C:\ProgramData\IntuneRemediations\Logs\Intune-OracleJava.json`, med det senaste resultatet i strukturerad form

## Skapa remediation i Intune

**Devices → Scripts and remediations → Remediations → Create**

| Inställning | Värde |
|---|---|
| Name | `Detect Oracle Java` (rapportskriptet använder namnet) |
| Publisher | Er organisation |
| Detection script file | `Detect-OracleJava.ps1` |
| Remediation script file | `Remediate-OracleJava.ps1` (eller tomt för ren inventering) |
| Run this script using the logged-on credentials | **No** (körs som SYSTEM) |
| Enforce script signature check | No (eller Yes om skriptet signeras) |
| Run script in 64-bit PowerShell | **Yes** |
| Assignment | Grupp med klienter, schema **Daily** |

## Rekommenderad utrullning

1. Börja med ren inventering, utan remediation-skript, mot alla klienter. Gå igenom rapporten.
2. Lägg in undantag för program som måste ha Oracle Java i båda skripten.
3. Aktivera `Remediate-OracleJava.ps1` mot en pilotgrupp och sedan stegvis mot fler.
4. Se till att program som behöver Java har en ersättning, till exempel Microsoft OpenJDK eller Temurin, som rullas ut **före** eller samtidigt med avinstallationen.

## Se resultatet

**I portalen:** Öppna remediationen och gå till **Device status**. Välj **Columns** och lägg till *Pre-remediation detection output*. Därifrån kan listan exporteras.

**Som CSV med en rad per installation:**

```powershell
Install-Module Microsoft.Graph.Authentication -Scope CurrentUser   # en gång
.\Get-OracleJavaReport.ps1 -RemediationName 'Detect Oracle Java'
.\Get-OracleJavaReport.ps1 -IncludeClean   # tar även med rena klienter och fel
```

Kontot behöver behörigheterna `DeviceManagementConfiguration.Read.All` och `DeviceManagementManagedDevices.Read.All`. CSV-filen använder `;` som avgränsare så att den öppnas direkt i svensk Excel.

## Begränsningar

- Fristående Java som bara packats upp (zip) hittas bara när den ligger inom sökvägarna. Använd `$DeepScan` för en bredare sökning.
- Per-användarinstallationer i registret syns bara för användare som är inloggade, eftersom deras hive då är laddad.
- Byggtypen är en indikation och ingen licensbedömning.

## Versionshistorik

| Version | Datum | Ändring |
|---|---|---|
| 1.0.0 | 2026-12-03 | Första versionen (bara detektering) |
| 1.1.0 | 2026-12-03 | Remediate-OracleJava.ps1 (avinstallation) och undantag i båda skripten |
| 1.1.1 | 2026-12-22 | Företagsnamnet borttaget: neutrala namn och sökvägar |
