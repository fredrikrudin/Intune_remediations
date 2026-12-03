# Intune Remediations

Collection of Microsoft Intune Remediations (detection + remediation scripts) built while moving Swedavia clients from ConfigMgr co-management to full Intune management.

Each remediation lives in its own folder with its scripts and a README describing settings, deployment and versions. All scripts are marked **Property of Swedavia** and carry a version number in the script header and in the folder README.

## Remediations

| Folder | Version | Purpose | Detection | Remediation |
|---|---|---|---|---|
| [Intune-OracleJava](Intune-OracleJava/) | 1.1.0 | Find and uninstall Oracle Java (JRE/JDK) | Inventories Oracle Java from the registry and disk, classifies commercial vs OpenJDK builds, and reports through *Pre-remediation detection output*. | Silently uninstalls registered Oracle Java and Java Auto Updater, with exclusions for approved installs. Includes a Graph CSV report script. |
| [Intune-BrowserFavorites](Intune-BrowserFavorites/) | 1.0.0 | Default favorites in Edge and Chrome | Checks that the Edge `ManagedFavorites` and Chrome `ManagedBookmarks` policies match the configured list (and that the favorites bar is on). | Writes both policies to HKLM as a locked "Swedavia" folder on the favorites bar. *Favorites list is still placeholder links.* |
| [Intune-StaleProfiles](Intune-StaleProfiles/) | 1.0.0 | Clean stale profiles and leftover files on shared PCs | Flags profiles (AD and Entra ID) unused for 30+ days based on the ProfileList load/unload times, plus `.bak`/orphaned ProfileList entries, orphaned and TEMP folders in `C:\Users`, and old files in `C:\Windows\Temp`. | Deletes them via `Win32_UserProfile` with a robocopy fallback. Skips loaded profiles and exclusions, caps deletions per run. *Ships with `$DryRun = $true` - pilot first.* |
| [Intune-TakeATest](Intune-TakeATest/) | 1.0.0 | Put shared devices in Windows *Take a Test* kiosk mode | Checks through the MDM WMI bridge (`MDM_SecureAssessment`) that `LaunchURI` and `TesterAccount` match the configured test URL and account, and that the local test account exists. | Sets the SecureAssessment CSP locally and creates a password-less local test account if needed. Has a `$Remove` switch to clear the configuration. |
| [Intune-NewOutlook](Intune-NewOutlook/) | 1.0.0 | Remove the new Outlook for Windows app | Flags `Microsoft.OutlookForWindows` if installed for any user, provisioned, or if the `UScheduler_Oobe\OutlookUpdate` key that lets Windows Update reinstall it exists. | Removes the app for all users, removes the provisioned package and deletes the `OutlookUpdate` key. The "Try the new Outlook" toggle is hidden separately through Settings Catalog. |

## Folder layout

```
<Remediation-Name>/
  Detect-<Name>.ps1       Detection script   (exit 0 = compliant, exit 1 = needs remediation)
  Remediate-<Name>.ps1    Remediation script (optional, omit for inventory-only)
  README.md               Description, Intune settings, changelog
  *.ps1                   Optional helper scripts (reporting etc.)
```

## Common conventions

- Run as **SYSTEM** in **64-bit PowerShell** unless the folder README says otherwise.
- Local logs are written to `C:\ProgramData\Swedavia\Logs\<Remediation-Name>.log`.
- Output to Intune is kept under 2048 characters (the Intune limit).
- Scripts are plain ASCII with CRLF line endings (enforced through `.gitattributes`).

## Adding a remediation

1. Create a new folder `Intune-<Name>` with the layout above.
2. Put the version and changelog in the script headers and the folder README.
3. Add a row to the table in this README.
