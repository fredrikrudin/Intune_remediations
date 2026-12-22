<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-11  Time Sync Health
  Script    : Detect-TimeSyncHealth.ps1
  Type      : Detection
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  Clock skew breaks Kerberos (5 min tolerance), Entra token validation and
  certificate checks.
  1. Flags an issue if the W32Time service is missing or Disabled.
  2. Measures the actual clock offset with
     "w32tm /stripchart /dataonly /samples:1" against a reference:
       - Domain joined: the domain name (resolves to a DC), falling back to
         $PublicPeer if no DC is reachable.
       - Not domain joined: $PublicPeer.
     The parser accepts both "." and "," as the decimal separator, so it works
     on Swedish and English OS locales.
  3. Flags an issue if |offset| > $MaxSkewSeconds.
  4. If no reference can be reached, reports "unmeasured" and exits 0. Network
     problems are not treated as time problems.
  Exit 1 on issue, otherwise exit 0.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-TimeSyncHealth'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$MaxSkewSeconds = 60
$PublicPeer     = 'time.windows.com'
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
    $issues = @()
    $svc = Get-Service -Name W32Time -ErrorAction SilentlyContinue
    if (-not $svc) { $issues += 'W32Time missing' }
    elseif ($svc.StartType -eq 'Disabled') { $issues += 'W32Time Disabled' }

    $cs = Get-CimInstance Win32_ComputerSystem
    $peers = @()
    if ($cs.PartOfDomain) { $peers += $cs.Domain }
    $peers += $PublicPeer

    $offset = $null; $usedPeer = $null
    foreach ($p in $peers) {
        $offset = Get-ClockOffset -Peer $p
        if ($null -ne $offset) { $usedPeer = $p; break }
    }

    if ($null -eq $offset) {
        $info = 'Offset unmeasured (no reference reachable)'
    } else {
        $info = 'Offset={0:N2}s vs {1}' -f $offset, $usedPeer
        if ([math]::Abs($offset) -gt $MaxSkewSeconds) { $issues += ('Clock skew {0:N0}s' -f $offset) }
    }

    if ($issues.Count -gt 0) {
        $msg = "v$ScriptVersion | ISSUE | " + ($issues -join '; ') + " | $info"
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | OK | $info"
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
