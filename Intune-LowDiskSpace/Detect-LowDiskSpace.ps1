<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-09  Disk Space Cleanup
  Script    : Detect-LowDiskSpace.ps1
  Type      : Detection
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  1. Reads free space on the system drive (Win32_LogicalDisk).
  2. Flags an issue if free space is below $MinFreeGB OR below
     $MinFreePercent of the disk size.
  3. Outputs free GB, free %, and total GB.
  Exit 1 on issue, otherwise exit 0.
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Detect-LowDiskSpace'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$MinFreeGB      = 10
$MinFreePercent = 10
# -----------------------------------------------------------------------------

$LogDir = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-LowDiskSpace.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

try {
    $d = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
    $freeGB  = [math]::Round($d.FreeSpace / 1GB, 1)
    $totalGB = [math]::Round($d.Size / 1GB, 1)
    $pct     = [math]::Round(($d.FreeSpace / $d.Size) * 100, 1)
    $status  = "Free=${freeGB}GB (${pct}%) of ${totalGB}GB"

    if ($freeGB -lt $MinFreeGB -or $pct -lt $MinFreePercent) {
        $msg = "v$ScriptVersion | ISSUE | Low disk space: $status"
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | OK | $status"
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
