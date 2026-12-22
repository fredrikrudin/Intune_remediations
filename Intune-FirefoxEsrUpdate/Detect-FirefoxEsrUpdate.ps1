<#
.SYNOPSIS
    Intune Remediation - Detect outdated Mozilla Firefox ESR.

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Compares the machine-wide Firefox ESR install with the latest ESR version
    published by Mozilla (product-details API).

    Target version:
      - $AllowMajorUpgrade = $false (default): latest version on the installed
        ESR branch (e.g. 153.x) as long as Mozilla still supports that branch.
        When the branch is no longer supported, the newest ESR is the target.
      - $AllowMajorUpgrade = $true: always the newest ESR branch.

    Compliant when:
      - Firefox ESR is up to date
      - Firefox ESR is not installed (it is never installed by this remediation)
      - only regular (non-ESR) Firefox is installed (not handled here)
      - the device is Windows on ARM (not handled here)
      - the latest version can't be fetched (no internet/proxy), reported as
        unverified so a remediation that would fail anyway is not triggered

    Exit codes:
      0 = compliant
      1 = not compliant (remediation runs)

.NOTES
    Script    : Detect-FirefoxEsrUpdate.ps1
    Version   : 1.0.1
    Run as    : SYSTEM, 64-bit PowerShell
    License   : Free to use - no guarantees given

    Changelog :
      1.0.1  2026-12-22  Company name removed: neutral names and paths.
      1.0.0  2026-12-17  First version.
#>

[CmdletBinding()]
param()

#region ---- Configuration ----------------------------------------------------
# Must be identical in Detect and Remediate
$ScriptVersion     = '1.0.1'
$AllowMajorUpgrade = $false
$ApiUrl            = 'https://product-details.mozilla.org/1.0/firefox_versions.json'
$LogDir            = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile           = Join-Path $LogDir 'Intune-FirefoxEsrUpdate.log'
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

function ConvertTo-FxVersion {
    # '153.9.0esr' / '153.9' / '153.0.1' -> [version] with three parts
    param([string]$Text)
    if ($Text -match '^\s*(\d+)(?:\.(\d+))?(?:\.(\d+))?') {
        return [version]::new([int]$Matches[1], [int]('0' + $Matches[2]), [int]('0' + $Matches[3]))
    }
    return $null
}

function Get-InstalledFirefoxEsr {
    <#
        Returns the first Firefox install found (ESR or not) with:
        Path, Dir, Current, IsEsr, Platform (win64/win32), Language
    #>
    $uninstallRoots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $entries = @(Get-ItemProperty -Path $uninstallRoots -ErrorAction SilentlyContinue |
                 Where-Object { $_.DisplayName -like 'Mozilla Firefox*' -and $_.Publisher -like 'Mozilla*' })

    $dirs = New-Object System.Collections.Generic.List[string]
    $dirs.Add((Join-Path $env:ProgramFiles 'Mozilla Firefox'))
    $dirs.Add((Join-Path ${env:ProgramFiles(x86)} 'Mozilla Firefox'))
    foreach ($e in $entries) {
        if ($e.InstallLocation) { $dirs.Add($e.InstallLocation.TrimEnd('\')) }
    }

    $found = $null
    foreach ($dir in ($dirs | Select-Object -Unique)) {
        $exe = Join-Path $dir 'firefox.exe'
        if (-not (Test-Path -LiteralPath $exe)) { continue }

        $entry = $entries | Where-Object { $_.InstallLocation -and $_.InstallLocation.TrimEnd('\') -ieq $dir } |
                 Select-Object -First 1

        # ESR if the update channel is esr, or the uninstall entry says ESR
        $isEsr = $false
        $channelPrefs = Join-Path $dir 'defaults\pref\channel-prefs.js'
        if ((Test-Path -LiteralPath $channelPrefs) -and
            ((Get-Content -LiteralPath $channelPrefs -Raw) -match 'app\.update\.channel"\s*,\s*"esr"')) {
            $isEsr = $true
        }
        if ($entry -and $entry.DisplayName -match '\bESR\b') { $isEsr = $true }

        # Architecture and language from "Mozilla Firefox ESR (x64 sv-SE)"
        $platform = if ($dir -like "${env:ProgramFiles(x86)}*") { 'win32' } else { 'win64' }
        $language = $null
        if ($entry -and $entry.DisplayName -match '\((x64|x86|AArch64|arm64)\s+([A-Za-z]{2,3}(?:-[A-Za-z]+)?)\)') {
            $platform = if ($Matches[1] -eq 'x86') { 'win32' } elseif ($Matches[1] -eq 'x64') { 'win64' } else { 'win64-aarch64' }
            $language = $Matches[2]
        }

        $fileVersion = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
        $current = ConvertTo-FxVersion $fileVersion
        if (-not $current) { throw "could not parse firefox.exe version '$fileVersion'" }

        $candidate = [pscustomobject]@{
            Path     = $exe
            Dir      = $dir
            Current  = $current
            IsEsr    = $isEsr
            Platform = $platform
            Language = $language
        }
        if ($isEsr) { return $candidate }
        if (-not $found) { $found = $candidate }
    }
    return $found
}

function Get-TargetEsrVersion {
    <#
        Supported ESR branches = FIREFOX_ESR and FIREFOX_ESR_NEXT (during the
        overlap when a new ESR major is released). Legacy-OS branches such as
        FIREFOX_ESR115 (Windows 7/8.1) are ignored on purpose.
    #>
    param([version]$Installed)
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $data = Invoke-RestMethod -Uri $ApiUrl -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop

    $branches = @()
    foreach ($label in @($data.FIREFOX_ESR, $data.FIREFOX_ESR_NEXT)) {
        if ($label) {
            $v = ConvertTo-FxVersion $label
            if ($v) { $branches += [pscustomobject]@{ Version = $v; Label = [string]$label } }
        }
    }
    if ($branches.Count -eq 0) { throw 'API returned no ESR version' }

    $newest = $branches | Sort-Object -Property Version -Descending | Select-Object -First 1
    if ($AllowMajorUpgrade) {
        return [pscustomobject]@{ Version = $newest.Version; Label = $newest.Label; Reason = 'newest ESR' }
    }
    $same = $branches | Where-Object { $_.Version.Major -eq $Installed.Major } |
            Sort-Object -Property Version -Descending | Select-Object -First 1
    if ($same) {
        return [pscustomobject]@{ Version = $same.Version; Label = $same.Label; Reason = "ESR $($Installed.Major) branch" }
    }
    return [pscustomobject]@{ Version = $newest.Version; Label = $newest.Label; Reason = "ESR $($Installed.Major) no longer supported" }
}
#endregion

#region ---- Main ---------------------------------------------------------------
if (-not [Environment]::Is64BitProcess) {
    $msg = 'NOT COMPLIANT: script must run in 64-bit PowerShell'
    Write-Log $msg
    Write-Output $msg
    exit 1
}

try {
    $fx = Get-InstalledFirefoxEsr
} catch {
    $msg = "NOT COMPLIANT: could not read installed Firefox version: $($_.Exception.Message)"
    Write-Log $msg
    Write-Output $msg.Substring(0, [Math]::Min($msg.Length, 2000))
    exit 1
}

if (-not $fx) {
    $msg = 'COMPLIANT: Firefox ESR (machine-wide) not installed'
    Write-Log $msg
    Write-Output $msg
    exit 0
}
if (-not $fx.IsEsr) {
    $msg = "COMPLIANT: Firefox $($fx.Current) found but it is not ESR, not handled"
    Write-Log $msg
    Write-Output $msg
    exit 0
}
if ($fx.Platform -eq 'win64-aarch64') {
    $msg = "COMPLIANT: Firefox ESR $($fx.Current) is an ARM64 install, not handled"
    Write-Log $msg
    Write-Output $msg
    exit 0
}

try {
    $target = Get-TargetEsrVersion -Installed $fx.Current
} catch {
    $msg = "COMPLIANT (unverified): could not fetch latest Firefox ESR version ($($_.Exception.Message)), installed $($fx.Current)"
    Write-Log $msg
    Write-Output $msg.Substring(0, [Math]::Min($msg.Length, 2000))
    exit 0
}

if ($fx.Current -ge $target.Version) {
    $msg = "COMPLIANT: Firefox ESR $($fx.Current) is up to date (target $($target.Label), $($target.Reason))"
    Write-Log $msg
    Write-Output $msg
    exit 0
}

$msg = "NOT COMPLIANT: Firefox ESR $($fx.Current) installed, target is $($target.Label) ($($target.Reason))"
Write-Log $msg
Write-Output $msg
exit 1
#endregion
