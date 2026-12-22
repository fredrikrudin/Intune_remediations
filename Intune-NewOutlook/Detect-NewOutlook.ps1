<#
.SYNOPSIS
    Intune Remediation - Detect the new Outlook for Windows app.

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Checks for the new Outlook for Windows (Microsoft.OutlookForWindows):
      - Appx package installed for any user
      - Provisioned package (would be installed for new users)
      - Registry key that lets Windows Update / OOBE reinstall the app:
        HKLM\SOFTWARE\Microsoft\WindowsUpdate\Orchestrator\UScheduler_Oobe\OutlookUpdate

    Exit codes:
      0 = compliant (nothing found)
      1 = not compliant (remediation runs)

.NOTES
    Script    : Detect-NewOutlook.ps1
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
$PackageName   = 'Microsoft.OutlookForWindows'
$UpdateKey     = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\Orchestrator\UScheduler_Oobe\OutlookUpdate'
$LogDir        = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile       = Join-Path $LogDir 'Intune-NewOutlook.log'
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
        $line = '{0} [Detect v{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptVersion, $Message
        Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
    } catch { }
}
#endregion

#region ---- Main ---------------------------------------------------------------
$Problems = @()

try {
    $pkgs = @(Get-AppxPackage -Name $PackageName -AllUsers -ErrorAction Stop)
    if ($pkgs.Count -gt 0) {
        $versions = ($pkgs | Select-Object -ExpandProperty Version -Unique) -join ', '
        $Problems += "Installed ($versions)"
    }
} catch {
    $Problems += "Appx check failed: $($_.Exception.Message)"
}

try {
    $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop |
              Where-Object DisplayName -eq $PackageName)
    if ($prov.Count -gt 0) { $Problems += 'Provisioned package present' }
} catch {
    $Problems += "Provisioned check failed: $($_.Exception.Message)"
}

if (Test-Path -LiteralPath $UpdateKey) {
    $Problems += 'OutlookUpdate key present'
}

if ($Problems.Count -gt 0) {
    $msg = 'NOT COMPLIANT: ' + ($Problems -join '; ')
    Write-Log $msg
    Write-Output $msg.Substring(0, [Math]::Min($msg.Length, 2000))
    exit 1
}

$msg = 'COMPLIANT: new Outlook not present'
Write-Log $msg
Write-Output $msg
exit 0
#endregion
