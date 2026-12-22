<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-03  Hybrid Join / PRT Health  (DETECTION ONLY)
  Script    : Detect-HybridJoinPRT.ps1
  Type      : Detection (no remediation script - report only)
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : LOGGED-ON USER ("Run this script using the logged-on
              credentials" = Yes) | 64-bit PowerShell: Yes
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  The Primary Refresh Token (PRT) is per user. That is why this script must
  run in user context.
  1. Runs "dsregcmd /status" and parses the key fields.
  2. Flags an issue if:
       - AzureAdJoined   != YES
       - DomainJoined    != YES   (only when $RequireDomainJoin = $true)
       - AzureAdPrt      != YES   (user has no valid PRT -> SSO/CA problems)
       - DeviceAuthStatus is present and != SUCCESS (device object
         disabled or deleted in Entra ID)
  3. Outputs a compact status line, for example
     "AADJ=YES DJ=YES PRT=YES Auth=SUCCESS Tenant=...".
  Exit 1 on issue, otherwise exit 0. No remediation: fixing join or PRT state
  is a service-desk action (dsregcmd /leave + rejoin, device re-sync).
  NOTE: dsregcmd labels are English on all OS languages.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-HybridJoinPRT'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$RequireDomainJoin = $true   # set $false for Entra-joined-only (cloud native) devices
# -----------------------------------------------------------------------------

# User context: log to the user's temp folder
$LogDir = Join-Path $env:TEMP 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-HybridJoinPRT.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

try {
    $out = & "$env:SystemRoot\System32\dsregcmd.exe" /status 2>&1
    function Get-DsregValue([string]$Name) {
        $m = $out | Select-String -Pattern ('^\s*{0}\s*:\s*(.+?)\s*$' -f [regex]::Escape($Name)) | Select-Object -First 1
        if ($m) { return $m.Matches[0].Groups[1].Value } else { return $null }
    }

    $aadj   = Get-DsregValue 'AzureAdJoined'
    $dj     = Get-DsregValue 'DomainJoined'
    $prt    = Get-DsregValue 'AzureAdPrt'
    $auth   = Get-DsregValue 'DeviceAuthStatus'
    $tenant = Get-DsregValue 'TenantName'

    $issues = @()
    if ($aadj -ne 'YES') { $issues += 'Not Entra joined' }
    if ($RequireDomainJoin -and $dj -ne 'YES') { $issues += 'Not domain joined' }
    if ($prt -ne 'YES') { $issues += 'No PRT for user' }
    if ($auth -and $auth -ne 'SUCCESS') { $issues += "DeviceAuthStatus=$auth" }

    $status = "AADJ=$aadj DJ=$dj PRT=$prt Auth=$auth Tenant=$tenant User=$env:USERNAME"
    if ($issues.Count -gt 0) {
        $msg = "v$ScriptVersion | ISSUE | " + ($issues -join '; ') + " | $status"
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | OK | $status"
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
