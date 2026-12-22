<#
.SYNOPSIS
    Intune Remediation - Detect Windows "Take a Test" kiosk mode.

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Checks that the SecureAssessment CSP is set through the MDM WMI bridge
    (root\cimv2\mdm\dmmap, class MDM_SecureAssessment):
      - LaunchURI     = the configured test URL
      - TesterAccount = the configured test account
    If the test account is local and $CreateLocalUser is on, also checks
    that the local account exists.

    Exit codes:
      0 = compliant
      1 = not compliant (remediation runs)

.NOTES
    Script    : Detect-TakeATest.ps1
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
$ScriptVersion   = '1.0.1'
# KEEP IN SYNC with Remediate-TakeATest.ps1.
$LaunchURI       = 'https://forms.office.com/your-test-url'  # Test URL
$TesterAccount   = 'TestAccount'   # Local: 'TestAccount' | Entra: 'AzureAD\user@domain.com' | AD: 'DOMAIN\user'
$CreateLocalUser = $true           # Local account is created by the remediation if missing
$LogDir          = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile         = Join-Path $LogDir 'Intune-TakeATest.log'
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
    $instance = Get-CimInstance -Namespace 'root\cimv2\mdm\dmmap' -ClassName 'MDM_SecureAssessment' -ErrorAction Stop |
                Where-Object { $_.InstanceID -eq 'SecureAssessment' }

    if (-not $instance) {
        $Problems += 'SecureAssessment not configured'
    }
    else {
        if ($instance.LaunchURI -ne $LaunchURI) {
            $Problems += "LaunchURI is '$($instance.LaunchURI)'"
        }
        if ($instance.TesterAccount -ne $TesterAccount) {
            $Problems += "TesterAccount is '$($instance.TesterAccount)'"
        }
    }

    $isLocalAccount = ($TesterAccount -notmatch '[\\@]')
    if ($CreateLocalUser -and $isLocalAccount) {
        if (-not (Get-LocalUser -Name $TesterAccount -ErrorAction SilentlyContinue)) {
            $Problems += "local user '$TesterAccount' missing"
        }
    }
}
catch {
    $msg = "Detection error: $($_.Exception.Message)"
    Write-Log $msg
    Write-Output $msg
    exit 1
}

if ($Problems.Count -gt 0) {
    $msg = 'Not compliant - ' + ($Problems -join '; ')
    if ($msg.Length -gt 2000) { $msg = $msg.Substring(0, 2000) }
    Write-Log $msg
    Write-Output $msg
    exit 1
}

$msg = "Compliant - Take a Test configured for '$TesterAccount'"
Write-Log $msg
Write-Output $msg
exit 0
#endregion
