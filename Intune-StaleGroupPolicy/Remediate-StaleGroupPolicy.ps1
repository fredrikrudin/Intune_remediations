<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-10  Stale Group Policy Refresh
  Script    : Remediate-StaleGroupPolicy.ps1
  Type      : Remediation
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  1. Checks whether a domain controller can be located (nltest /dsgetdc). If
     not, reports "no DC reachable" (exit 1) without forcing anything; the
     device is off-network.
  2. Runs "gpupdate /target:computer /force /wait:300". Computer policy only,
     so no logoff or reboot prompts are triggered.
  3. Re-reads the GP processing timestamp. Exit 0 if it is now within
     $MaxAgeDays, otherwise exit 1 and include the gpupdate exit code.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Remediate-StaleGroupPolicy'
$ScriptVersion = '1.0.2'

$MaxAgeDays = 7   # keep in sync with detection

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
    $hi = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int32]$p.StartTimeHi), 0)
    $lo = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int32]$p.StartTimeLo), 0)
    return [DateTime]::FromFileTime(([int64]$hi -shl 32) -bor [int64]$lo)
}

try {
    $domain = (Get-CimInstance Win32_ComputerSystem).Domain
    & "$env:SystemRoot\System32\nltest.exe" "/dsgetdc:$domain" 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        $msg = "v$ScriptVersion | FAILED | No DC reachable for $domain (off-network)"
        Write-Log $msg; Write-Output $msg; exit 1
    }

    $p = Start-Process -FilePath "$env:SystemRoot\System32\gpupdate.exe" `
         -ArgumentList '/target:computer','/force','/wait:300' -Wait -PassThru -WindowStyle Hidden
    Write-Log "gpupdate exit code $($p.ExitCode)"

    $last = Get-LastGPTime
    if ($last -and ((Get-Date) - $last).TotalDays -le $MaxAgeDays) {
        $msg = "v$ScriptVersion | REMEDIATED | GP refreshed $($last.ToString('yyyy-MM-dd HH:mm'))"
        Write-Log $msg; Write-Output $msg; exit 0
    }
    $msg = "v$ScriptVersion | FAILED | gpupdate exit $($p.ExitCode), timestamp not updated"
    Write-Log $msg; Write-Output $msg; exit 1
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
