<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-02  MDM Enrollment Health
  Script    : Remediate-MDMEnrollmentHealth.ps1
  Type      : Remediation
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  Applies only safe, non-destructive fixes. It deliberately does NOT
  unenroll or re-enroll the device.
  1. If dmwappushservice is Disabled: sets it to Manual and starts it.
  2. If an enrollment exists: starts the EnterpriseMgmt\<GUID>\PushLaunch task
     to force an OMA-DM sync with Intune.
  3. Waits 60 seconds, then re-checks the enrollment state, scheduled tasks
     and certificate.
  4. Missing enrollment, missing tasks or an expired certificate are reported
     as "MANUAL ACTION" (exit 1) for the service desk. These need a
     re-enrollment, which should be a controlled action, not an automatic one.
  Exit 0 if all checks pass after remediation, otherwise exit 1.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Remediate-MDMEnrollmentHealth'
$ScriptVersion = '1.0.2'

$CertWarnDays = 30   # keep in sync with detection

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
    $actions = @(); $manual = @()

    # 1. dmwappushservice
    $svc = Get-Service -Name dmwappushservice -ErrorAction SilentlyContinue
    if ($svc -and $svc.StartType -eq 'Disabled') {
        try {
            Set-Service -Name dmwappushservice -StartupType Manual -ErrorAction Stop
            Start-Service -Name dmwappushservice -ErrorAction SilentlyContinue
            $actions += 'dmwappushservice enabled'
        } catch { Write-Log "dmwappushservice fix failed: $($_.Exception.Message)" }
    }

    # 2. Force MDM sync
    $guid = Get-MdmEnrollmentId
    if ($guid) {
        $push = Get-ScheduledTask -TaskPath "\Microsoft\Windows\EnterpriseMgmt\$guid\" -TaskName 'PushLaunch' -ErrorAction SilentlyContinue
        if ($push) {
            Start-ScheduledTask -InputObject $push
            $actions += 'MDM sync triggered'
            Start-Sleep -Seconds 60
        }
    }

    # 3. Re-check
    $guid = Get-MdmEnrollmentId
    if (-not $guid) { $manual += 'No MDM enrollment - re-enroll required' }
    else {
        $state = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Enrollments\$guid" -ErrorAction SilentlyContinue).EnrollmentState
        if ($state -ne 1) { $manual += "EnrollmentState=$state" }
        $tasks = @(Get-ScheduledTask -TaskPath "\Microsoft\Windows\EnterpriseMgmt\$guid\" -ErrorAction SilentlyContinue)
        if ($tasks.Count -eq 0) { $manual += 'EnterpriseMgmt tasks missing' }
    }
    $cert = Get-ChildItem Cert:\LocalMachine\My -ErrorAction SilentlyContinue |
            Where-Object { $_.Issuer -like '*Microsoft Intune MDM Device CA*' } |
            Sort-Object NotAfter -Descending | Select-Object -First 1
    if (-not $cert) { $manual += 'MDM cert missing' }
    elseif (($cert.NotAfter - (Get-Date)).TotalDays -lt $CertWarnDays) { $manual += "MDM cert expires $($cert.NotAfter.ToString('yyyy-MM-dd'))" }

    if ($manual.Count -gt 0) {
        $msg = "v$ScriptVersion | MANUAL ACTION | " + ($manual -join '; ') + ' | Done: ' + ($actions -join ', ')
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | REMEDIATED | " + ($(if ($actions) { $actions -join ', ' } else { 'No action needed' }))
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
