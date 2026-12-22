<#
.SYNOPSIS
    Intune Remediation - Detect Oracle Java (detection only).

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Inventories Oracle Java (JRE/JDK) on the client and reports the result in
    Intune ("Pre-remediation detection output").

    Sources:
      1. Uninstall registry (HKLM 64-bit, HKLM 32-bit/WOW6432Node and loaded
         user hives) where Publisher = Oracle and DisplayName looks like Java.
      2. java.exe on disk (<JAVA_HOME>\bin\java.exe) where the file's
         CompanyName = Oracle, plus the JDK/JRE "release" file
         (JAVA_VERSION, OS_ARCH, IMPLEMENTOR, BUILD_TYPE).

    Hits from both sources are merged on install folder.

    Build classification (from the "release" file):
      commercial = Oracle JDK/JRE (BUILD_TYPE="commercial") - license relevant
      openjdk?   = Oracle as implementor but no commercial flag (likely Oracle OpenJDK build)
      unknown    = no release file found

    Output format (parsed by Get-OracleJavaReport.ps1):
      OK: No Oracle Java found
      FOUND <n> || <Name> | <Version> | <Arch> | <Build> | <Path> || ...

    Exit codes:
      0 = no Oracle Java found      -> "Without issues"
      1 = Oracle Java found / error -> "With issues"

    Local log : %ProgramData%\IntuneRemediations\Logs\Intune-OracleJava.log
    Local JSON: %ProgramData%\IntuneRemediations\Logs\Intune-OracleJava.json

.NOTES
    Name      : Detect-OracleJava.ps1
    Package   : Intune-OracleJava
    Version   : 1.1.1
    Date      : 2026-12-03
    Run as    : SYSTEM, 64-bit PowerShell
    License   : Free to use - no guarantees given

    Changelog :
      1.0.0  2026-12-03  First version.
      1.1.0  2026-12-03  Exclusions ($ExcludeNamePattern/$ExcludePathPattern), shared with Remediate-OracleJava.ps1.
      1.1.1  2026-12-22  Company name removed: neutral names and paths.
#>

[CmdletBinding()]
param()

#region ---- Configuration ----------------------------------------------------
$ScriptVersion = '1.1.1'
$DeepScan      = $false   # $true = also scan all of Program Files (x64/x86) and top-level folders on the system drive (slower, finds bundled JREs)
# Exclusions (regex, '' = none). KEEP IN SYNC with Remediate-OracleJava.ps1.
# Example: $ExcludePathPattern = '\\SomeVendor\\App\\jre'
$ExcludeNamePattern = ''
$ExcludePathPattern = ''
$MaxOutput     = 2000     # Intune keeps max 2048 characters of output
$LogDir        = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile       = Join-Path $LogDir 'Intune-OracleJava.log'
$JsonFile      = Join-Path $LogDir 'Intune-OracleJava.json'
#endregion

#region ---- Helpers ------------------------------------------------------------
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) {
            New-Item -Path $LogDir -ItemType Directory -Force | Out-Null
        }
        if ((Test-Path -LiteralPath $LogFile) -and ((Get-Item -LiteralPath $LogFile).Length -gt 1MB)) {
            Move-Item -LiteralPath $LogFile -Destination "$LogFile.old" -Force
        }
        $line = '{0} [Detect v{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptVersion, $Message
        Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
    } catch { }
}

function Get-NormalizedPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    $p = $Path.Trim().Trim('"').TrimEnd('\')
    if ($p -match '\\bin$') { $p = $p.Substring(0, $p.Length - 4) }
    return $p.ToLowerInvariant()
}

function Read-JavaReleaseFile {
    param([string]$JavaHome)
    $result = @{}
    $file = Join-Path $JavaHome 'release'
    if (Test-Path -LiteralPath $file) {
        foreach ($line in (Get-Content -LiteralPath $file -ErrorAction SilentlyContinue)) {
            if ($line -match '^\s*([A-Z_]+)\s*=\s*"?(.*?)"?\s*$') {
                $result[$Matches[1]] = $Matches[2]
            }
        }
    }
    return $result
}

function Get-BuildType {
    param([hashtable]$Release)
    if ($Release.Count -eq 0)                          { return 'unknown' }
    if ($Release['BUILD_TYPE'] -eq 'commercial')       { return 'commercial' }
    if ($Release['IMPLEMENTOR'] -match 'Oracle')       { return 'openjdk?' }
    return 'unknown'
}
#endregion

#region ---- Source 1: registry -------------------------------------------------
function Get-OracleJavaFromRegistry {
    $paths = @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*';             Arch = 'x64'; Scope = 'Machine' }
        @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'; Arch = 'x86'; Scope = 'Machine' }
    )

    # Per-user installs in loaded user hives
    Get-ChildItem -Path 'Registry::HKEY_USERS' -ErrorAction SilentlyContinue |
        Where-Object { $_.PSChildName -match '^S-1-(5-21|12-1)-[\d-]+$' } |
        ForEach-Object {
            $paths += @{
                Path  = "Registry::HKEY_USERS\$($_.PSChildName)\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
                Arch  = '?'
                Scope = "User:$($_.PSChildName)"
            }
        }

    foreach ($entry in $paths) {
        Get-ItemProperty -Path $entry.Path -ErrorAction SilentlyContinue |
            Where-Object {
                $_.DisplayName -and
                $_.Publisher   -match 'Oracle' -and
                $_.DisplayName -match '^Java\b|Java\(TM\)|Java SE|^JDK\b' -and
                $_.DisplayName -notmatch 'Auto Updater'
            } |
            ForEach-Object {
                $arch = $entry.Arch
                if     ($_.DisplayName -match '64-bit') { $arch = 'x64' }
                elseif ($_.DisplayName -match '32-bit') { $arch = 'x86' }

                [pscustomobject]@{
                    Name        = $_.DisplayName
                    Version     = $_.DisplayVersion
                    JavaVersion = ''
                    Arch        = $arch
                    Build       = 'unknown'
                    Path        = ([string]$_.InstallLocation).Trim().TrimEnd('\')
                    Source      = 'Registry'
                    Scope       = $entry.Scope
                    ProductCode = $_.PSChildName
                }
            }
    }
}
#endregion

#region ---- Source 2: disk -----------------------------------------------------
function Get-OracleJavaFromDisk {
    $pf   = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }
    $pf86 = ${env:ProgramFiles(x86)}

    $targets = @(
        @{ Root = (Join-Path $pf 'Java');   Depth = 3 }
        @{ Root = (Join-Path $pf 'Oracle'); Depth = 6 }
    )
    if ($pf86) {
        $targets += @{ Root = (Join-Path $pf86 'Java');   Depth = 3 }
        $targets += @{ Root = (Join-Path $pf86 'Oracle'); Depth = 6 }
    }

    if ($DeepScan) {
        $targets += @{ Root = $pf; Depth = 6 }
        if ($pf86) { $targets += @{ Root = $pf86; Depth = 6 } }

        $exclude = @('Windows', 'Program Files', 'Program Files (x86)', 'ProgramData', 'Users',
                     '$Recycle.Bin', 'System Volume Information', 'Recovery', 'PerfLogs')
        Get-ChildItem -LiteralPath ($env:SystemDrive + '\') -Directory -Force -ErrorAction SilentlyContinue |
            Where-Object { $exclude -notcontains $_.Name } |
            ForEach-Object { $targets += @{ Root = $_.FullName; Depth = 5 } }
    }

    $seen = @{}
    foreach ($t in $targets) {
        if (-not (Test-Path -LiteralPath $t.Root)) { continue }

        Get-ChildItem -LiteralPath $t.Root -Filter 'java.exe' -File -Recurse -Depth $t.Depth -Force -ErrorAction SilentlyContinue |
            Where-Object {
                $_.Directory.Name -eq 'bin' -and
                $_.FullName -notmatch '\\javapath(_target_\d+)?\\'
            } |
            ForEach-Object {
                if ($seen.ContainsKey($_.FullName)) { return }
                $seen[$_.FullName] = $true

                $vi = $_.VersionInfo
                if ($vi.CompanyName -notmatch 'Oracle') { return }

                $javaHome = $_.Directory.Parent.FullName
                $release  = Read-JavaReleaseFile -JavaHome $javaHome

                $arch = switch ($release['OS_ARCH']) {
                    'amd64'   { 'x64' }
                    'x86_64'  { 'x64' }
                    'x86'     { 'x86' }
                    'i586'    { 'x86' }
                    'aarch64' { 'arm64' }
                    default   { if ($pf86 -and $javaHome -like "$pf86\*") { 'x86' } else { 'x64' } }
                }

                $javaVersion = if ($release['JAVA_VERSION']) { $release['JAVA_VERSION'] } else { $vi.ProductVersion }

                [pscustomobject]@{
                    Name        = "Oracle Java $javaVersion"
                    Version     = [string]$vi.FileVersion
                    JavaVersion = $javaVersion
                    Arch        = $arch
                    Build       = Get-BuildType -Release $release
                    Path        = $javaHome
                    Source      = 'Disk'
                    Scope       = 'Machine'
                    ProductCode = ''
                }
            }
    }
}
#endregion

#region ---- Main ---------------------------------------------------------------
try {
    Write-Log "Start. DeepScan=$DeepScan. Running as $([Security.Principal.WindowsIdentity]::GetCurrent().Name), 64-bit process=$([Environment]::Is64BitProcess)"

    $registryHits = @(Get-OracleJavaFromRegistry)
    $diskHits     = @(Get-OracleJavaFromDisk)
    Write-Log "Registry hits: $($registryHits.Count). Disk hits: $($diskHits.Count)."

    # Merge on install folder
    $found  = New-Object System.Collections.Generic.List[object]
    $byPath = @{}

    foreach ($r in $registryHits) {
        $found.Add($r)
        $key = Get-NormalizedPath $r.Path
        if ($key -and -not $byPath.ContainsKey($key)) { $byPath[$key] = $r }
    }
    foreach ($d in $diskHits) {
        $key = Get-NormalizedPath $d.Path
        if ($key -and $byPath.ContainsKey($key)) {
            $r = $byPath[$key]
            $r.Source      = 'Registry+Disk'
            $r.Build       = $d.Build
            $r.JavaVersion = $d.JavaVersion
            if ($r.Arch -eq '?') { $r.Arch = $d.Arch }
        } else {
            $found.Add($d)
            if ($key) { $byPath[$key] = $d }
        }
    }

    # Exclusions (approved installations)
    if ($ExcludeNamePattern -or $ExcludePathPattern) {
        $kept = New-Object System.Collections.Generic.List[object]
        foreach ($f in $found) {
            $excluded = ($ExcludeNamePattern -and $f.Name -match $ExcludeNamePattern) -or
                        ($ExcludePathPattern -and $f.Path -and $f.Path -match $ExcludePathPattern)
            if ($excluded) { Write-Log "Excluded: $($f.Name) | $($f.Path)" } else { $kept.Add($f) }
        }
        $found = $kept
    }

    # Local JSON for troubleshooting / other collection
    try {
        [pscustomobject]@{
            ComputerName  = $env:COMPUTERNAME
            ScriptVersion = $ScriptVersion
            Timestamp     = (Get-Date).ToString('s')
            Count         = $found.Count
            Items         = $found
        } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $JsonFile -Encoding UTF8 -Force
    } catch { Write-Log "Could not write JSON: $($_.Exception.Message)" }

    if ($found.Count -eq 0) {
        Write-Log 'Result: no Oracle Java found.'
        Write-Output 'OK: No Oracle Java found'
        exit 0
    }

    $items = foreach ($f in $found) {
        $ver = if ($f.JavaVersion) { "$($f.Version) (java $($f.JavaVersion))" } elseif ($f.Version) { $f.Version } else { '?' }
        $pth = if ($f.Path) { $f.Path } else { '?' }
        Write-Log ("Found: {0} | {1} | {2} | {3} | {4} | {5} | {6}" -f $f.Name, $ver, $f.Arch, $f.Build, $pth, $f.Source, $f.Scope)
        '{0} | {1} | {2} | {3} | {4}' -f $f.Name, $ver, $f.Arch, $f.Build, $pth
    }

    $output = "FOUND $($found.Count) || " + ($items -join ' || ')
    if ($output.Length -gt $MaxOutput) { $output = $output.Substring(0, $MaxOutput - 3) + '...' }

    Write-Log "Result: $($found.Count) Oracle Java installation(s) found."
    Write-Output $output
    exit 1
}
catch {
    $msg = "ERROR: $($_.Exception.Message)"
    Write-Log $msg
    Write-Output $msg
    exit 1
}
#endregion
