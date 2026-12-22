<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-12  Windows LAPS Health  (DETECTION ONLY)
  Script    : Detect-WindowsLAPSHealth.ps1
  Type      : Detection (no remediation script - report only)
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  1. Locates the effective Windows LAPS policy:
       - CSP (Intune): HKLM\SOFTWARE\Microsoft\Policies\LAPS
       - GPO         : HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\LAPS
     Flags an issue if no policy is found or BackupDirectory = 0 (disabled).
     BackupDirectory: 1 = Entra ID, 2 = Active Directory.
  2. Reads PasswordAgeDays (default 30) and looks in
     Microsoft-Windows-LAPS/Operational for a successful backup event within
     PasswordAgeDays + $GraceDays:
       - 10029 = password backed up to Entra ID
       - 10018 = password backed up to Active Directory
     Flags an issue if none is found (rotation or backup is failing).
  3. If $ReportLegacyLAPS = $true: flags a legacy Microsoft LAPS (AdmPwd) CSE
     still installed. It should be removed once Windows LAPS is in use.
  Exit 1 on issue, otherwise exit 0. Investigate failures with
  Get-LapsDiagnostics or the 10005 / 10017 / 10025-10028 events.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-WindowsLAPSHealth'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$GraceDays        = 2
$ReportLegacyLAPS = $true
# -----------------------------------------------------------------------------

$LogDir = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-WindowsLAPSHealth.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

try {
    $issues = @(); $info = @()

    # 1. Policy
    $pol = $null; $src = $null
    foreach ($pair in @(@('CSP','HKLM:\SOFTWARE\Microsoft\Policies\LAPS'),
                        @('GPO','HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\LAPS'))) {
        $p = Get-ItemProperty -Path $pair[1] -ErrorAction SilentlyContinue
        if ($p -and $null -ne $p.BackupDirectory) { $pol = $p; $src = $pair[0]; break }
    }
    if (-not $pol) { $issues += 'No Windows LAPS policy' }
    else {
        $dir = switch ([int]$pol.BackupDirectory) { 0 {'Disabled'} 1 {'EntraID'} 2 {'AD'} default {"Unknown($($pol.BackupDirectory))"} }
        $info += "Policy=$src Backup=$dir"
        if ($pol.BackupDirectory -eq 0) { $issues += 'LAPS backup disabled' }
        else {
            # 2. Recent successful backup
            $ageDays = if ($pol.PasswordAgeDays) { [int]$pol.PasswordAgeDays } else { 30 }
            $since   = (Get-Date).AddDays(-($ageDays + $GraceDays))
            $ids     = if ($pol.BackupDirectory -eq 1) { 10029 } else { 10018 }
            try {
                $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-LAPS/Operational'; Id = $ids; StartTime = $since } -MaxEvents 1 -ErrorAction Stop
                $info += "LastBackup=$($ev.TimeCreated.ToString('yyyy-MM-dd'))"
            } catch { $issues += "No successful LAPS backup (event $ids) in $($ageDays + $GraceDays) days" }
        }
    }

    # 3. Legacy LAPS
    if ($ReportLegacyLAPS -and (Test-Path (Join-Path $env:ProgramFiles 'LAPS\CSE\AdmPwd.dll'))) { $issues += 'Legacy LAPS CSE installed' }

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
