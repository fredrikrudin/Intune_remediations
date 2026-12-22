# Intune Remediations

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

Collection of Microsoft Intune Remediations (detection + remediation scripts) built while moving Swedavia clients from ConfigMgr co-management to full Intune management.

Each remediation lives in its own folder with its scripts and a README (in Swedish) describing what it does, configuration, Intune settings, limitations and version history. All scripts are marked **Free to use - no guarantees given** and carry a version number in the script header and in the folder README.

## Remediations

| Folder | Version | Purpose | Detection | Remediation |
|---|---|---|---|---|
| [Intune-OracleJava](Intune-OracleJava/) | 1.1.0 | Find and uninstall Oracle Java (JRE/JDK) | Inventories Oracle Java from the registry and disk, classifies commercial vs OpenJDK builds, and reports through *Pre-remediation detection output*. | Silently uninstalls registered Oracle Java and Java Auto Updater, with exclusions for approved installs. Includes a Graph CSV report script (`Get-OracleJavaReport.ps1`). |
| [Intune-BrowserFavorites](Intune-BrowserFavorites/) | 1.0.0 | Default favorites in Edge and Chrome | Checks that the Edge `ManagedFavorites` and Chrome `ManagedBookmarks` policies match the configured list (and that the favorites bar is on). | Writes both policies to HKLM as a locked "Swedavia" folder on the favorites bar. |
| [Intune-StaleProfiles](Intune-StaleProfiles/) | 1.0.0 | Clean stale profiles and leftover files on shared PCs | Flags profiles (AD and Entra ID) unused for 30+ days based on the ProfileList load/unload times, plus `.bak`/orphaned ProfileList entries, orphaned and TEMP folders in `C:\Users`, and old files in `C:\Windows\Temp`. | Deletes them via `Win32_UserProfile` with a robocopy fallback. Skips loaded profiles and exclusions, caps deletions per run. |
| [Intune-TakeATest](Intune-TakeATest/) | 1.0.0 | Put shared devices in Windows *Take a Test* kiosk mode | Checks through the MDM WMI bridge (`MDM_SecureAssessment`) that `LaunchURI` and `TesterAccount` match the configured test URL and account, and that the local test account exists. | Sets the SecureAssessment CSP locally and creates a password-less local test account if needed. Has a `$Remove` switch to clear the configuration. |
| [Intune-NewOutlook](Intune-NewOutlook/) | 1.0.0 | Remove the new Outlook for Windows app | Flags `Microsoft.OutlookForWindows` if installed for any user, provisioned, or if the `UScheduler_Oobe\OutlookUpdate` key that lets Windows Update reinstall it exists. | Removes the app for all users, removes the provisioned package and deletes the `OutlookUpdate` key. |
| [Intune-M365Companions](Intune-M365Companions/) | 1.0.0 | Remove the Microsoft 365 Companion apps (People, Files, Calendar) | Flags `Microsoft.M365Companions` if installed for any user or provisioned. | Removes the app for all users and removes the provisioned package. |
| [Intune-CompanyPortal](Intune-CompanyPortal/) | 1.0.0 | Install the Intune Company Portal without winget | Checks that `Microsoft.CompanyPortal` is provisioned, or installed for at least one user (`$RequireProvisioned`). | Provisions an offline package from a share or HTTPS .zip (`Add-AppxProvisionedPackage`), with a Store install through the MDM WMI bridge (`StoreInstallMethod`) as fallback. |
| [Intune-ChromeUpdate](Intune-ChromeUpdate/) | 1.1.0 | Keep Google Chrome on the latest Stable version | Compares the machine-wide `chrome.exe` (and a staged `new_chrome.exe`) with the latest Stable version from Google's VersionHistory API. Compliant if Chrome isn't installed or the API can't be reached. | Installs Google's signature-checked 64-bit Enterprise MSI silently without closing Chrome, and shows a "restart Chrome" toast to logged-on users when the update waits for a browser restart. |
| [Intune-FirefoxEsrUpdate](Intune-FirefoxEsrUpdate/) | 1.0.0 | Keep Mozilla Firefox ESR on the latest ESR version | Compares the machine-wide Firefox ESR with the latest version on its ESR branch from Mozilla's product-details API (or the newest ESR if the branch is no longer supported, or always with `$AllowMajorUpgrade`). Compliant if Firefox ESR isn't installed or the API can't be reached. | Installs Mozilla's signature-checked ESR MSI (same language and architecture, keeps the `distribution` folder). If Firefox is running, defers and shows a "close Firefox" toast at most once a day. |
| [Intune-DefaultBrowserEdge](Intune-DefaultBrowserEdge/) | 1.0.0 | Open web links in Edge instead of Chrome | Checks the default associations XML and policy, and the Edge and Chrome `DefaultBrowserSettingEnabled` policies. | Writes the XML and the policies. Windows applies them at every sign-in. Stops if another associations file or policy is already set. |
| [Intune-ChromeDefaultBrowserPrompt](Intune-ChromeDefaultBrowserPrompt/) | 1.0.0 | Stop Chrome asking to be default browser | Checks that the Chrome policy `DefaultBrowserSettingEnabled` is 0. | Sets the policy in HKLM. |
| [Intune-TeamsOutlookAddin](Intune-TeamsOutlookAddin/) | 1.1.0 | Enable the Teams Meeting add-in in classic Outlook | Checks `LoadBehavior`, `DoNotDisableAddinList` and Outlook's disabled/crashed add-in lists for the logged-on user. Also reports if the add-in is missing or blocked by policy. | Enables the add-in, stops Outlook from disabling it again, and shows a "restart Outlook" toast if Outlook is running. |

## Before rollout

Pilot each remediation on a small group first. Some also need action before or alongside rollout:

| Remediation | Needs |
|---|---|
| Intune-OracleJava | Start inventory-only (no remediation script). Add exclusions for apps that need Oracle Java, identical in both scripts. Roll out a replacement JDK first. |
| Intune-BrowserFavorites | Replace the placeholder favorites list with the real one. Don't combine with the Settings Catalog *Configure favorites* / *Managed Bookmarks* policies. |
| Intune-StaleProfiles | Ships with `$DryRun = $true`. Review the log, then set `$DryRun = $false`. Don't combine with the *Delete user profiles older than* policy. |
| Intune-TakeATest | Set the real test URL and account. Check that baselines allow blank-password sign-in, or use an Entra ID/domain account. |
| Intune-NewOutlook | Hide the "Try the new Outlook" toggle through Settings Catalog (it's per user). |
| Intune-M365Companions | Turn off automatic installation of the companion apps in the Microsoft 365 Apps admin center, or they will keep coming back. |
| Intune-CompanyPortal | Set `$OfflineSource` to a share or HTTPS .zip with the offline package (fetched with `winget download` on an admin machine). Keep `$RequireProvisioned` identical in both scripts. |
| Intune-ChromeUpdate | Allow `versionhistory.googleapis.com` and `dl.google.com` for SYSTEM through the proxy. Check that no ConfigMgr deployment or Chrome update policy pins an older version. |
| Intune-FirefoxEsrUpdate | Allow `product-details.mozilla.org` and `archive.mozilla.org` for SYSTEM through the proxy. Decide on `$AllowMajorUpgrade` (identical in both scripts). Use an Hourly schedule so deferred updates install once Firefox is closed. |
| Intune-DefaultBrowserEdge | Hybrid/domain-joined devices only; use the Intune policy in the folder README for Entra-joined devices. Check that no GPO already sets a default associations file. |
| Intune-ChromeDefaultBrowserPrompt | Not needed on devices that get Intune-DefaultBrowserEdge. Don't set the same Chrome policy to another value through GPO or Settings Catalog. |
| Intune-TeamsOutlookAddin | Run with the logged-on credentials = **Yes**. Does not install the add-in if it is missing. Check that no Outlook add-in policy blocks it. |

## Folder layout

```
<Remediation-Name>/
  Detect-<Name>.ps1       Detection script   (exit 0 = compliant, exit 1 = needs remediation)
  Remediate-<Name>.ps1    Remediation script (optional, omit for inventory-only)
  README.md               Description, Intune settings, limitations, changelog
  *.ps1                   Optional helper scripts (reporting etc.)
```

## Common conventions

- Run as **SYSTEM** in **64-bit PowerShell** (*Run this script using the logged-on credentials* = No, *Run script in 64-bit PowerShell* = Yes) unless the folder README says otherwise.
- Remediation name in Intune: `Swedavia - <Description>`, publisher `Swedavia`.
- Local logs are written to `C:\ProgramData\Swedavia\Logs\<Remediation-Name>.log` and rotated by size.
- Output to Intune is kept under 2048 characters (the Intune limit), with `COMPLIANT` / `NOT COMPLIANT` / `OK` / `FAILED` prefixes.
- Any configuration shared by the detection and remediation scripts must be identical in both, otherwise devices end up as *Failed* or are flagged on every run.
- Scripts are plain ASCII with CRLF line endings (enforced through `.gitattributes`).

## Adding a remediation

1. Create a new folder `Intune-<Name>` with the layout above.
2. Put the version and changelog in the script headers and the folder README.
3. Add a row to the *Remediations* table and the *Before rollout* table in this README.
