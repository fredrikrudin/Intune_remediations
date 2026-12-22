<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-05  Defender Antivirus Health (+ SCEP leftovers)
  Script    : Remediate-DefenderHealth.ps1
  Type      : Remediation
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  1. Starts the WinDefend service if it is stopped.
  2. Updates signatures with Update-MpSignature; falls back to
     "MpCmdRun.exe -SignatureUpdate -MMPC" (direct from Microsoft) if WSUS/DO
     sources fail.
  3. If real-time protection is off: tries Set-MpPreference
     -DisableRealtimeMonitoring $false. If Intune policy or Tamper
     Protection controls it, this may be rejected; that is logged.
  4. If $RemoveSCEP = $true and the SCEP / Microsoft Security Client setup
     is present, runs "Setup.exe /x /s /disableslowdown".
     IMPORTANT: Only enable this after the Endpoint Protection workload has
     moved and the ConfigMgr client setting "Manage Endpoint Protection
     client" is No. Otherwise ConfigMgr reinstalls it.
  5. Tamper Protection is NOT changed (it can only be set from the tenant).
     It is reported only.
  6. Re-checks; exit 0 if AV/RTP/signatures are healthy, otherwise exit 1.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Remediate-DefenderHealth'
$ScriptVersion = '1.0.2'

# ---- Configuration (keep in sync with detection) ----------------------------
$MaxSigAgeHours = 48
$RemoveSCEP     = $true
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

try {
    $actions = @()

    # 1. Service
    $svc = Get-Service -Name WinDefend -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Running') {
        try { Start-Service WinDefend -ErrorAction Stop; $actions += 'WinDefend started' }
        catch { Write-Log "WinDefend start failed: $($_.Exception.Message)" }
    }

    $s = Get-MpComputerStatus -ErrorAction Stop

    # 2. Signatures
    if (((Get-Date) - $s.AntivirusSignatureLastUpdated).TotalHours -gt $MaxSigAgeHours) {
        try { Update-MpSignature -ErrorAction Stop; $actions += 'Signatures updated' }
        catch {
            Write-Log "Update-MpSignature failed: $($_.Exception.Message) - trying MMPC"
            $mpcmd = Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe'
            if (Test-Path $mpcmd) {
                $p = Start-Process -FilePath $mpcmd -ArgumentList '-SignatureUpdate','-MMPC' -Wait -PassThru -WindowStyle Hidden
                $actions += "MMPC update exit=$($p.ExitCode)"
            }
        }
    }

    # 3. Real-time protection
    if (-not $s.RealTimeProtectionEnabled) {
        try { Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop; $actions += 'RTP enable requested' }
        catch { Write-Log "RTP enable failed: $($_.Exception.Message)" }
    }

    # 4. SCEP removal
    if ($RemoveSCEP) {
        $setup = Join-Path $env:ProgramFiles 'Microsoft Security Client\Setup.exe'
        if (Test-Path $setup) {
            $p = Start-Process -FilePath $setup -ArgumentList '/x','/s','/disableslowdown' -Wait -PassThru -WindowStyle Hidden
            $actions += "SCEP uninstall exit=$($p.ExitCode)"
        }
    }

    # 5/6. Re-check
    Start-Sleep -Seconds 10
    $s = Get-MpComputerStatus -ErrorAction Stop
    $remaining = @()
    if (-not $s.AntivirusEnabled)          { $remaining += 'AV disabled' }
    if (-not $s.RealTimeProtectionEnabled) { $remaining += 'RTP off' }
    if (((Get-Date) - $s.AntivirusSignatureLastUpdated).TotalHours -gt $MaxSigAgeHours) { $remaining += 'Signatures still old' }
    if (-not $s.IsTamperProtected)         { $remaining += 'Tamper off (tenant setting)' }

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
