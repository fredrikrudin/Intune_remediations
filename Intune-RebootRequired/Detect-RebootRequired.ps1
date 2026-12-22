<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-08  Reboot / Uptime Notification
  Script    : Detect-RebootRequired.ps1
  Type      : Detection
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : LOGGED-ON USER (required so the remediation can show a toast)
              | 64-bit PowerShell: Yes
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  1. Calculates uptime from Win32_OperatingSystem.LastBootUpTime.
     Fast Startup means "Shut down" does NOT reset uptime; only "Restart" does.
  2. Flags an issue if uptime > $MaxUptimeDays.
  3. If $IncludePendingReboot = $true, also flags an issue if either of these
     keys exists:
       - CBS\RebootPending
       - WindowsUpdate\Auto Update\RebootRequired
     PendingFileRenameOperations is intentionally ignored (too noisy).
  Exit 1 on issue (the remediation then shows a toast), otherwise exit 0.
  Schedule: daily. The remediation reports "recurred" until the user restarts;
  this is expected.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-RebootRequired'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$MaxUptimeDays        = 7
$IncludePendingReboot = $true
# -----------------------------------------------------------------------------

$LogDir = Join-Path $env:TEMP 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-RebootRequired.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

try {
    $issues = @()
    $boot   = (Get-CimInstance -ClassName Win32_OperatingSystem).LastBootUpTime
    $uptime = [math]::Round(((Get-Date) - $boot).TotalDays, 1)
    if ($uptime -gt $MaxUptimeDays) { $issues += "Uptime ${uptime}d" }

    if ($IncludePendingReboot) {
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $issues += 'CBS reboot pending' }
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $issues += 'WU reboot required' }
    }

    if ($issues.Count -gt 0) {
        $msg = "v$ScriptVersion | ISSUE | " + ($issues -join '; ')
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | OK | Uptime ${uptime}d"
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
