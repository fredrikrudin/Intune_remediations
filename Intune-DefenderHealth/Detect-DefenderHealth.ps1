<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-05  Defender Antivirus Health (+ SCEP leftovers)
  Script    : Detect-DefenderHealth.ps1
  Type      : Detection
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  Supports the move of the "Endpoint Protection" workload to Intune.
  1. Reads Get-MpComputerStatus.
  2. Flags an issue if:
       - AMRunningMode is not "Normal" (Passive/EDR Block/SxS), unless
         $AllowPassiveMode = $true
       - AMServiceEnabled, AntivirusEnabled or RealTimeProtectionEnabled is false
       - Signatures are older than $MaxSigAgeHours
       - Tamper Protection is off (when $RequireTamper = $true)
  3. If $CheckSCEP = $true: flags a leftover "System Center Endpoint
     Protection" / "Microsoft Security Client" install (Uninstall registry,
     both 32- and 64-bit views).
  Exit 1 on issue, otherwise exit 0.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-DefenderHealth'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$MaxSigAgeHours   = 48
$RequireTamper    = $true
$AllowPassiveMode = $false
$CheckSCEP        = $true
# -----------------------------------------------------------------------------

$LogDir = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-DefenderHealth.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

function Get-SCEPInstall {
    $paths = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
             'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty $paths -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -match 'System Center( \d{4})? Endpoint Protection|Microsoft Security Client' } |
        Select-Object -First 1
}

try {
    $issues = @(); $info = @()
    try { $s = Get-MpComputerStatus -ErrorAction Stop }
    catch {
        $msg = "v$ScriptVersion | ISSUE | Defender status unavailable: $($_.Exception.Message)"
        Write-Log $msg; Write-Output $msg; exit 1
    }

    $info += "Mode=$($s.AMRunningMode)"
    if ($s.AMRunningMode -and $s.AMRunningMode -ne 'Normal' -and -not $AllowPassiveMode) { $issues += "RunningMode=$($s.AMRunningMode)" }
    if (-not $s.AMServiceEnabled)          { $issues += 'AM service disabled' }
    if (-not $s.AntivirusEnabled)          { $issues += 'AV disabled' }
    if (-not $s.RealTimeProtectionEnabled) { $issues += 'Real-time protection off' }

    $sigAge = [int]((Get-Date) - $s.AntivirusSignatureLastUpdated).TotalHours
    $info += "SigAge=${sigAge}h SigVer=$($s.AntivirusSignatureVersion)"
    if ($sigAge -gt $MaxSigAgeHours) { $issues += "Signatures ${sigAge}h old" }

    $info += "Tamper=$($s.IsTamperProtected)"
    if ($RequireTamper -and -not $s.IsTamperProtected) { $issues += 'Tamper protection off' }

    if ($CheckSCEP) {
        $scep = Get-SCEPInstall
        if ($scep) { $issues += "SCEP leftover: $($scep.DisplayName)" }
    }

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
