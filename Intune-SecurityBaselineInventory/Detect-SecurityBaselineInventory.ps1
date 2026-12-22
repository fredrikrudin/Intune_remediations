<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-13  Security Baseline Inventory  (DETECTION ONLY)
  Script    : Detect-SecurityBaselineInventory.ps1
  Type      : Detection (no remediation script - inventory/report only)
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  Collects data that Intune does not inventory natively. The data appears in
  the "Pre-remediation detection output" column, which you can export to CSV.
  1. TPM: present, spec version (Win32_Tpm.SpecVersion), ready.
  2. Secure Boot: Confirm-SecureBootUEFI (On / Off / Unsupported = legacy
     BIOS).
  3. Secure Boot 2023 certificate: checks whether "Windows UEFI CA 2023" is
     in the UEFI db. The 2011 Microsoft Secure Boot CAs started expiring in
     June 2026, so devices without the 2023 CA need the certificate update.
  4. VBS state (Win32_DeviceGuard), BIOS version and release date,
     manufacturer and model, and OS build + UBR.
  5. Flags an issue (exit 1, so devices are easy to filter "with issues") if:
       - TPM missing or spec < 2.0
       - Secure Boot not On
       - Windows UEFI CA 2023 not in db   (when $CheckCA2023 = $true)
       - BIOS older than $MaxBiosAgeDays  (when > 0)
  Otherwise exit 0. Output stays under the 2048-character limit.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-SecurityBaselineInventory'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$CheckCA2023    = $true
$MaxBiosAgeDays = 730   # 0 = do not flag BIOS age
# -----------------------------------------------------------------------------

$LogDir = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-SecurityBaselineInventory.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

try {
    $issues = @(); $info = [ordered]@{}

    # 1. TPM
    try {
        $tpm = Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftTpm' -ClassName Win32_Tpm -ErrorAction Stop
        if ($tpm) {
            $spec = ($tpm.SpecVersion -split ',')[0].Trim()
            $info.TPM = "$spec Ready=$($tpm.IsEnabled_InitialValue -and $tpm.IsActivated_InitialValue)"
            if ([version]$spec -lt [version]'2.0') { $issues += "TPM $spec" }
        } else { $info.TPM = 'None'; $issues += 'No TPM' }
    } catch { $info.TPM = 'Unknown'; $issues += 'TPM query failed' }

    # 2. Secure Boot
    $sb = 'Unknown'
    try { $sb = if (Confirm-SecureBootUEFI -ErrorAction Stop) { 'On' } else { 'Off' } }
    catch { $sb = 'Unsupported' }
    $info.SecureBoot = $sb
    if ($sb -ne 'On') { $issues += "SecureBoot $sb" }

    # 3. Windows UEFI CA 2023 in db
    if ($CheckCA2023 -and $sb -ne 'Unsupported') {
        try {
            $db = Get-SecureBootUEFI -Name db -ErrorAction Stop
            $has2023 = [Text.Encoding]::ASCII.GetString($db.Bytes) -match 'Windows UEFI CA 2023'
            $info.CA2023 = $has2023
            if (-not $has2023) { $issues += 'UEFI CA 2023 missing' }
        } catch { $info.CA2023 = 'Unknown' }
    }

    # 4. VBS, BIOS, model, OS
    try {
        $dg = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard -ErrorAction Stop
        $info.VBS = switch ([int]$dg.VirtualizationBasedSecurityStatus) { 0 {'Off'} 1 {'Enabled'} 2 {'Running'} default {'Unknown'} }
    } catch { $info.VBS = 'Unknown' }

    $bios = Get-CimInstance Win32_BIOS
    $biosDate = $bios.ReleaseDate
    $info.BIOS = "$($bios.SMBIOSBIOSVersion) ($(if ($biosDate) { $biosDate.ToString('yyyy-MM-dd') } else { '?' }))"
    if ($MaxBiosAgeDays -gt 0 -and $biosDate -and ((Get-Date) - $biosDate).TotalDays -gt $MaxBiosAgeDays) { $issues += 'BIOS outdated' }

    $cs = Get-CimInstance Win32_ComputerSystem
    $info.Model = "$($cs.Manufacturer) $($cs.Model)".Trim()

    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $info.OS = "$($cv.DisplayVersion) $($cv.CurrentBuild).$($cv.UBR)"

    $line = ($info.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' | '
    if ($issues.Count -gt 0) {
        $msg = "v$ScriptVersion | ISSUE | " + ($issues -join '; ') + " | $line"
        Write-Log $msg; Write-Output $msg.Substring(0, [Math]::Min(2000, $msg.Length)); exit 1
    }
    $msg = "v$ScriptVersion | OK | $line"
    Write-Log $msg; Write-Output $msg.Substring(0, [Math]::Min(2000, $msg.Length)); exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
