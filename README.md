# Intune Remediations

**Free to use - no guarantees given**  
Source: https://github.com/fredrikrudin/Intune_remediations

Collection of Microsoft Intune Remediations (detection + remediation scripts) built while moving Swedavia clients from ConfigMgr co-management to full Intune management.

Each remediation lives in its own folder with its scripts and a README describing settings, deployment and versions. All scripts are marked **Free to use - no guarantees given** and carry a version number in the script header, in every line of Intune output and in the folder README.

> **Licensing:** Remediations requires Windows Enterprise E3/E5 (incl. Microsoft 365 E3/E5), Education A3/A5 or Windows VDA per user.

## Remediations

### Co-management transition

Remediations that keep devices healthy while workloads move from ConfigMgr to Intune. The **Workload** column shows which co-management slider each one supports.

| Folder | Version | Workload | Purpose | Detection | Remediation | Run as |
|---|---|---|---|---|---|---|
| [Intune-WSUSPolicyLeftovers](Intune-WSUSPolicyLeftovers/) | 1.0.1 | Windows Update policies | Remove WSUS/GPO leftovers that block Windows Update for Business | Flags `WUServer`, `UseWUServer`, `DisableDualScan`, legacy deferral/target-version values and `SetPolicyDrivenUpdateSourceFor*` = 1 under the WindowsUpdate policy key. | Backs up the key to `.reg`, removes only the flagged values, restarts wuauserv and triggers a scan. | System |
| [Intune-MDMEnrollmentHealth](Intune-MDMEnrollmentHealth/) | 1.0.1 | All | Intune MDM channel health | Enrollment state, EnterpriseMgmt tasks, MDM certificate expiry, age of last OMA-DM sync, dmwappushservice. | Re-enables dmwappushservice and forces an MDM sync. Broken enrollment is reported as MANUAL ACTION, never auto re-enrolled. | System |
| [Intune-HybridJoinPRT](Intune-HybridJoinPRT/) | 1.0.1 | All | Entra hybrid join and PRT status | Parses `dsregcmd /status`: AzureAdJoined, DomainJoined, AzureAdPrt, DeviceAuthStatus. | *None, report only.* | **User** |
| [Intune-ConfigMgrClientHealth](Intune-ConfigMgrClientHealth/) | 1.0.1 | Non-moved workloads | ConfigMgr client health while co-managed | CcmExec service, WMI `root\ccm`, machine policy age. | Starts CcmExec, runs `ccmrepair.exe` if WMI is broken, triggers a machine policy cycle. | System |
| [Intune-DefenderHealth](Intune-DefenderHealth/) | 1.0.1 | Endpoint Protection | Defender AV health and SCEP leftovers | Running mode, AV/RTP state, signature age, Tamper Protection, SCEP still installed. | Updates signatures (falls back to MMPC), re-enables RTP and uninstalls SCEP. | System |
| [Intune-BitLockerEntraEscrow](Intune-BitLockerEntraEscrow/) | 1.0.1 | Endpoint Protection (MBAM) | BitLocker recovery keys in Entra ID | Each recovery password protector on OS/data volumes must be escrowed (Swedavia marker or event 845). | Adds a recovery password if missing and runs `BackupToAAD-BitLockerKeyProtector`. Never rotates or logs keys. | System |
| [Intune-OfficeC2RUpdateHealth](Intune-OfficeC2RUpdateHealth/) | 1.0.1 | Office Click-to-Run apps | Hand Microsoft 365 Apps updates over to Intune/CDN | `OfficeMgmtCOM` = 1, ClickToRunSvc state, optional update channel check. | Removes `OfficeMgmtCOM`, starts the service, sets the channel (when no policy conflicts) and triggers an update check. | System |
| [Intune-StaleGroupPolicy](Intune-StaleGroupPolicy/) | 1.0.1 | All (hybrid) | Devices that have not refreshed computer GPO | Last computer GP processing time older than 7 days. | Checks DC reachability, then runs `gpupdate /target:computer /force`. | System |

### Device health

| Folder | Version | Purpose | Detection | Remediation | Run as |
|---|---|---|---|---|---|
| [Intune-RebootRequired](Intune-RebootRequired/) | 1.0.1 | Remind users to restart | Uptime > 7 days, or a pending CBS/WU reboot. | Shows a "reminder" toast from Swedavia IT. Never restarts the device. | **User** |
| [Intune-LowDiskSpace](Intune-LowDiskSpace/) | 1.0.1 | Free space on the system drive | < 10 GB or < 10 % free. | Cleans temp files, the WU download cache, the DO cache, WER reports and the ConfigMgr cache. User data is never touched. | System |
| [Intune-TimeSyncHealth](Intune-TimeSyncHealth/) | 1.0.1 | Clock skew (Kerberos, Entra tokens) | Measures the real offset against a DC or `time.windows.com` with `w32tm /stripchart` (works with any locale). | Re-enables W32Time, sets the sync source and forces a resync. | System |
| [Intune-OracleJava](Intune-OracleJava/) | 1.1.0 | Find and uninstall Oracle Java (JRE/JDK) | Inventories Oracle Java from the registry and disk, classifies commercial vs OpenJDK builds, and reports through *Pre-remediation detection output*. | Silently uninstalls registered Oracle Java and Java Auto Updater, with exclusions for approved installs. Includes a Graph CSV report script. | System |
| [Intune-BrowserFavorites](Intune-BrowserFavorites/) | 1.0.0 | Default favorites in Edge and Chrome | Checks that the Edge `ManagedFavorites` and Chrome `ManagedBookmarks` policies match the configured list (and that the favorites bar is on). | Writes both policies to HKLM as a locked "Swedavia" folder on the favorites bar. *Favorites list is still placeholder links.* | System |

### Security reporting (detection only)

| Folder | Version | Purpose | Detection | Run as |
|---|---|---|---|---|
| [Intune-WindowsLAPSHealth](Intune-WindowsLAPSHealth/) | 1.0.1 | Windows LAPS policy and rotation | LAPS policy applied (CSP/GPO), a successful backup event within the password age (10029 = Entra ID, 10018 = AD), legacy AdmPwd CSE still installed. | System |
| [Intune-SecurityBaselineInventory](Intune-SecurityBaselineInventory/) | 1.0.1 | Hardware security inventory | TPM version, Secure Boot, **Windows UEFI CA 2023** in the UEFI db (the 2011 CAs started expiring in June 2026), VBS, BIOS age, model, OS build. | System |

## Recommended rollout for the co-management transition

1. **Before moving any workload:** deploy `Intune-HybridJoinPRT`, `Intune-MDMEnrollmentHealth` and `Intune-ConfigMgrClientHealth` to find devices that will have problems.
2. **Per workload:** enable the matching remediation (see the *Workload* column) for the same device collection/group as the co-management pilot.
3. **Every remediation:** run the detection script alone against a pilot group for about a week, then add the remediation script.
4. **Service desk:** use *Device → Run remediation* (on-demand) for single-device fixes.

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
- Local logs are written to:
  - `C:\ProgramData\Swedavia\Logs\<Remediation-Name>.log` for scripts that run as SYSTEM.
  - `%TEMP%\Swedavia\Logs\<Remediation-Name>.log` for scripts that run as the user.
  - Logs roll over at 1 MB.
- Output to Intune is kept under 2048 characters (the Intune limit). Newer scripts use the format `v<version> | <STATUS> | <details>`, where STATUS is one of `OK`, `ISSUE`, `REMEDIATED`, `FAILED`, `MANUAL ACTION` or `ERROR`.
- Settings live in the **Configuration** region at the top of each script. Keep shared values identical in the detection and remediation scripts.
- State written by scripts goes under `HKLM\SOFTWARE\Swedavia\IntuneRemediations\` (markers) and `C:\ProgramData\Swedavia\IntuneRemediations\Backup\` (registry backups).
- Scripts are plain ASCII with CRLF line endings (enforced through `.gitattributes`).
- Versioning is **MAJOR.MINOR.PATCH** per remediation:
  - MAJOR: changed detection criteria or remediation behaviour.
  - MINOR: a new check or option.
  - PATCH: a fix or text change.

## Adding a remediation

1. Create a new folder `Intune-<Name>` with the layout above.
2. Put the version and changelog in the script headers and the folder README.
3. Add a row to the matching table in this README.
