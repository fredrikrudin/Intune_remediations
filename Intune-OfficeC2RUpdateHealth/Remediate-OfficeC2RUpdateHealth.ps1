<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-07  Microsoft 365 Apps (Click-to-Run) Update Health
  Script    : Remediate-OfficeC2RUpdateHealth.ps1
  Type      : Remediation
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  1. Removes OfficeMgmtCOM from the officeupdate policy key, so Office no
     longer waits for ConfigMgr. Only enable this package after the Office
     Click-to-Run workload has moved.
  2. Sets ClickToRunSvc to Automatic and starts it.
  3. Channel (only if $DesiredChannel is set):
       - If an "updatebranch" policy (GPO/Intune) exists and differs, the
         script does NOT override it. It reports MANUAL ACTION; fix the policy.
       - Otherwise runs "OfficeC2RClient.exe /changesetting Channel=<name>".
  4. Triggers a silent update check:
     "OfficeC2RClient.exe /frequentupdate SCHEDULEDTASK displaylevel=False"
     (the same command as the built-in "Office Automatic Updates 2.0" task).
  5. Re-checks OfficeMgmtCOM and the service. Exit 0 if fixed, otherwise exit 1.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Remediate-OfficeC2RUpdateHealth'
$ScriptVersion = '1.0.2'

# ---- Configuration (keep in sync with detection) ----------------------------
$CheckOfficeMgmtCOM = $true
$DesiredChannel     = ''      # e.g. 'MonthlyEnterprise'. Empty = no channel change.
# -----------------------------------------------------------------------------

$PolKey = 'HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\officeupdate'
$C2RExe = Join-Path $env:CommonProgramFiles 'Microsoft Shared\ClickToRun\OfficeC2RClient.exe'

$LogDir = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-OfficeC2RUpdateHealth.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

try {
    $actions = @(); $manual = @()

    # 1. OfficeMgmtCOM
    if ($CheckOfficeMgmtCOM -and ((Get-ItemProperty $PolKey -ErrorAction SilentlyContinue).OfficeMgmtCOM -eq 1)) {
        Remove-ItemProperty -Path $PolKey -Name OfficeMgmtCOM -Force -ErrorAction Stop
        $actions += 'OfficeMgmtCOM removed'
    }

    # 2. Service
    $svc = Get-Service -Name ClickToRunSvc -ErrorAction SilentlyContinue
    if ($svc) {
        if ($svc.StartType -ne 'Automatic') { Set-Service ClickToRunSvc -StartupType Automatic }
        if ($svc.Status -ne 'Running') { Start-Service ClickToRunSvc -ErrorAction SilentlyContinue; $actions += 'ClickToRunSvc started' }
    }

    # 3. Channel
    if ($DesiredChannel) {
        $branch = (Get-ItemProperty $PolKey -ErrorAction SilentlyContinue).updatebranch
        if ($branch -and $branch -ne $DesiredChannel) {
            $manual += "Policy updatebranch=$branch overrides $DesiredChannel"
        } elseif (Test-Path $C2RExe) {
            $p = Start-Process -FilePath $C2RExe -ArgumentList '/changesetting',"Channel=$DesiredChannel" -Wait -PassThru -WindowStyle Hidden
            $actions += "Channel set to $DesiredChannel (exit $($p.ExitCode))"
        }
    }

    # 4. Trigger update check
    if (Test-Path $C2RExe) {
        Start-Process -FilePath $C2RExe -ArgumentList '/frequentupdate','SCHEDULEDTASK','displaylevel=False' -WindowStyle Hidden
        $actions += 'Update check triggered'
    }

    # 5. Re-check
    $remaining = @()
    if ($CheckOfficeMgmtCOM -and ((Get-ItemProperty $PolKey -ErrorAction SilentlyContinue).OfficeMgmtCOM -eq 1)) { $remaining += 'OfficeMgmtCOM still 1 (GPO/ConfigMgr re-applies?)' }
    if ((Get-Service ClickToRunSvc -ErrorAction SilentlyContinue).Status -ne 'Running') { $remaining += 'ClickToRunSvc not running' }
    $remaining += $manual

    if ($remaining.Count -gt 0) {
        $msg = "v$ScriptVersion | FAILED | " + ($remaining -join '; ') + ' | Done: ' + ($actions -join ', ')
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | REMEDIATED | " + ($actions -join ', ')
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
