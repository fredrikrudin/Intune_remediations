<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-11  Time Sync Health
  Script    : Remediate-TimeSyncHealth.ps1
  Type      : Remediation
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  1. Sets W32Time to Automatic and starts it.
  2. Configures the time source:
       - Domain joined: "w32tm /config /syncfromflags:domhier /update"
         (standard domain hierarchy; a GPO NTP setting still takes
         precedence).
       - Not domain joined: "/syncfromflags:manual /manualpeerlist:<peers>".
  3. Restarts W32Time and runs "w32tm /resync /force".
  4. Re-measures the offset (same method as the detection). Exit 0 if within
     $MaxSkewSeconds or unmeasurable, otherwise exit 1.
  NOTE: A large skew can make the first resync slow. W32Time's phase
  correction limits may block very large jumps; those are reported as FAILED.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Remediate-TimeSyncHealth'
$ScriptVersion = '1.0.2'

# ---- Configuration (keep in sync with detection) ----------------------------
$MaxSkewSeconds = 60
$PublicPeer     = 'time.windows.com'
$NonDomainPeers = 'time.windows.com,0x9'
# -----------------------------------------------------------------------------

$LogDir = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-TimeSyncHealth.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

function Get-ClockOffset {
    param([string]$Peer)
    $out = & "$env:SystemRoot\System32\w32tm.exe" /stripchart "/computer:$Peer" /dataonly /samples:1 2>&1
    $m = [regex]::Matches(($out -join "`n"), '([+-]\d+[\.,]\d+)s')
    if ($m.Count -eq 0) { return $null }
    $val = $m[$m.Count - 1].Groups[1].Value.Replace(',', '.')
    return [double]::Parse($val, [Globalization.CultureInfo]::InvariantCulture)
}

try {
    $w32 = "$env:SystemRoot\System32\w32tm.exe"
    $cs  = Get-CimInstance Win32_ComputerSystem

    Set-Service -Name W32Time -StartupType Automatic -ErrorAction Stop
    Start-Service -Name W32Time -ErrorAction SilentlyContinue

    if ($cs.PartOfDomain) {
        & $w32 /config /syncfromflags:domhier /update | Out-Null
        Write-Log 'Configured domhier'
    } else {
        & $w32 /config /syncfromflags:manual "/manualpeerlist:$NonDomainPeers" /update | Out-Null
        Write-Log "Configured manual peers $NonDomainPeers"
    }

    Restart-Service -Name W32Time -Force
    Start-Sleep -Seconds 5
    & $w32 /resync /force | Out-Null
    Start-Sleep -Seconds 10

    $peers = @(); if ($cs.PartOfDomain) { $peers += $cs.Domain }; $peers += $PublicPeer
    $offset = $null
    foreach ($p in $peers) { $offset = Get-ClockOffset -Peer $p; if ($null -ne $offset) { break } }

    if ($null -ne $offset -and [math]::Abs($offset) -gt $MaxSkewSeconds) {
        $msg = "v$ScriptVersion | FAILED | Skew still {0:N0}s after resync" -f $offset
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | REMEDIATED | W32Time reconfigured and resynced" + $(if ($null -ne $offset) { ' (offset {0:N2}s)' -f $offset } else { '' })
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
