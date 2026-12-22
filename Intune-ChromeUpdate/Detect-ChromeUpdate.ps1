<#
.SYNOPSIS
    Intune Remediation - Detect outdated Google Chrome.

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Compares the machine-wide Google Chrome install (Program Files) with the
    latest Stable version published by Google (VersionHistory API).

    Compliant when:
      - Chrome is up to date
      - an update is installed but waits for a browser restart (new_chrome.exe)
      - Chrome is not installed (it is never installed by this remediation)
      - the latest version can't be fetched (no internet/proxy), reported as
        unverified so a remediation that would fail anyway is not triggered

    Exit codes:
      0 = compliant
      1 = not compliant (remediation runs)

.NOTES
    Script    : Detect-ChromeUpdate.ps1
    Version   : 1.1.1
    Run as    : SYSTEM, 64-bit PowerShell
    License   : Free to use - no guarantees given

    Changelog :
      1.1.1  2026-12-22  Company name removed: neutral names and paths.
      1.1.0  2026-12-17  Version aligned with remediation script (no logic change).
      1.0.0  2026-12-17  First version.
#>

[CmdletBinding()]
param()

#region ---- Configuration ----------------------------------------------------
$ScriptVersion = '1.1.1'
$ApiUrl        = 'https://versionhistory.googleapis.com/v1/chrome/platforms/win64/channels/stable/versions/all/releases?filter=endtime=none'
$LogDir        = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile       = Join-Path $LogDir 'Intune-ChromeUpdate.log'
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

function Get-InstalledChrome {
    $dirs = @(
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application'),
        (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application')
    )
    foreach ($dir in $dirs) {
        $exe = Join-Path $dir 'chrome.exe'
        if (Test-Path -LiteralPath $exe) {
            $current = [version](Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
            $pending = $null
            $newExe  = Join-Path $dir 'new_chrome.exe'   # staged update while Chrome is running
            if (Test-Path -LiteralPath $newExe) {
                $pending = [version](Get-Item -LiteralPath $newExe).VersionInfo.ProductVersion
            }
            return [pscustomobject]@{ Path = $exe; Current = $current; Pending = $pending }
        }
    }
    return $null
}

function Get-LatestChromeVersion {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $response = Invoke-RestMethod -Uri $ApiUrl -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
    $versions = @($response.releases | ForEach-Object { [version]$_.version })
    if ($versions.Count -eq 0) { throw 'API returned no Stable releases' }
    return ($versions | Sort-Object -Descending | Select-Object -First 1)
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
    $chrome = Get-InstalledChrome
} catch {
    $msg = "NOT COMPLIANT: could not read installed Chrome version: $($_.Exception.Message)"
    Write-Log $msg
    Write-Output $msg.Substring(0, [Math]::Min($msg.Length, 2000))
    exit 1
}

if (-not $chrome) {
    $msg = 'COMPLIANT: Google Chrome (machine-wide) not installed'
    Write-Log $msg
    Write-Output $msg
    exit 0
}

try {
    $latest = Get-LatestChromeVersion
} catch {
    $msg = "COMPLIANT (unverified): could not fetch latest Chrome version ($($_.Exception.Message)), installed $($chrome.Current)"
    Write-Log $msg
    Write-Output $msg.Substring(0, [Math]::Min($msg.Length, 2000))
    exit 0
}

$effective = $chrome.Current
if ($chrome.Pending -and $chrome.Pending -gt $effective) { $effective = $chrome.Pending }

if ($effective -ge $latest) {
    if ($chrome.Current -lt $latest) {
        $msg = "COMPLIANT: Chrome $($chrome.Pending) installed, pending browser restart (running $($chrome.Current))"
    } else {
        $msg = "COMPLIANT: Chrome $($chrome.Current) is up to date (latest Stable $latest)"
    }
    Write-Log $msg
    Write-Output $msg
    exit 0
}

$msg = "NOT COMPLIANT: Chrome $effective installed, latest Stable is $latest"
Write-Log $msg
Write-Output $msg
exit 1
#endregion
