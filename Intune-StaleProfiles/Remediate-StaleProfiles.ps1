<#
.SYNOPSIS
    Intune Remediation - REMEDIATION: Remove stale user profiles and leftover files on shared PCs.

.DESCRIPTION
    1. Deletes profiles not used for more than $MaxProfileAgeDays days (via Win32_UserProfile,
       which removes both the folder and the ProfileList entry), with a folder/registry fallback.
    2. Removes .bak and orphaned ProfileList registry entries.
    3. Removes orphaned folders and unused TEMP profile folders in C:\Users.
    4. Removes files in C:\Windows\Temp older than $MaxTempAgeDays days.

    Never touches: loaded profiles, special/system profiles, the built-in Administrator (*-500),
    or anything matching $ExcludedUsers.

    $DryRun = $true logs what WOULD be removed without changing anything. Pilot with it first,
    review the log, then set it to $false.

.NOTES
    Free to use - no guarantees given
    Source: https://github.com/fredrikrudin/Intune_remediations
    Version   : 1.0.1
    Date      : 2026-11-25
    Run as    : SYSTEM, 64-bit PowerShell
    Log       : C:\ProgramData\IntuneRemediations\Logs\Intune-StaleProfiles.log
    Pair with : Detect-StaleProfiles.ps1 (keep the CONFIG block identical in both)

    Change log
    1.0.1  2026-12-22  Company name removed: neutral names and paths.
    1.0.0  2026-11-25  Initial version
#>

#region ---------------- CONFIG (keep identical in detection + remediation) ----------------
$MaxProfileAgeDays = 30          # Profiles unused longer than this are stale
$MaxTempAgeDays    = 7           # C:\Windows\Temp files older than this are removed
$ExcludedUsers     = @(          # Folder names (C:\Users\<name>) never touched. Wildcards allowed.
    'Administrator', 'Public', 'Default', 'Default User', 'All Users',
    'defaultuser*', 'WDAGUtilityAccount', 'svc_*'
)
$CleanWindowsTemp  = $true
#endregion -----------------------------------------------------------------------------------

#region ---------------- REMEDIATION-ONLY SETTINGS ----------------
$DryRun             = $true      # <-- set to $false after piloting
$MaxDeletesPerRun   = 25         # Safety cap (protects against e.g. a bad clock marking everything stale)
#endregion ----------------------------------------------------------

$ErrorActionPreference = 'Stop'
$ProfileListKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
$UsersRoot      = Join-Path $env:SystemDrive 'Users'
$Cutoff         = (Get-Date).AddDays(-$MaxProfileAgeDays)
$LogDir         = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile        = Join-Path $LogDir 'Intune-StaleProfiles.log'
$Script:Deleted = 0
$Script:Failed  = 0
$Script:FreedMB = 0

#region ---------------- Helpers ----------------
function Write-Log([string]$Message, [string]$Level = 'INFO') {
    $line = '{0} [{1}] {2}{3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $(if ($DryRun) { '[DRYRUN] ' }), $Message
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        # Simple rotation at 5 MB
        if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 5MB) {
            Move-Item $LogFile "$LogFile.old" -Force
        }
        Add-Content -Path $LogFile -Value $line -Encoding UTF8
    } catch { }
}

function Test-Excluded([string]$Name) {
    foreach ($p in $ExcludedUsers) { if ($Name -like $p) { return $true } }
    return $false
}

function ConvertFrom-HighLow($High, $Low) {
    if ($null -eq $High -or $null -eq $Low) { return $null }
    $h = [int64]$High; if ($h -lt 0) { $h += 4294967296 }
    $l = [int64]$Low;  if ($l -lt 0) { $l += 4294967296 }
    $ft = ($h * 4294967296) + $l
    if ($ft -le 0) { return $null }
    try { return [DateTime]::FromFileTime($ft) } catch { return $null }
}

function Get-ProfileLastUse([string]$Sid, [string]$Path) {
    $k = Get-ItemProperty -Path (Join-Path $ProfileListKey $Sid) -ErrorAction SilentlyContinue
    $times = @(
        (ConvertFrom-HighLow $k.LocalProfileUnloadTimeHigh $k.LocalProfileUnloadTimeLow),
        (ConvertFrom-HighLow $k.LocalProfileLoadTimeHigh   $k.LocalProfileLoadTimeLow)
    ) | Where-Object { $_ }
    if ($times) { return ($times | Measure-Object -Maximum).Maximum }
    $nt = Join-Path $Path 'NTUSER.DAT'
    if (Test-Path -LiteralPath $nt) { return (Get-Item -LiteralPath $nt -Force).LastWriteTime }
    return $null
}

function Test-HiveLoaded([string]$Sid) {
    return Test-Path -LiteralPath ("Registry::HKEY_USERS\" + ($Sid -replace '\.bak$', ''))
}

function Test-FileLocked([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try { $s = [IO.File]::Open($Path, 'Open', 'Read', 'None'); $s.Close(); return $false }
    catch { return $true }
}

function Get-FolderSizeMB([string]$Path) {
    try {
        $sum = (Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue |
                Measure-Object Length -Sum).Sum
        return [math]::Round($sum / 1MB, 1)
    } catch { return 0 }
}

function Remove-FolderRobust([string]$Path) {
    # Handles long paths, read-only files and reparse points. robocopy /MIR from an empty dir
    # deletes content without following junctions (AppData\Local\Application Data etc.).
    if (-not (Test-Path -LiteralPath $Path)) { return $true }
    $ErrorActionPreference = 'Continue'   # PS 5.1 turns native stderr into terminating errors under 'Stop'
    $empty = Join-Path $env:TEMP ("empty_" + [guid]::NewGuid().ToString('N'))
    New-Item -Path $empty -ItemType Directory -Force | Out-Null
    try {
        & robocopy.exe $empty $Path /MIR /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
        if (Test-Path -LiteralPath $Path) {
            & cmd.exe /c "rd /s /q `"\\?\$Path`"" 2>$null | Out-Null
        }
        if (Test-Path -LiteralPath $Path) {
            # Last resort: take ownership and retry
            & takeown.exe /F $Path /R /A /D Y 2>$null | Out-Null
            & icacls.exe $Path /grant '*S-1-5-32-544:(OI)(CI)F' /T /C /Q 2>$null | Out-Null
            & cmd.exe /c "rd /s /q `"\\?\$Path`"" 2>$null | Out-Null
        }
    } finally {
        Remove-Item -LiteralPath $empty -Force -ErrorAction SilentlyContinue
    }
    return -not (Test-Path -LiteralPath $Path)
}

function Test-CapReached {
    if ($Script:Deleted -ge $MaxDeletesPerRun) {
        Write-Log "Safety cap of $MaxDeletesPerRun deletions reached - stopping. Remaining items handled next run." 'WARN'
        return $true
    }
    return $false
}
#endregion

try {
    Write-Log "===== Start (v1.0.1) | MaxProfileAge=$MaxProfileAgeDays d | Cutoff=$($Cutoff.ToString('yyyy-MM-dd')) ====="

    # ---------- 1. Stale profiles ----------
    $profiles = Get-CimInstance -ClassName Win32_UserProfile |
        Where-Object { -not $_.Special -and $_.SID -match '^S-1-(5-21|12-1)-' }

    foreach ($p in $profiles) {
        if (Test-CapReached) { break }
        $name = Split-Path $p.LocalPath -Leaf
        if ($p.Loaded)               { Write-Log "Skip $name - loaded";   continue }
        if ($p.SID -match '-500$')   { Write-Log "Skip $name - built-in Administrator"; continue }
        if (Test-Excluded $name)     { Write-Log "Skip $name - excluded"; continue }

        $last = Get-ProfileLastUse $p.SID $p.LocalPath
        if (-not $last) { Write-Log "Skip $name - last use unknown" 'WARN'; continue }
        if ($last -ge $Cutoff) { continue }

        $age  = [int]((Get-Date) - $last).TotalDays
        $size = Get-FolderSizeMB $p.LocalPath
        Write-Log "Removing profile $name ($($p.SID)) last used $($last.ToString('yyyy-MM-dd')) [$age d], $size MB"
        if ($DryRun) { $Script:Deleted++; $Script:FreedMB += $size; continue }

        try {
            Remove-CimInstance -InputObject $p -ErrorAction Stop
            $Script:Deleted++; $Script:FreedMB += $size
            Write-Log "Removed $name via Win32_UserProfile"
        } catch {
            Write-Log "Win32_UserProfile delete failed for ${name}: $($_.Exception.Message) - using fallback" 'WARN'
            $ok = Remove-FolderRobust $p.LocalPath
            if ($ok) {
                Remove-Item -Path (Join-Path $ProfileListKey $p.SID) -Recurse -Force -ErrorAction SilentlyContinue
                $Script:Deleted++; $Script:FreedMB += $size
                Write-Log "Removed $name via fallback"
            } else {
                $Script:Failed++
                Write-Log "FAILED to remove $name" 'ERROR'
            }
        }
    }

    # ---------- 2. ProfileList: .bak and orphaned entries ----------
    $knownPaths = @{}
    foreach ($key in Get-ChildItem $ProfileListKey) {
        $sid  = $key.PSChildName
        if ($sid -notmatch '^S-1-(5-21|12-1)-') { continue }
        $path = (Get-ItemProperty $key.PSPath -ErrorAction SilentlyContinue).ProfileImagePath

        $isBak    = $sid -like '*.bak'
        $isOrphan = $path -and -not (Test-Path -LiteralPath $path)

        if (($isBak -or $isOrphan) -and -not (Test-HiveLoaded $sid)) {
            Write-Log "Removing ProfileList entry $sid ($(if ($isBak) {'.bak'} else {'folder missing'}): $path)"
            if (-not $DryRun) {
                try { Remove-Item -Path $key.PSPath -Recurse -Force; $Script:Deleted++ }
                catch { $Script:Failed++; Write-Log "FAILED removing key ${sid}: $($_.Exception.Message)" 'ERROR' }
            }
            continue   # a removed key no longer protects its folder
        }
        if ($path) { $knownPaths[$path.ToLower()] = $true }
    }

    # ---------- 3. Orphan folders and TEMP profiles ----------
    foreach ($dir in Get-ChildItem -LiteralPath $UsersRoot -Directory -Force -ErrorAction SilentlyContinue) {
        if (Test-CapReached) { break }
        if (Test-Excluded $dir.Name) { continue }
        if ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        if ($knownPaths.ContainsKey($dir.FullName.ToLower())) { continue }

        $isTemp = $dir.Name -like 'TEMP*'
        if (-not $isTemp -and $dir.LastWriteTime -ge $Cutoff) { continue }

        # A TEMP profile in use has a locked NTUSER.DAT - never touch it
        if (Test-FileLocked (Join-Path $dir.FullName 'NTUSER.DAT')) {
            Write-Log "Skip $($dir.Name) - NTUSER.DAT in use"; continue
        }

        $size = Get-FolderSizeMB $dir.FullName
        Write-Log "Removing $(if ($isTemp) {'TEMP profile'} else {'orphan folder'}) $($dir.FullName), $size MB"
        if ($DryRun) { $Script:Deleted++; $Script:FreedMB += $size; continue }

        if (Remove-FolderRobust $dir.FullName) { $Script:Deleted++; $Script:FreedMB += $size }
        else { $Script:Failed++; Write-Log "FAILED removing $($dir.FullName)" 'ERROR' }
    }

    # ---------- 4. C:\Windows\Temp ----------
    if ($CleanWindowsTemp) {
        $tempCut = (Get-Date).AddDays(-$MaxTempAgeDays)
        $tempRoot = "$env:SystemRoot\Temp"
        $old = @(Get-ChildItem -LiteralPath $tempRoot -File -Recurse -Force -ErrorAction SilentlyContinue |
                 Where-Object { $_.LastWriteTime -lt $tempCut })
        $tempMB = [math]::Round(($old | Measure-Object Length -Sum).Sum / 1MB, 1)
        $removed = 0
        if (-not $DryRun) {
            foreach ($f in $old) {
                try { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $removed++ } catch { }  # in-use files are skipped
            }
            # Remove now-empty subfolders older than the cutoff
            Get-ChildItem -LiteralPath $tempRoot -Directory -Recurse -Force -ErrorAction SilentlyContinue |
                Sort-Object { $_.FullName.Length } -Descending |
                Where-Object { $_.LastWriteTime -lt $tempCut -and -not (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue) } |
                ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
        } else { $removed = $old.Count }
        $Script:FreedMB += $tempMB
        Write-Log "Windows\Temp: removed $removed of $($old.Count) files older than $MaxTempAgeDays d (~$tempMB MB)"
    }

    $summary = "{0}Removed {1} item(s), ~{2} MB freed, {3} failure(s). Log: {4}" -f `
        $(if ($DryRun) { 'DRYRUN - would have: ' }), $Script:Deleted, [math]::Round($Script:FreedMB, 0), $Script:Failed, $LogFile
    Write-Log "===== Done: $summary ====="
    Write-Output $summary
    if ($Script:Failed -gt 0) { exit 1 } else { exit 0 }
}
catch {
    Write-Log "Unhandled error: $($_.Exception.Message)" 'ERROR'
    Write-Output "Remediation error: $($_.Exception.Message)"
    exit 1
}
