<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-06  BitLocker Recovery Key Escrow to Entra ID
  Script    : Remediate-BitLockerEntraEscrow.ps1
  Type      : Remediation
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  1. Pre-check: the device must be Entra joined or hybrid joined
     (dsregcmd: AzureAdJoined = YES), otherwise BackupToAAD cannot work.
     Reports MANUAL ACTION if not.
  2. For each in-scope encrypted volume (same scope as the detection):
       a) If there is no RecoveryPassword protector, adds one with
          Add-BitLockerKeyProtector -RecoveryPasswordProtector. The output is
          discarded so the password is never logged.
       b) For each RecoveryPassword protector not already marked as escrowed,
          runs BackupToAAD-BitLockerKeyProtector. On success, writes the marker
          HKLM\SOFTWARE\IntuneRemediations\BitLockerEscrow\<Id> =
          timestamp.
  3. Exit 0 if every protector was escrowed, otherwise exit 1 and list the
     failed volumes.
  Existing protectors are never removed or rotated.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Remediate-BitLockerEntraEscrow'
$ScriptVersion = '1.0.2'

# ---- Configuration (keep in sync with detection) ----------------------------
$IncludeDataVolumes = $true
$MarkerKey          = 'HKLM:\SOFTWARE\IntuneRemediations\BitLockerEscrow'
# -----------------------------------------------------------------------------

$LogDir = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-BitLockerEntraEscrow.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

try {
    # 1. Join state
    $ds = & "$env:SystemRoot\System32\dsregcmd.exe" /status 2>&1
    if (-not ($ds | Select-String -Pattern '^\s*AzureAdJoined\s*:\s*YES')) {
        $msg = "v$ScriptVersion | MANUAL ACTION | Device not Entra/hybrid joined - cannot escrow"
        Write-Log $msg; Write-Output $msg; exit 1
    }

    if (-not (Test-Path $MarkerKey)) { New-Item -Path $MarkerKey -Force | Out-Null }

    $getVols = {
        Get-BitLockerVolume -ErrorAction Stop | Where-Object {
            ($_.VolumeType -eq 'OperatingSystem' -or ($IncludeDataVolumes -and $_.VolumeType -eq 'Data')) -and
            $_.VolumeStatus -ne 'FullyDecrypted'
        }
    }

    $done = @(); $failed = @()
    foreach ($v in @(& $getVols)) {
        $mp = $v.MountPoint

        # 2a. Ensure recovery password exists
        if (-not ($v.KeyProtector | Where-Object { $_.KeyProtectorType -eq 'RecoveryPassword' })) {
            try {
                Add-BitLockerKeyProtector -MountPoint $mp -RecoveryPasswordProtector -WarningAction SilentlyContinue -ErrorAction Stop | Out-Null
                Write-Log "$mp recovery password protector added"
                $v = Get-BitLockerVolume -MountPoint $mp
            } catch { $failed += "$mp add protector failed"; Write-Log "$mp add protector: $($_.Exception.Message)"; continue }
        }

        # 2b. Escrow
        foreach ($rp in @($v.KeyProtector | Where-Object { $_.KeyProtectorType -eq 'RecoveryPassword' })) {
            $id = $rp.KeyProtectorId
            if (Get-ItemProperty -Path $MarkerKey -Name $id -ErrorAction SilentlyContinue) { continue }
            try {
                BackupToAAD-BitLockerKeyProtector -MountPoint $mp -KeyProtectorId $id -ErrorAction Stop | Out-Null
                New-ItemProperty -Path $MarkerKey -Name $id -Value (Get-Date -Format 's') -PropertyType String -Force | Out-Null
                $done += "$mp $id"
                Write-Log "$mp $id escrowed to Entra ID"
            } catch {
                $failed += "$mp $id"
                Write-Log "$mp $id escrow failed: $($_.Exception.Message)"
            }
        }
    }

    if ($failed.Count -gt 0) {
        $msg = "v$ScriptVersion | FAILED | " + ($failed -join '; ')
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | REMEDIATED | Escrowed: " + ($(if ($done) { $done -join '; ' } else { 'none needed' }))
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
