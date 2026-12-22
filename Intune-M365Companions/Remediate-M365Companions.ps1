<#
.SYNOPSIS
    Intune Remediation - Remove the Microsoft 365 Companion apps.

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Removes the Microsoft 365 Companion apps (People, Files, Calendar),
    Appx package Microsoft.M365Companions:
      1. Appx package for all existing users
      2. Provisioned package, so new users don't get the apps

    Exit codes:
      0 = success
      1 = one or more steps failed

.NOTES
    Script    : Remediate-M365Companions.ps1
    Version   : 1.0.1
    Run as    : SYSTEM, 64-bit PowerShell
    License   : Free to use - no guarantees given

    Changelog :
      1.0.1  2026-12-22  Company name removed: neutral names and paths.
      1.0.0  2026-12-03  First version.
#>

[CmdletBinding()]
param()

#region ---- Configuration ----------------------------------------------------
$ScriptVersion = '1.0.1'
$PackageName   = 'Microsoft.M365Companions'
$LogDir        = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile       = Join-Path $LogDir 'Intune-M365Companions.log'
#endregion

#region ---- Helpers ------------------------------------------------------------
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) {
            New-Item -Path $LogDir -ItemType Directory -Force | Out-Null
        }
        if ((Test-Path -LiteralPath $LogFile) -and ((Get-Item -LiteralPath $LogFile).Length -gt 1MB)) {
            Move-Item -LiteralPath $LogFile -Destination "$LogFile.old" -Force
        }
        $line = '{0} [Remediate v{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptVersion, $Message
        Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
    } catch { }
}
#endregion

#region ---- Main ---------------------------------------------------------------
$Done   = @()
$Errors = @()

# 1. Existing users
try {
    $pkgs = @(Get-AppxPackage -Name $PackageName -AllUsers -ErrorAction Stop)
    foreach ($pkg in $pkgs) {
        Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction Stop
        Write-Log "Removed Appx $($pkg.PackageFullName)"
    }
    if ($pkgs.Count -gt 0) { $Done += 'Appx removed' }
} catch {
    $Errors += "Appx: $($_.Exception.Message)"
    Write-Log "ERROR Appx: $($_.Exception.Message)"
}

# 2. Provisioned package
try {
    $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop |
              Where-Object DisplayName -eq $PackageName)
    foreach ($p in $prov) {
        Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -ErrorAction Stop | Out-Null
        Write-Log "Removed provisioned $($p.PackageName)"
    }
    if ($prov.Count -gt 0) { $Done += 'Provisioned removed' }
} catch {
    $Errors += "Provisioned: $($_.Exception.Message)"
    Write-Log "ERROR Provisioned: $($_.Exception.Message)"
}

$doneText = if ($Done.Count -gt 0) { $Done -join ', ' } else { 'nothing to do' }

if ($Errors.Count -gt 0) {
    $msg = 'FAILED: ' + ($Errors -join ' | ') + ' | Done: ' + $doneText
    Write-Log $msg
    Write-Output $msg.Substring(0, [Math]::Min($msg.Length, 2000))
    exit 1
}

$msg = 'OK: ' + $doneText
Write-Log $msg
Write-Output $msg
exit 0
#endregion
