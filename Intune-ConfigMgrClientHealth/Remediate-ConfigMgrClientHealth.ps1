<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-04  ConfigMgr Client Health
  Script    : Remediate-ConfigMgrClientHealth.ps1
  Type      : Remediation
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  1. If the client is not installed: reports MANUAL ACTION. The client should
     be reinstalled through your normal method (Intune Win32 app / CMG), not
     from this script.
  2. Sets CcmExec to Automatic and starts it if it is stopped.
  3. If WMI root\ccm does not respond and $AllowCcmRepair = $true: runs the
     built-in C:\Windows\CCM\ccmrepair.exe (repairs the client in place; it
     does not reset the WMI repository).
  4. Triggers Machine Policy Retrieval (0021) and Machine Policy Evaluation
     (0022) through SMS_Client.TriggerSchedule.
  5. Re-checks the service and WMI. Exit 0 if healthy, otherwise exit 1. The
     policy timestamp updates at the next detection run.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Remediate-ConfigMgrClientHealth'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$AllowCcmRepair = $true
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

function Test-CcmWmi {
    try { Get-CimInstance -Namespace 'root\ccm' -ClassName SMS_Client -ErrorAction Stop | Out-Null; return $true }
    catch { return $false }
}

try {
    $actions = @()
    $svc = Get-Service -Name CcmExec -ErrorAction SilentlyContinue
    if (-not $svc) {
        $msg = "v$ScriptVersion | MANUAL ACTION | ConfigMgr client not installed - reinstall via standard method"
        Write-Log $msg; Write-Output $msg; exit 1
    }

    if ($svc.StartType -ne 'Automatic') { Set-Service -Name CcmExec -StartupType Automatic; $actions += 'StartType=Automatic' }
    if ($svc.Status -ne 'Running') {
        Start-Service -Name CcmExec -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 30
        $actions += 'CcmExec started'
    }

    if (-not (Test-CcmWmi) -and $AllowCcmRepair) {
        $repair = Join-Path $env:SystemRoot 'CCM\ccmrepair.exe'
        if (Test-Path $repair) {
            Start-Process -FilePath $repair -WindowStyle Hidden
            $actions += 'ccmrepair started'
            Write-Log 'ccmrepair.exe started - repair continues in background'
        }
    }

    if (Test-CcmWmi) {
        foreach ($id in '{00000000-0000-0000-0000-000000000021}','{00000000-0000-0000-0000-000000000022}') {
            try {
                Invoke-CimMethod -Namespace 'root\ccm' -ClassName SMS_Client -MethodName TriggerSchedule `
                    -Arguments @{ sScheduleID = $id } -ErrorAction Stop | Out-Null
            } catch { Write-Log "TriggerSchedule $id failed: $($_.Exception.Message)" }
        }
        $actions += 'Machine policy triggered'
    }

    $svc = Get-Service -Name CcmExec -ErrorAction SilentlyContinue
    $ok  = ($svc.Status -eq 'Running') -and (Test-CcmWmi)
    if ($ok) {
        $msg = "v$ScriptVersion | REMEDIATED | " + ($actions -join ', ')
        Write-Log $msg; Write-Output $msg; exit 0
    }
    $msg = "v$ScriptVersion | FAILED | CcmExec=$($svc.Status) WMI=$(Test-CcmWmi) | " + ($actions -join ', ')
    Write-Log $msg; Write-Output $msg; exit 1
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
