<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-01  WSUS Policy Cleanup
  Script    : Remediate-WSUSPolicyLeftovers.ps1
  Type      : Remediation
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  1. Re-evaluates the same leftover list as the detection script.
  2. Exports the current WindowsUpdate policy key to a .reg backup in
     ProgramData\IntuneRemediations\Backup (rollback option).
  3. Removes every flagged value (only the flagged values, not whole keys).
  4. Restarts the Windows Update service (wuauserv) and triggers a new scan
     via UsoClient so the device picks up WUfB policy from Intune.
  5. Re-checks; exit 0 if clean, exit 1 if values remain or came back.
  NOTE: If a domain GPO still sets these values they WILL return at the next
  GP refresh. Fix the GPO at the source; this script reports "recurred".
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Remediate-WSUSPolicyLeftovers'
$ScriptVersion = '1.0.2'

# ---- Configuration (keep in sync with detection) ----------------------------
$WUKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
$AUKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
$WUValuesAny = @(
    'WUServer','WUStatusServer','UpdateServiceUrlAlternate',
    'DisableDualScan','DoNotConnectToWindowsUpdateInternetLocations',
    'DisableWindowsUpdateAccess','SetDisableUXWUAccess',
    'DeferFeatureUpdates','DeferFeatureUpdatesPeriodInDays',
    'DeferQualityUpdates','DeferQualityUpdatesPeriodInDays',
    'PauseFeatureUpdatesStartTime','PauseQualityUpdatesStartTime',
    'BranchReadinessLevel','TargetReleaseVersion','TargetReleaseVersionInfo','ProductVersion'
)
$WUValuesOne = @(
    'SetPolicyDrivenUpdateSourceForFeatureUpdates','SetPolicyDrivenUpdateSourceForQualityUpdates',
    'SetPolicyDrivenUpdateSourceForDriverUpdates','SetPolicyDrivenUpdateSourceForOtherUpdates'
)
$AUValuesOne = @('UseWUServer','NoAutoUpdate')
$BackupDir   = Join-Path $env:ProgramData 'IntuneRemediations\Backup'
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
    # Returns objects: Key, Name
    $found = @()
    if (Test-Path $WUKey) {
        $p = Get-ItemProperty -Path $WUKey -ErrorAction SilentlyContinue
        foreach ($v in $WUValuesAny) { if ($null -ne $p.$v) { $found += [pscustomobject]@{ Key = $WUKey; Name = $v } } }
        foreach ($v in $WUValuesOne) { if ($p.$v -eq 1)    { $found += [pscustomobject]@{ Key = $WUKey; Name = $v } } }
    }
    if (Test-Path $AUKey) {
        $p = Get-ItemProperty -Path $AUKey -ErrorAction SilentlyContinue
        foreach ($v in $AUValuesOne) { if ($p.$v -eq 1) { $found += [pscustomobject]@{ Key = $AUKey; Name = $v } } }
    }
    return $found
}

try {
    $found = @(Get-WSUSLeftovers)
    if ($found.Count -eq 0) {
        Write-Output "v$ScriptVersion | OK | Nothing to remediate"; exit 0
    }

    # Backup
    try {
        if (-not (Test-Path $BackupDir)) { New-Item -Path $BackupDir -ItemType Directory -Force | Out-Null }
        $bak = Join-Path $BackupDir ('WindowsUpdatePolicy_{0}.reg' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
        & reg.exe export 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' $bak /y | Out-Null
        Write-Log "Backup written to $bak"
    } catch { Write-Log "Backup failed: $($_.Exception.Message)" }

    foreach ($item in $found) {
        try {
            Remove-ItemProperty -Path $item.Key -Name $item.Name -Force -ErrorAction Stop
            Write-Log "Removed $($item.Key)\$($item.Name)"
        } catch { Write-Log "Failed to remove $($item.Name): $($_.Exception.Message)" }
    }

    # Restart Windows Update and trigger scan
    try { Restart-Service -Name wuauserv -Force -ErrorAction Stop; Write-Log 'wuauserv restarted' }
    catch { Write-Log "wuauserv restart failed: $($_.Exception.Message)" }
    $uso = Join-Path $env:SystemRoot 'System32\UsoClient.exe'
    if (Test-Path $uso) { Start-Process -FilePath $uso -ArgumentList 'StartScan' -WindowStyle Hidden; Write-Log 'UsoClient StartScan triggered' }

    $remaining = @(Get-WSUSLeftovers)
    if ($remaining.Count -gt 0) {
        $msg = "v$ScriptVersion | FAILED | Still present: " + (($remaining | ForEach-Object { $_.Name }) -join '; ')
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | REMEDIATED | Removed: " + (($found | ForEach-Object { $_.Name }) -join '; ')
    Write-Log $msg; Write-Output $msg.Substring(0, [Math]::Min(2000, $msg.Length))
    exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
