<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-07  Microsoft 365 Apps (Click-to-Run) Update Health
  Script    : Detect-OfficeC2RUpdateHealth.ps1
  Type      : Detection
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  Supports the move of the "Office Click-to-Run apps" workload to Intune.
  1. Exits OK if Click-to-Run is not installed.
  2. Flags OfficeMgmtCOM = 1 under
     HKLM\SOFTWARE\Policies\Microsoft\office\16.0\common\officeupdate.
     ConfigMgr sets this value; it makes Office wait for ConfigMgr to deliver
     updates and blocks CDN / Intune-driven updates.
  3. Flags ClickToRunSvc if it is not Running.
  4. If $DesiredChannel is set: resolves the effective channel (UpdateChannel,
     falling back to CDNBaseUrl) from its CDN GUID and flags a mismatch.
     Leave $DesiredChannel empty for report-only.
  Valid channel names: Current, MonthlyEnterprise, SemiAnnual,
  SemiAnnualPreview, CurrentPreview, BetaChannel.
  Exit 1 on issue, otherwise exit 0.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-OfficeC2RUpdateHealth'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$CheckOfficeMgmtCOM = $true
$DesiredChannel     = ''      # e.g. 'MonthlyEnterprise'. Empty = report only.
# -----------------------------------------------------------------------------

$ChannelMap = @{
    '492350f6-3a01-4f97-b9c0-c7c6ddf67d60' = 'Current'
    '55336b82-a18d-4dd6-b5f6-9e5095c314a6' = 'MonthlyEnterprise'
    '7ffbc6bf-bc32-4f92-8982-f9dd17fd3114' = 'SemiAnnual'
    'b8f9b850-328d-4355-9145-c59439a0c4cf' = 'SemiAnnualPreview'
    '64256afe-f5d9-4f86-8936-8840a6a4f5be' = 'CurrentPreview'
    '5440fd1f-7ecb-4221-8110-145efaa6372f' = 'BetaChannel'
}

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

function Get-OfficeChannel {
    $cfg = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -ErrorAction SilentlyContinue
    $url = if ($cfg.UpdateChannel) { $cfg.UpdateChannel } else { $cfg.CDNBaseUrl }
    if ($url -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') {
        $g = $Matches[1].ToLower()
        if ($ChannelMap.ContainsKey($g)) { return $ChannelMap[$g] } else { return "Unknown($g)" }
    }
    return 'Unknown'
}

try {
    if (-not (Test-Path 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration')) {
        $msg = "v$ScriptVersion | OK | Click-to-Run not installed"
        Write-Log $msg; Write-Output $msg; exit 0
    }
    $issues = @(); $info = @()
    $cfg = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration'
    $info += "Version=$($cfg.VersionToReport)"

    if ($CheckOfficeMgmtCOM) {
        $pol = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\officeupdate' -ErrorAction SilentlyContinue
        if ($pol.OfficeMgmtCOM -eq 1) { $issues += 'OfficeMgmtCOM=1 (ConfigMgr controls updates)' }
    }

    $svc = Get-Service -Name ClickToRunSvc -ErrorAction SilentlyContinue
    if (-not $svc -or $svc.Status -ne 'Running') { $issues += "ClickToRunSvc $($svc.Status)" }

    $channel = Get-OfficeChannel
    $info += "Channel=$channel"
    if ($DesiredChannel -and $channel -ne $DesiredChannel) { $issues += "Channel $channel (want $DesiredChannel)" }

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
