<#
.SYNOPSIS
    Intune Remediation - Update Mozilla Firefox ESR to the latest ESR version.

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Downloads Mozilla's official Firefox ESR MSI for the target version (same
    language and architecture as the installed Firefox), verifies its digital
    signature (Mozilla Corporation) and installs it silently over the existing
    machine-wide Firefox ESR. The distribution folder (policies.json) is kept.

    Firefox is NOT closed by default. Installing over a running Firefox leaves
    files in use until reboot, so when Firefox is running the update is
    deferred: the logged-on user(s) get a Windows notification (toast, at most
    once per $ToastIntervalHours) asking them to close Firefox, and the update
    is installed on a later run when Firefox is closed.

    Firefox ESR is NOT installed on devices that don't already have it.

    Exit codes:
      0 = OK (updated, deferred, or nothing to do)
      1 = FAILED

.NOTES
    Script    : Remediate-FirefoxEsrUpdate.ps1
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

# Remediate only
$DownloadBase      = 'https://archive.mozilla.org/pub/firefox/releases'
$FallbackLanguage  = 'sv-SE'    # used if the installed language can't be read or has no MSI
$CloseRunningFx    = $false     # $true = close Firefox (without asking) to install right away
# Extra MSI properties. REMOVE_DISTRIBUTION_DIR=false keeps distribution\policies.json.
$MsiProperties     = 'REMOVE_DISTRIBUTION_DIR=false DESKTOP_SHORTCUT=false TASKBAR_SHORTCUT=false'

# Notifications to the logged-on user
$NotifyUser         = $true
$ToastIntervalHours = 24        # at most one "please close Firefox" toast per interval
$ToastAppId         = 'IT.Support'
$ToastAppName       = 'IT Support'
# Swedish characters written as [char] codes so the script stays plain ASCII
$aa = [char]0x00E5   # a with ring
$ae = [char]0x00E4   # a with diaeresis
$oe = [char]0x00F6   # o with diaeresis
$ToastDeferTitle   = "Firefox ESR beh${oe}ver uppdateras"
$ToastDeferText    = "St${ae}ng Firefox n${ae}r du har m${oe}jlighet, s${aa} installeras uppdateringen automatiskt."
$ToastClosedTitle  = 'Firefox ESR har uppdaterats'
$ToastClosedText   = "Firefox st${ae}ngdes f${oe}r att installera en s${ae}kerhetsuppdatering. Du kan starta Firefox igen."
$ToastButton       = 'OK'

$WorkDir       = Join-Path $env:ProgramFiles 'IntuneRemediations\FirefoxEsrUpdate'   # only admins can write here
$StateKey      = 'HKLM:\SOFTWARE\IntuneRemediations\Intune-FirefoxEsrUpdate'
$LogDir        = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile       = Join-Path $LogDir 'Intune-FirefoxEsrUpdate.log'
$MsiLog        = Join-Path $LogDir 'Intune-FirefoxEsrUpdate-msi.log'
$MsiPath       = Join-Path $WorkDir 'FirefoxEsrSetup.msi'
$ToastScript   = Join-Path $WorkDir 'Show-FirefoxEsrUpdateToast.ps1'
$TaskName      = 'IntuneRemediations-FirefoxEsrUpdate-Toast'
#endregion

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'   # much faster Invoke-WebRequest in PS 5.1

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
        $line = '{0} [Remediate v{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptVersion, $Message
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
function Get-FirefoxProcesses {
    # Win32_Process gives ExecutablePath for every session when run as SYSTEM
    param([string]$Dir)
    $prefix = $Dir.TrimEnd('\') + '\'
    @(Get-CimInstance -ClassName Win32_Process -Filter "Name = 'firefox.exe'" -ErrorAction SilentlyContinue |
      Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) })
}

function Get-MsiUrl {
    param([string]$Label, [string]$Platform, [string]$Language)
    $file = [uri]::EscapeDataString("Firefox Setup $Label.msi")
    return "$DownloadBase/$Label/$Platform/$Language/$file"
}

function Show-UserToast {
    <#
        SYSTEM can't show notifications in a user's session directly, so this:
        1. registers the sender name "IT Support" (AppUserModelId, machine-wide)
        2. writes a small toast script to the admin-only working folder
        3. runs it once via a temporary scheduled task as the logged-on user(s)
        4. removes the task again
    #>
    param([string]$Title, [string]$Text)
    try {
        if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
            Write-Log 'Toast: no user logged on, skipped'
            return $false
        }

        # 1. Sender name shown in the notification
        $appKey = "HKLM:\SOFTWARE\Classes\AppUserModelId\$ToastAppId"
        if (-not (Test-Path $appKey)) { New-Item -Path $appKey -Force | Out-Null }
        Set-ItemProperty -Path $appKey -Name 'DisplayName'    -Value $ToastAppName
        Set-ItemProperty -Path $appKey -Name 'ShowInSettings' -Value 0 -Type DWord

        # 2. Toast script (runs as the user). Written as UTF-8 with BOM so
        #    Windows PowerShell 5.1 reads the Swedish characters correctly.
        $xTitle  = [Security.SecurityElement]::Escape($Title)
        $xText   = [Security.SecurityElement]::Escape($Text)
        $xButton = [Security.SecurityElement]::Escape($ToastButton)
        $toastCode = @"
# Free to use - no guarantees given - Intune-FirefoxEsrUpdate v$ScriptVersion - generated by Remediate-FirefoxEsrUpdate.ps1
[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null
`$xml = @'
<toast scenario="reminder">
  <visual>
    <binding template="ToastGeneric">
      <text>$xTitle</text>
      <text>$xText</text>
    </binding>
  </visual>
  <actions>
    <action content="$xButton" arguments="dismiss" activationType="system"/>
  </actions>
</toast>
'@
`$doc = New-Object Windows.Data.Xml.Dom.XmlDocument
`$doc.LoadXml(`$xml)
[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('$ToastAppId').Show([Windows.UI.Notifications.ToastNotification]::new(`$doc))
"@
        Set-Content -LiteralPath $ToastScript -Value $toastCode -Encoding UTF8 -Force

        # 3. Run once as logged-on users (BUILTIN\Users = S-1-5-32-545)
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
        $action    = New-ScheduledTaskAction -Execute 'powershell.exe' `
                        -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ToastScript`""
        $principal = New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545' -RunLevel Limited
        $settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
                        -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
        Register-ScheduledTask -TaskName $TaskName -Action $action -Principal $principal -Settings $settings -Force | Out-Null
        Start-ScheduledTask -TaskName $TaskName
        Start-Sleep -Seconds 15

        # 4. Clean up
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
        Write-Log "Toast: '$Title' sent to logged-on user(s)"
        return $true
    } catch {
        Write-Log "Toast: WARNING, could not show notification ($($_.Exception.Message))"
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
        return $false
    }
}

function Show-DeferToast {
    # "Please close Firefox", at most once per $ToastIntervalHours
    try {
        $last = (Get-ItemProperty -Path $StateKey -Name 'LastDeferToast' -ErrorAction SilentlyContinue).LastDeferToast
        if ($last) {
            $lastTime = [datetime]::ParseExact($last, 'o', [Globalization.CultureInfo]::InvariantCulture)
            if (((Get-Date) - $lastTime).TotalHours -lt $ToastIntervalHours) {
                Write-Log "Toast: skipped, last reminder $last"
                return
            }
        }
    } catch { }

    if (Show-UserToast -Title $ToastDeferTitle -Text $ToastDeferText) {
        if (-not (Test-Path $StateKey)) { New-Item -Path $StateKey -Force | Out-Null }
        Set-ItemProperty -Path $StateKey -Name 'LastDeferToast' -Value ((Get-Date).ToString('o'))
    }
}
#endregion

#region ---- Main ---------------------------------------------------------------
if (-not [Environment]::Is64BitProcess) {
    $msg = 'FAILED: script must run in 64-bit PowerShell'
    Write-Log $msg
    Write-Output $msg
    exit 1
}

try {
    if (-not (Test-Path -LiteralPath $WorkDir)) {
        New-Item -Path $WorkDir -ItemType Directory -Force | Out-Null
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $fx = Get-InstalledFirefoxEsr
    if (-not $fx -or -not $fx.IsEsr) {
        $msg = 'OK: Firefox ESR (machine-wide) not installed, nothing to do'
        Write-Log $msg
        Write-Output $msg
        exit 0
    }
    if ($fx.Platform -eq 'win64-aarch64') {
        $msg = 'OK: ARM64 Firefox ESR is not handled, nothing to do'
        Write-Log $msg
        Write-Output $msg
        exit 0
    }
    Write-Log "Installed: Firefox ESR $($fx.Current) at $($fx.Dir) ($($fx.Platform), language: $($fx.Language))"

    $target = Get-TargetEsrVersion -Installed $fx.Current
    Write-Log "Target: $($target.Label) ($($target.Reason))"
    if ($fx.Current -ge $target.Version) {
        $msg = "OK: Firefox ESR $($fx.Current) already up to date"
        Write-Log $msg
        Write-Output $msg
        exit 0
    }

    # Firefox running? Defer (or close if configured)
    $closedFx = $false
    $running = Get-FirefoxProcesses -Dir $fx.Dir
    if ($running.Count -gt 0) {
        if (-not $CloseRunningFx) {
            if ($NotifyUser) { Show-DeferToast }
            $msg = "DEFERRED: Firefox ESR $($fx.Current) -> $($target.Label) waits until Firefox is closed ($($running.Count) firefox.exe running)"
            Write-Log $msg
            Write-Output $msg
            exit 0
        }
        Write-Log "Closing $($running.Count) firefox.exe process(es)"
        $running | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Seconds 5
        if ((Get-FirefoxProcesses -Dir $fx.Dir).Count -gt 0) { throw 'Firefox could not be closed' }
        $closedFx = $true
    }

    # Download the MSI for the target version, same language and architecture
    $language = if ($fx.Language) { $fx.Language } else { $FallbackLanguage }
    if (Test-Path -LiteralPath $MsiPath) { Remove-Item -LiteralPath $MsiPath -Force }
    $url = Get-MsiUrl -Label $target.Label -Platform $fx.Platform -Language $language
    try {
        Write-Log "Downloading $url"
        Invoke-WebRequest -Uri $url -OutFile $MsiPath -UseBasicParsing -TimeoutSec 600
    } catch {
        if ($language -eq $FallbackLanguage) { throw }
        Write-Log "WARNING: download failed for language $language ($($_.Exception.Message)), trying $FallbackLanguage"
        $url = Get-MsiUrl -Label $target.Label -Platform $fx.Platform -Language $FallbackLanguage
        Write-Log "Downloading $url"
        Invoke-WebRequest -Uri $url -OutFile $MsiPath -UseBasicParsing -TimeoutSec 600
    }

    # Verify signature before running anything
    $sig = Get-AuthenticodeSignature -FilePath $MsiPath
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=Mozilla Corporation') {
        throw "MSI signature check failed (status: $($sig.Status), signer: $($sig.SignerCertificate.Subject))"
    }
    Write-Log "Signature OK: $($sig.SignerCertificate.Subject)"

    # Last check that nobody started Firefox during the download
    if (-not $closedFx -and (Get-FirefoxProcesses -Dir $fx.Dir).Count -gt 0) {
        Remove-Item -LiteralPath $MsiPath -Force -ErrorAction SilentlyContinue
        $msg = "DEFERRED: Firefox was started during download, update to $($target.Label) waits"
        Write-Log $msg
        Write-Output $msg
        exit 0
    }

    # Silent install over the existing install directory
    $msiArgs = "/i `"$MsiPath`" /qn /norestart INSTALL_DIRECTORY_PATH=`"$($fx.Dir)`" $MsiProperties /l*v `"$MsiLog`""
    Write-Log "Running: msiexec.exe $msiArgs"
    $proc = Start-Process -FilePath 'msiexec.exe' -ArgumentList $msiArgs -Wait -PassThru -WindowStyle Hidden
    Write-Log "msiexec exit code: $($proc.ExitCode)"
    if ($proc.ExitCode -notin 0, 1641, 3010) {
        throw "msiexec failed with exit code $($proc.ExitCode), see $MsiLog"
    }
    Remove-Item -LiteralPath $MsiPath -Force -ErrorAction SilentlyContinue

    # The MSI is a wrapper around the EXE installer and can report success even
    # if the real install failed, so check the version on disk.
    $after = Get-InstalledFirefoxEsr
    if (-not $after -or $after.Current -lt $target.Version) {
        throw "version after install is $($after.Current), expected $($target.Label), see $MsiLog"
    }

    $msg = "OK: Firefox ESR updated $($fx.Current) -> $($after.Current)"
    if ($closedFx) {
        $msg += ' (Firefox was closed)'
        if ($NotifyUser) { Show-UserToast -Title $ToastClosedTitle -Text $ToastClosedText | Out-Null }
    }
    Write-Log $msg
    Write-Output $msg
    exit 0
} catch {
    $msg = "FAILED: $($_.Exception.Message)"
    Write-Log $msg
    Write-Output $msg.Substring(0, [Math]::Min($msg.Length, 2000))
    exit 1
}
#endregion
