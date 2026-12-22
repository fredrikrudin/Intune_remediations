<#
.SYNOPSIS
    Intune Remediation - Detect the Intune Company Portal app.

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Checks that the Intune Company Portal (Microsoft.CompanyPortal) is present:
      - Provisioned package (installed for all users), or
      - Appx package installed for at least one user (only if
        $RequireProvisioned = $false)

    Exit codes:
      0 = compliant
      1 = not compliant (remediation runs)

.NOTES
    Script    : Detect-CompanyPortal.ps1
    Version   : 1.0.1
    Run as    : SYSTEM, 64-bit PowerShell
    License   : Free to use - no guarantees given

    Changelog :
      1.0.1  2026-12-22  Company name removed: neutral names and paths.
      1.0.0  2026-12-17  First version.
#>

[CmdletBinding()]
param()

#region ---- Configuration ----------------------------------------------------
$ScriptVersion      = '1.0.1'
$PackageName        = 'Microsoft.CompanyPortal'
# $true  = only a provisioned package (all users) counts as compliant
# $false = installed for at least one user is also compliant
# MUST be identical in Remediate-CompanyPortal.ps1
$RequireProvisioned = $false
$LogDir             = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile            = Join-Path $LogDir 'Intune-CompanyPortal.log'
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
if (-not [Environment]::Is64BitProcess) {
    $msg = 'NOT COMPLIANT: script must run in 64-bit PowerShell'
    Write-Log $msg
    Write-Output $msg
    exit 1
}

try {
    $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop |
              Where-Object DisplayName -eq $PackageName)
    $inst = @(Get-AppxPackage -Name $PackageName -AllUsers -ErrorAction Stop)
} catch {
    $msg = "NOT COMPLIANT: Appx check failed: $($_.Exception.Message)"
    Write-Log $msg
    Write-Output $msg.Substring(0, [Math]::Min($msg.Length, 2000))
    exit 1
}

if ($prov.Count -gt 0) {
    $msg = "COMPLIANT: Company Portal provisioned ($(($prov | Select-Object -ExpandProperty Version -Unique) -join ', '))"
    Write-Log $msg
    Write-Output $msg
    exit 0
}

if ($inst.Count -gt 0) {
    $versions = ($inst | Select-Object -ExpandProperty Version -Unique) -join ', '
    if (-not $RequireProvisioned) {
        $msg = "COMPLIANT: Company Portal installed for user(s) ($versions), not provisioned"
        Write-Log $msg
        Write-Output $msg
        exit 0
    }
    $msg = "NOT COMPLIANT: Company Portal installed per user ($versions) but not provisioned"
} else {
    $msg = 'NOT COMPLIANT: Company Portal not installed'
}

Write-Log $msg
Write-Output $msg
exit 1
#endregion
