<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-06  BitLocker Recovery Key Escrow to Entra ID
  Script    : Detect-BitLockerEntraEscrow.ps1
  Type      : Detection
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  Devices encrypted under MBAM/ConfigMgr often have their recovery key in
  MBAM/AD only, so it is missing from Entra ID / Intune.
  1. Enumerates BitLocker volumes: the OS volume and, if
     $IncludeDataVolumes = $true, fixed data volumes, where VolumeStatus is
     not FullyDecrypted. Removable drives are ignored.
  2. For each volume:
       - Flags it if there is no RecoveryPassword protector.
       - For each RecoveryPassword protector, treats it as escrowed if EITHER
           a) the marker HKLM\SOFTWARE\IntuneRemediations\
              BitLockerEscrow\<ProtectorId> exists (written by the
              remediation after a successful BackupToAAD), OR
           b) a BitLocker event 845 ("backed up successfully to Azure AD")
              containing that protector ID exists in the BitLocker event logs.
  3. Unencrypted devices: reported, NOT flagged (handled by the encryption
     policy / compliance).
  Exit 1 if any protector is missing or not escrowed, otherwise exit 0.
  The recovery password itself is never read or output.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-BitLockerEntraEscrow'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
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

function Get-EscrowEventText {
    $text = @()
    foreach ($log in 'Microsoft-Windows-BitLocker/BitLocker Management','Microsoft-Windows-BitLocker/BitLocker Operational') {
        try {
            $ev = Get-WinEvent -FilterHashtable @{ LogName = $log; Id = 845 } -ErrorAction Stop
            $text += ($ev | ForEach-Object { $_.Message })
        } catch { }   # log missing or no events
    }
    return ($text -join "`n")
}

try {
    $vols = @(Get-BitLockerVolume -ErrorAction Stop | Where-Object {
        ($_.VolumeType -eq 'OperatingSystem' -or ($IncludeDataVolumes -and $_.VolumeType -eq 'Data')) -and
        $_.VolumeStatus -ne 'FullyDecrypted'
    })
    if ($vols.Count -eq 0) {
        $msg = "v$ScriptVersion | OK | No encrypted volumes (encryption handled by policy)"
        Write-Log $msg; Write-Output $msg; exit 0
    }

    $evText = Get-EscrowEventText
    $issues = @(); $okList = @()
    foreach ($v in $vols) {
        $rps = @($v.KeyProtector | Where-Object { $_.KeyProtectorType -eq 'RecoveryPassword' })
        if ($rps.Count -eq 0) { $issues += "$($v.MountPoint) no recovery password"; continue }
        foreach ($rp in $rps) {
            $id = $rp.KeyProtectorId
            $marker = $null -ne (Get-ItemProperty -Path $MarkerKey -Name $id -ErrorAction SilentlyContinue)
            $evOk   = [bool]($evText -and $evText.Contains($id))
            if ($marker -or $evOk) { $okList += "$($v.MountPoint) escrowed" }
            else { $issues += "$($v.MountPoint) $id not escrowed" }
        }
    }

    if ($issues.Count -gt 0) {
        $msg = "v$ScriptVersion | ISSUE | " + ($issues -join '; ')
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | OK | " + ($okList -join '; ')
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
