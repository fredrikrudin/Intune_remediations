<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-01  WSUS Policy Cleanup
  Script    : Detect-WSUSPolicyLeftovers.ps1
  Type      : Detection
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  When the co-management "Windows Update policies" workload moves to Intune,
  legacy WSUS / GPO / ConfigMgr values often remain under
  HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate and silently block
  Windows Update for Business (WUfB).
  1. Reads the WindowsUpdate policy key and its AU subkey.
  2. Flags any value from the configurable "leftover" lists:
       - WSUS server pointers (WUServer, WUStatusServer, ...)
       - Dual-scan / internet-blocking values
       - Legacy GPO deferral / target-version values that conflict with WUfB rings
       - SetPolicyDrivenUpdateSourceFor* = 1 (update source forced to WSUS)
       - AU\UseWUServer = 1, AU\NoAutoUpdate = 1
  3. Exit 1 (issue) if anything is found, otherwise exit 0.
  Output: one line listing the values found (shown in the Intune report).
  NOTE: Assign only to devices whose WU workload has moved to Intune.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-WSUSPolicyLeftovers'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$WUKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
$AUKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'

# Values flagged if present at all
$WUValuesAny = @(
    'WUServer','WUStatusServer','UpdateServiceUrlAlternate',
    'DisableDualScan','DoNotConnectToWindowsUpdateInternetLocations',
    'DisableWindowsUpdateAccess','SetDisableUXWUAccess',
    'DeferFeatureUpdates','DeferFeatureUpdatesPeriodInDays',
    'DeferQualityUpdates','DeferQualityUpdatesPeriodInDays',
    'PauseFeatureUpdatesStartTime','PauseQualityUpdatesStartTime',
    'BranchReadinessLevel','TargetReleaseVersion','TargetReleaseVersionInfo','ProductVersion'
)
# Values flagged if = 1 (1 = WSUS is the update source)
$WUValuesOne = @(
    'SetPolicyDrivenUpdateSourceForFeatureUpdates','SetPolicyDrivenUpdateSourceForQualityUpdates',
    'SetPolicyDrivenUpdateSourceForDriverUpdates','SetPolicyDrivenUpdateSourceForOtherUpdates'
)
$AUValuesOne = @('UseWUServer','NoAutoUpdate')
# -----------------------------------------------------------------------------

$LogDir = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-WSUSPolicyLeftovers.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

function Get-WSUSLeftovers {
    $found = @()
    if (Test-Path $WUKey) {
        $p = Get-ItemProperty -Path $WUKey -ErrorAction SilentlyContinue
        foreach ($v in $WUValuesAny) { if ($null -ne $p.$v) { $found += "$v=$($p.$v)" } }
        foreach ($v in $WUValuesOne) { if ($p.$v -eq 1) { $found += "$v=1" } }
    }
    if (Test-Path $AUKey) {
        $p = Get-ItemProperty -Path $AUKey -ErrorAction SilentlyContinue
        foreach ($v in $AUValuesOne) { if ($p.$v -eq 1) { $found += "AU\$v=1" } }
    }
    return $found
}

try {
    $found = @(Get-WSUSLeftovers)
    if ($found.Count -gt 0) {
        $msg = "v$ScriptVersion | ISSUE | WSUS/GPO leftovers: " + ($found -join '; ')
        Write-Log $msg
        Write-Output $msg.Substring(0, [Math]::Min(2000, $msg.Length))
        exit 1
    }
    $msg = "v$ScriptVersion | OK | No WSUS/GPO leftovers found"
    Write-Log $msg; Write-Output $msg
    exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg
    exit 1
}
