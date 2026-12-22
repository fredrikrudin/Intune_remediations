<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-10  Stale Group Policy Refresh
  Script    : Detect-StaleGroupPolicy.ps1
  Type      : Detection
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  1. Exits OK if the device is not domain joined.
  2. Reads the last computer Group Policy processing time from
     HKLM\...\Group Policy\State\Machine\Extension-List\
     {00000000-0000-0000-0000-000000000000} (StartTimeHi / StartTimeLo,
     a FILETIME split into two DWORDs).
  3. Flags an issue if the last refresh is older than $MaxAgeDays, or if the
     timestamp is missing.
  Exit 1 on issue, otherwise exit 0.
  Typical cause: remote users who rarely reach a DC (no VPN / Always On VPN).
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-StaleGroupPolicy'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$MaxAgeDays = 7
# -----------------------------------------------------------------------------

$LogDir = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-StaleGroupPolicy.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

function Get-LastGPTime {
    $k = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Group Policy\State\Machine\Extension-List\{00000000-0000-0000-0000-000000000000}'
    $p = Get-ItemProperty -Path $k -ErrorAction SilentlyContinue
    if ($null -eq $p -or $null -eq $p.StartTimeHi -or $null -eq $p.StartTimeLo) { return $null }
    # REG_DWORD is read as Int32 - convert to unsigned before combining
    $hi = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int32]$p.StartTimeHi), 0)
    $lo = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int32]$p.StartTimeLo), 0)
    return [DateTime]::FromFileTime(([int64]$hi -shl 32) -bor [int64]$lo)
}

try {
    if (-not (Get-CimInstance Win32_ComputerSystem).PartOfDomain) {
        $msg = "v$ScriptVersion | OK | Not domain joined"
        Write-Log $msg; Write-Output $msg; exit 0
    }
    $last = Get-LastGPTime
    if (-not $last) {
        $msg = "v$ScriptVersion | ISSUE | No GP processing timestamp found"
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $age = [math]::Round(((Get-Date) - $last).TotalDays, 1)
    if ($age -gt $MaxAgeDays) {
        $msg = "v$ScriptVersion | ISSUE | Last GP refresh $($last.ToString('yyyy-MM-dd HH:mm')) (${age}d ago)"
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | OK | Last GP refresh ${age}d ago"
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
