<#
.SYNOPSIS
    Intune Remediation - DETECTION: Stale user profiles and leftover files on shared PCs.

.DESCRIPTION
    Reports non-compliant (exit 1) when the device has any of:
      - User profiles not used for more than $MaxProfileAgeDays days
      - Orphaned folders in C:\Users with no ProfileList entry
      - Orphaned / .bak ProfileList registry entries
      - TEMP profile folders (C:\Users\TEMP*)
      - Files in C:\Windows\Temp older than $MaxTempAgeDays days
    Makes NO changes.

    Profile age comes from the LocalProfileUnloadTime/LoadTime values in ProfileList,
    NOT Win32_UserProfile.LastUseTime or NTUSER.DAT timestamps, which are routinely
    bumped by AV scans, Windows Update and indexing and make every profile look "fresh".

.NOTES
    Free to use - no guarantees given
    Source: https://github.com/fredrikrudin/Intune_remediations
    Version   : 1.0.1
    Date      : 2026-11-25
    Run as    : SYSTEM, 64-bit PowerShell
    Pair with : Remediate-StaleProfiles.ps1 (keep the CONFIG block identical in both)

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

$ErrorActionPreference = 'Stop'
$ProfileListKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
$UsersRoot      = Join-Path $env:SystemDrive 'Users'
$Cutoff         = (Get-Date).AddDays(-$MaxProfileAgeDays)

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
    # Fallback (less reliable): NTUSER.DAT timestamp
    $nt = Join-Path $Path 'NTUSER.DAT'
    if (Test-Path -LiteralPath $nt) { return (Get-Item -LiteralPath $nt -Force).LastWriteTime }
    return $null
}

try {
    $findings = [System.Collections.Generic.List[string]]::new()

    # 1. Stale profiles (domain S-1-5-21-* and Entra ID S-1-12-1-*)
    $profiles = Get-CimInstance -ClassName Win32_UserProfile |
        Where-Object { -not $_.Special -and $_.SID -match '^S-1-(5-21|12-1)-' }

    foreach ($p in $profiles) {
        $name = Split-Path $p.LocalPath -Leaf
        if ($p.Loaded -or $p.SID -match '-500$' -or (Test-Excluded $name)) { continue }
        $last = Get-ProfileLastUse $p.SID $p.LocalPath
        if ($last -and $last -lt $Cutoff) {
            $findings.Add("Stale:$name($([int]((Get-Date) - $last).TotalDays)d)")
        }
    }

    # 2. ProfileList entries: .bak keys and entries whose folder is gone
    $knownPaths = @{}
    foreach ($key in Get-ChildItem $ProfileListKey) {
        $sid  = $key.PSChildName
        if ($sid -notmatch '^S-1-(5-21|12-1)-') { continue }
        $path = (Get-ItemProperty $key.PSPath -ErrorAction SilentlyContinue).ProfileImagePath
        if ($path) { $knownPaths[$path.ToLower()] = $true }
        $loaded = Test-Path -LiteralPath ("Registry::HKEY_USERS\" + ($sid -replace '\.bak$', ''))
        if ($loaded) { continue }   # remediation will not touch it while in use
        if ($sid -like '*.bak') { $findings.Add("BakKey:$sid"); continue }
        if ($path -and -not (Test-Path -LiteralPath $path)) { $findings.Add("OrphanKey:$(Split-Path $path -Leaf)") }
    }

    # 3. Orphan folders and TEMP profiles in C:\Users
    foreach ($dir in Get-ChildItem -LiteralPath $UsersRoot -Directory -Force -ErrorAction SilentlyContinue) {
        if (Test-Excluded $dir.Name) { continue }
        if ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        if ($knownPaths.ContainsKey($dir.FullName.ToLower())) { continue }
        $nt = Join-Path $dir.FullName 'NTUSER.DAT'
        if (Test-Path -LiteralPath $nt) {
            try { $s = [IO.File]::Open($nt, 'Open', 'Read', 'None'); $s.Close() } catch { continue }  # in use
        }
        if ($dir.Name -like 'TEMP*') { $findings.Add("TempProfile:$($dir.Name)"); continue }
        if ($dir.LastWriteTime -lt $Cutoff) { $findings.Add("OrphanFolder:$($dir.Name)") }
    }

    # 4. Old files in C:\Windows\Temp
    if ($CleanWindowsTemp) {
        $tempCut = (Get-Date).AddDays(-$MaxTempAgeDays)
        $old = @(Get-ChildItem -LiteralPath "$env:SystemRoot\Temp" -File -Recurse -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt $tempCut })
        if ($old.Count -gt 0) {
            $mb = [math]::Round(($old | Measure-Object Length -Sum).Sum / 1MB, 1)
            $findings.Add("WinTemp:$($old.Count)files/${mb}MB")
        }
    }

    if ($findings.Count -gt 0) {
        $msg = "NonCompliant [$($findings.Count)]: " + ($findings -join '; ')
        if ($msg.Length -gt 2000) { $msg = $msg.Substring(0, 1997) + '...' }
        Write-Output $msg
        exit 1
    }
    Write-Output "Compliant: no stale profiles or leftovers (threshold $MaxProfileAgeDays d)"
    exit 0
}
catch {
    Write-Output "Detection error: $($_.Exception.Message)"
    exit 1
}
