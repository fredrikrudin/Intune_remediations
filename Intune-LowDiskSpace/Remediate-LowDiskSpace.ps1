<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-09  Disk Space Cleanup
  Script    : Remediate-LowDiskSpace.ps1
  Type      : Remediation
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : SYSTEM | 64-bit PowerShell: Yes | Signature check: per tenant policy
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  Cleans only system caches and temp data. It NEVER touches user documents,
  Downloads, Desktop, OneDrive or the Recycle Bin.
  1. C:\Windows\Temp - files older than $TempAgeDays days.
  2. Each user profile's AppData\Local\Temp - files older than $TempAgeDays.
  3. SoftwareDistribution\Download - stops wuauserv/BITS, clears the folder,
     restarts the services.
  4. Delivery Optimization cache (Delete-DeliveryOptimizationCache).
  5. Windows Error Reporting archive and queue.
  6. ConfigMgr cache:
       - Client installed: deletes cache items not referenced for
         $CcmCacheAgeDays days through the UIResource.UIResourceMgr COM API.
       - Client removed: deletes the leftover C:\Windows\ccmcache folder.
  7. Logs the space freed, then re-checks against the same thresholds as the
     detection. Exit 0 if above the thresholds, otherwise exit 1 (user data
     is the likely cause; needs manual follow-up).
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Remediate-LowDiskSpace'
$ScriptVersion = '1.0.2'

# ---- Configuration (keep thresholds in sync with detection) -----------------
$MinFreeGB       = 10
$MinFreePercent  = 10
$TempAgeDays     = 7
$CcmCacheAgeDays = 14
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

function Get-FreeBytes { (Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'").FreeSpace }

function Remove-OldFiles {
    param([string]$Path, [int]$Days)
    if (-not (Test-Path $Path)) { return }
    $cutoff = (Get-Date).AddDays(-$Days)
    Get-ChildItem -Path $Path -Recurse -Force -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt $cutoff } |
        Remove-Item -Force -ErrorAction SilentlyContinue
    # remove empty sub-folders (deepest first)
    Get-ChildItem -Path $Path -Recurse -Force -Directory -ErrorAction SilentlyContinue |
        Sort-Object { $_.FullName.Length } -Descending |
        Where-Object { -not (Get-ChildItem $_.FullName -Force -ErrorAction SilentlyContinue) } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}

try {
    $before = Get-FreeBytes

    # 1. Windows temp
    Remove-OldFiles -Path (Join-Path $env:SystemRoot 'Temp') -Days $TempAgeDays

    # 2. User temp folders
    $profiles = Get-CimInstance Win32_UserProfile -Filter 'Special=False' -ErrorAction SilentlyContinue
    foreach ($p in $profiles) { Remove-OldFiles -Path (Join-Path $p.LocalPath 'AppData\Local\Temp') -Days $TempAgeDays }

    # 3. Windows Update download cache
    try {
        Stop-Service -Name wuauserv, bits -Force -ErrorAction Stop
        Get-ChildItem (Join-Path $env:SystemRoot 'SoftwareDistribution\Download') -Force -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    } catch { Write-Log "WU cache cleanup: $($_.Exception.Message)" }
    finally { Start-Service -Name bits, wuauserv -ErrorAction SilentlyContinue }

    # 4. Delivery Optimization
    try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop } catch { Write-Log "DO cache: $($_.Exception.Message)" }

    # 5. WER
    foreach ($w in 'ReportArchive','ReportQueue') {
        Remove-OldFiles -Path (Join-Path $env:ProgramData "Microsoft\Windows\WER\$w") -Days 0
    }

    # 6. ConfigMgr cache
    if (Get-Service -Name CcmExec -ErrorAction SilentlyContinue) {
        try {
            $ui    = New-Object -ComObject UIResource.UIResourceMgr
            $cache = $ui.GetCacheInfo()
            $cut   = (Get-Date).AddDays(-$CcmCacheAgeDays)
            $cache.GetCacheElements() | Where-Object { [datetime]$_.LastReferenceTime -lt $cut } |
                ForEach-Object { try { $cache.DeleteCacheElement($_.CacheElementID) } catch { } }
        } catch { Write-Log "ccmcache API: $($_.Exception.Message)" }
    } else {
        $cc = Join-Path $env:SystemRoot 'ccmcache'
        if (Test-Path $cc) { Remove-Item $cc -Recurse -Force -ErrorAction SilentlyContinue; Write-Log 'Leftover ccmcache removed' }
    }

    # 7. Result
    $after  = Get-FreeBytes
    $freed  = [math]::Round(($after - $before) / 1GB, 2)
    $d      = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
    $freeGB = [math]::Round($d.FreeSpace / 1GB, 1)
    $pct    = [math]::Round(($d.FreeSpace / $d.Size) * 100, 1)

    if ($freeGB -lt $MinFreeGB -or $pct -lt $MinFreePercent) {
        $msg = "v$ScriptVersion | FAILED | Freed ${freed}GB but still ${freeGB}GB (${pct}%) free - check user data"
        Write-Log $msg; Write-Output $msg; exit 1
    }
    $msg = "v$ScriptVersion | REMEDIATED | Freed ${freed}GB, now ${freeGB}GB (${pct}%) free"
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | ERROR | $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
