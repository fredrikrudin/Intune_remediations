<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-02  MDM Enrollment Health
  Script    : Detect-MDMEnrollmentHealth.ps1
  Type      : Detection
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  Remediations run through the Intune Management Extension (IME), which uses
  its own channel. That makes this a reliable way to catch devices whose
  OMA-DM (MDM) channel is broken even though IME still works.
  1. Finds the Intune MDM enrollment under HKLM\SOFTWARE\Microsoft\Enrollments
     (ProviderID = "MS DM Server") and checks EnrollmentState = 1.
  2. Checks that the matching EnterpriseMgmt\<GUID> scheduled tasks exist.
  3. Checks that the "Microsoft Intune MDM Device CA" certificate exists in
     LocalMachine\My and does not expire within $CertWarnDays days.
  4. Reads the last successful OMA-DM sync (ServerLastSuccessTime) and flags it
     if it is older than $MaxSyncAgeHours.
  5. Checks that the dmwappushservice is not Disabled.
  Exit 1 if any check fails, otherwise exit 0.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-MDMEnrollmentHealth'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$CertWarnDays    = 30
$MaxSyncAgeHours = 72
# -----------------------------------------------------------------------------

$LogDir = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-MDMEnrollmentHealth.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

function Get-MdmEnrollmentId {
    Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction SilentlyContinue |
        Where-Object { (Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue).ProviderID -eq 'MS DM Server' } |
        Select-Object -First 1 -ExpandProperty PSChildName
}

try {
    $issues = @(); $info = @()

    # 1. Enrollment
    $guid = Get-MdmEnrollmentId
    if (-not $guid) {
        $issues += 'No Intune MDM enrollment found'
    } else {
        $state = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Enrollments\$guid" -ErrorAction SilentlyContinue).EnrollmentState
        if ($state -ne 1) { $issues += "EnrollmentState=$state" }

        # 2. Scheduled tasks
        $tasks = @(Get-ScheduledTask -TaskPath "\Microsoft\Windows\EnterpriseMgmt\$guid\" -ErrorAction SilentlyContinue)
        if ($tasks.Count -eq 0) { $issues += 'EnterpriseMgmt tasks missing' }

        # 4. Last OMA-DM sync
        $conn = "HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Accounts\$guid\Protected\ConnInfo"
        $last = (Get-ItemProperty $conn -ErrorAction SilentlyContinue).ServerLastSuccessTime
        if ($last) {
            try {
                $lastDt = [datetime]::ParseExact($last, "yyyyMMdd'T'HHmmss'Z'", [Globalization.CultureInfo]::InvariantCulture,
                          [Globalization.DateTimeStyles]::AssumeUniversal)
                $age = [int]((Get-Date) - $lastDt).TotalHours
                $info += "LastSync=${age}h"
                if ($age -gt $MaxSyncAgeHours) { $issues += "Last MDM sync ${age}h ago" }
            } catch { $info += "LastSync=unparsed($last)" }
        } else { $info += 'LastSync=unknown' }
    }

    # 3. MDM certificate
    $cert = Get-ChildItem Cert:\LocalMachine\My -ErrorAction SilentlyContinue |
            Where-Object { $_.Issuer -like '*Microsoft Intune MDM Device CA*' } |
            Sort-Object NotAfter -Descending | Select-Object -First 1
    if (-not $cert) { $issues += 'MDM device certificate missing' }
    else {
        $days = [int]($cert.NotAfter - (Get-Date)).TotalDays
        $info += "CertDays=$days"
        if ($days -lt $CertWarnDays) { $issues += "MDM cert expires in $days days" }
    }

    # 5. dmwappushservice
    $svc = Get-Service -Name dmwappushservice -ErrorAction SilentlyContinue
    if (-not $svc) { $issues += 'dmwappushservice missing' }
    elseif ($svc.StartType -eq 'Disabled') { $issues += 'dmwappushservice Disabled' }

    if ($issues.Count -gt 0) {
        $msg = "v$ScriptVersion | ISSUE | " + ($issues -join '; ') + ' | ' + ($info -join ' ')
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | OK | " + ($info -join ' ')
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
