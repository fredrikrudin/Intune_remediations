<#
.SYNOPSIS
    Intune Remediation - Configure Windows "Take a Test" kiosk mode.

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Sets the SecureAssessment CSP locally through the MDM WMI bridge
    (root\cimv2\mdm\dmmap, class MDM_SecureAssessment). After sign-out the
    test account appears on the sign-in screen; signing in to it opens the
    Take a Test app in lockdown with the configured test URL.

    Optionally creates the test account as a local user (no password).

    Set $Remove = $true to clear the configuration instead (run as a
    platform script, not as a remediation).

    Exit codes:
      0 = success
      1 = failure

.NOTES
    Script    : Remediate-TakeATest.ps1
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
# KEEP IN SYNC with Detect-TakeATest.ps1.
$LaunchURI       = 'https://forms.office.com/your-test-url'  # Test URL
$TesterAccount   = 'TestAccount'   # Local: 'TestAccount' | Entra: 'AzureAD\user@domain.com' | AD: 'DOMAIN\user'
$CreateLocalUser = $true           # Create $TesterAccount as a local user if missing (local accounts only)

# Optional lockdown settings. $null = leave untouched.
$AllowScreenMonitoring = $false
$RequirePrinting       = $false
$AllowTextSuggestions  = $false

$Remove          = $false          # $true = clear the Take a Test configuration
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
        $line = '{0} [Remediate v{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptVersion, $Message
        Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
    } catch { }
}

function Exit-Script {
    param([int]$Code, [string]$Message)
    if ($Message.Length -gt 2000) { $Message = $Message.Substring(0, 2000) }
    Write-Log $Message
    Write-Output $Message
    exit $Code
}
#endregion

#region ---- Main ---------------------------------------------------------------
$Namespace = 'root\cimv2\mdm\dmmap'
$ClassName = 'MDM_SecureAssessment'

try {
    # The MDM WMI bridge only accepts SYSTEM
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $identity.IsSystem) {
        Exit-Script 1 "Remediation failed - must run as SYSTEM (current: $($identity.Name))"
    }
    if (-not [Environment]::Is64BitProcess) {
        Write-Log 'WARNING: running in 32-bit PowerShell'
    }

    $instance = Get-CimInstance -Namespace $Namespace -ClassName $ClassName -ErrorAction SilentlyContinue |
                Where-Object { $_.InstanceID -eq 'SecureAssessment' -and $_.ParentID -eq './Vendor/MSFT' }

    # ---- Remove mode ----
    if ($Remove) {
        if ($instance) {
            $instance.LaunchURI     = ''
            $instance.TesterAccount = ''
            Set-CimInstance -CimInstance $instance -ErrorAction Stop
            Exit-Script 0 'Removed - Take a Test configuration cleared'
        }
        Exit-Script 0 'Removed - no Take a Test configuration found'
    }

    # ---- Local test account ----
    $isLocalAccount = ($TesterAccount -notmatch '[\\@]')
    if ($CreateLocalUser -and $isLocalAccount) {
        if (-not (Get-LocalUser -Name $TesterAccount -ErrorAction SilentlyContinue)) {
            New-LocalUser -Name $TesterAccount -NoPassword -AccountNeverExpires `
                -UserMayNotChangePassword -Description 'Take a Test account' -ErrorAction Stop | Out-Null
            Set-LocalUser -Name $TesterAccount -PasswordNeverExpires $true
            $usersGroup = Get-LocalGroup -SID 'S-1-5-32-545'   # Users (language independent)
            Add-LocalGroupMember -Group $usersGroup -Member $TesterAccount -ErrorAction SilentlyContinue
            Write-Log "Created local user '$TesterAccount'"
        }
    }

    # ---- SecureAssessment settings ----
    $props = @{
        LaunchURI     = $LaunchURI
        TesterAccount = $TesterAccount
    }
    if ($null -ne $AllowScreenMonitoring) { $props.AllowScreenMonitoring = $AllowScreenMonitoring }
    if ($null -ne $RequirePrinting)       { $props.RequirePrinting       = $RequirePrinting }
    if ($null -ne $AllowTextSuggestions)  { $props.AllowTextSuggestions  = $AllowTextSuggestions }

    if ($instance) {
        foreach ($key in $props.Keys) { $instance.$key = $props[$key] }
        Set-CimInstance -CimInstance $instance -ErrorAction Stop
        Write-Log 'Updated SecureAssessment instance'
    }
    else {
        $props.ParentID   = './Vendor/MSFT'
        $props.InstanceID = 'SecureAssessment'
        New-CimInstance -Namespace $Namespace -ClassName $ClassName -Property $props -ErrorAction Stop | Out-Null
        Write-Log 'Created SecureAssessment instance'
    }

    # ---- Verify ----
    $check = Get-CimInstance -Namespace $Namespace -ClassName $ClassName -ErrorAction Stop |
             Where-Object { $_.InstanceID -eq 'SecureAssessment' }
    if ($check.LaunchURI -ne $LaunchURI -or $check.TesterAccount -ne $TesterAccount) {
        Exit-Script 1 'Remediation failed - values were not applied'
    }

    Exit-Script 0 "Remediated - Take a Test configured for '$TesterAccount'"
}
catch {
    Exit-Script 1 "Remediation failed - $($_.Exception.Message)"
}
#endregion
