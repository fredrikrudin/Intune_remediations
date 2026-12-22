<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-04  ConfigMgr Client Health
  Script    : Detect-ConfigMgrClientHealth.ps1
  Type      : Detection
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  While devices are co-managed, a broken ConfigMgr client means the workloads
  not yet moved to Intune are unmanaged.
  1. Checks whether the CcmExec service exists.
       - Missing and $ClientExpected = $true  -> issue
       - Missing and $ClientExpected = $false -> OK (decommission phase)
  2. Checks that CcmExec is Running.
  3. Queries WMI root\ccm SMS_Client (catches a broken WMI repository or
     namespace) and reports the client version.
  4. Reads CCM_Scheduler_History for Machine Policy Retrieval
     ({...0021}) and flags if the last trigger is older than $MaxPolicyAgeDays.
  Exit 1 on issue, otherwise exit 0.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-ConfigMgrClientHealth'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$ClientExpected   = $true   # set $false when ConfigMgr is being decommissioned
$MaxPolicyAgeDays = 7
# -----------------------------------------------------------------------------

$LogDir = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-ConfigMgrClientHealth.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

try {
    $issues = @(); $info = @()

    $svc = Get-Service -Name CcmExec -ErrorAction SilentlyContinue
    if (-not $svc) {
        if ($ClientExpected) {
            $msg = "v$ScriptVersion | ISSUE | ConfigMgr client not installed"
            Write-Log $msg; Write-Output $msg; exit 1
        }
        $msg = "v$ScriptVersion | OK | ConfigMgr client not installed (not expected)"
        Write-Log $msg; Write-Output $msg; exit 0
    }
    if ($svc.Status -ne 'Running') { $issues += "CcmExec $($svc.Status)" }

    try {
        $client = Get-CimInstance -Namespace 'root\ccm' -ClassName SMS_Client -ErrorAction Stop
        $info += "Version=$($client.ClientVersion)"
    } catch { $issues += 'WMI root\ccm not responding' }

    try {
        $hist = Get-CimInstance -Namespace 'root\ccm\Scheduler' -ClassName CCM_Scheduler_History `
                -Filter "ScheduleID='{00000000-0000-0000-0000-000000000021}' AND UserSID='Machine'" -ErrorAction Stop |
                Select-Object -First 1
        if (-not $hist) { $issues += 'No machine policy history' }
        else {
            $age = [int]((Get-Date) - $hist.LastTriggerTime).TotalDays
            $info += "PolicyAge=${age}d"
            if ($age -gt $MaxPolicyAgeDays) { $issues += "Machine policy ${age} days old" }
        }
    } catch { $issues += 'Scheduler history unavailable' }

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
