<#
.SYNOPSIS
    Intune Remediation - Update Google Chrome to the latest Stable version.

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Downloads Google's official 64-bit Enterprise MSI, verifies its digital
    signature (Google LLC) and installs it silently over the existing
    machine-wide Chrome.

    Chrome is NOT closed. If it is running, the new version is staged
    (new_chrome.exe) and applied the next time the user restarts the browser.
    In that case a Windows notification (toast) asks the logged-on user(s) to
    restart Chrome.

    Chrome is NOT installed on devices that don't already have it.

    Exit codes:
      0 = OK (updated, or nothing to do)
      1 = FAILED

.NOTES
    Script    : Remediate-ChromeUpdate.ps1
    Version   : 1.1.1
    Run as    : SYSTEM, 64-bit PowerShell
    License   : Free to use - no guarantees given

    Changelog :
      1.1.1  2026-12-22  Company name removed: neutral names and paths.
      1.1.0  2026-12-17  Toast notification to logged-on user(s) when a Chrome
                         restart is needed. Working folder moved to Program Files
                         (admin-only write).
      1.0.0  2026-12-17  First version.
#>

[CmdletBinding()]
param()

#region ---- Configuration ----------------------------------------------------
$ScriptVersion = '1.1.1'
$ApiUrl        = 'https://versionhistory.googleapis.com/v1/chrome/platforms/win64/channels/stable/versions/all/releases?filter=endtime=none'
$MsiUrl        = 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi'

# Notification to the logged-on user when Chrome must be restarted
$NotifyUser    = $true
$ToastAppId    = 'IT.Support'
$ToastAppName  = 'IT Support'
# Swedish characters written as [char] codes so the script stays plain ASCII
$oe = [char]0x00F6   # o with diaeresis
$ToastTitle    = 'Google Chrome har uppdaterats'
$ToastText     = "Starta om Chrome f${oe}r att slutf${oe}ra uppdateringen. Dina flikar ${oe}ppnas igen automatiskt."
$ToastButton   = 'OK'

$WorkDir       = Join-Path $env:ProgramFiles 'IntuneRemediations\ChromeUpdate'   # only admins can write here
$LogDir        = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile       = Join-Path $LogDir 'Intune-ChromeUpdate.log'
$MsiLog        = Join-Path $LogDir 'Intune-ChromeUpdate-msi.log'
$MsiPath       = Join-Path $WorkDir 'googlechromestandaloneenterprise64.msi'
$ToastScript   = Join-Path $WorkDir 'Show-ChromeUpdateToast.ps1'
$TaskName      = 'IntuneRemediations-ChromeUpdate-Toast'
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
            $newExe  = Join-Path $dir 'new_chrome.exe'
            if (Test-Path -LiteralPath $newExe) {
                $pending = [version](Get-Item -LiteralPath $newExe).VersionInfo.ProductVersion
            }
            return [pscustomobject]@{ Path = $exe; Current = $current; Pending = $pending }
        }
    }
    return $null
}

function Get-LatestChromeVersion {
    $response = Invoke-RestMethod -Uri $ApiUrl -UseBasicParsing -TimeoutSec 30
    $versions = @($response.releases | ForEach-Object { [version]$_.version })
    if ($versions.Count -eq 0) { throw 'API returned no Stable releases' }
    return ($versions | Sort-Object -Descending | Select-Object -First 1)
}

function Show-UserToast {
    <#
        SYSTEM can't show notifications in a user's session directly, so this:
        1. registers the sender name "IT Support" (AppUserModelId, machine-wide)
        2. writes a small toast script to the admin-only working folder
        3. runs it once via a temporary scheduled task as the logged-on user(s)
        4. removes the task again
    #>
    try {
        if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
            Write-Log 'Toast: no user logged on, skipped'
            return
        }

        # 1. Sender name shown in the notification
        $appKey = "HKLM:\SOFTWARE\Classes\AppUserModelId\$ToastAppId"
        if (-not (Test-Path $appKey)) { New-Item -Path $appKey -Force | Out-Null }
        Set-ItemProperty -Path $appKey -Name 'DisplayName'    -Value $ToastAppName
        Set-ItemProperty -Path $appKey -Name 'ShowInSettings' -Value 0 -Type DWord

        # 2. Toast script (runs as the user). Written as UTF-8 with BOM so
        #    Windows PowerShell 5.1 reads the Swedish characters correctly.
        $title  = [Security.SecurityElement]::Escape($ToastTitle)
        $text   = [Security.SecurityElement]::Escape($ToastText)
        $button = [Security.SecurityElement]::Escape($ToastButton)
        $toastCode = @"
# Free to use - no guarantees given - Intune-ChromeUpdate v$ScriptVersion - generated by Remediate-ChromeUpdate.ps1
[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null
`$xml = @'
<toast scenario="reminder">
  <visual>
    <binding template="ToastGeneric">
      <text>$title</text>
      <text>$text</text>
    </binding>
  </visual>
  <actions>
    <action content="$button" arguments="dismiss" activationType="system"/>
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
        Write-Log 'Toast: notification sent to logged-on user(s)'
    } catch {
        Write-Log "Toast: WARNING, could not show notification ($($_.Exception.Message))"
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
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

    $chrome = Get-InstalledChrome
    if (-not $chrome) {
        $msg = 'OK: Google Chrome (machine-wide) not installed, nothing to do'
        Write-Log $msg
        Write-Output $msg
        exit 0
    }
    Write-Log "Installed: $($chrome.Current) at $($chrome.Path), pending: $($chrome.Pending)"

    try {
        $latest = Get-LatestChromeVersion
        Write-Log "Latest Stable (VersionHistory API): $latest"
        $effective = $chrome.Current
        if ($chrome.Pending -and $chrome.Pending -gt $effective) { $effective = $chrome.Pending }
        if ($effective -ge $latest) {
            $msg = "OK: Chrome $effective already up to date (or pending restart)"
            Write-Log $msg
            Write-Output $msg
            exit 0
        }
    } catch {
        Write-Log "WARNING: could not fetch latest version ($($_.Exception.Message)), continuing with MSI install"
    }

    # Download the Enterprise MSI (always the current Stable build)
    if (Test-Path -LiteralPath $MsiPath) { Remove-Item -LiteralPath $MsiPath -Force }
    Write-Log "Downloading $MsiUrl"
    Invoke-WebRequest -Uri $MsiUrl -OutFile $MsiPath -UseBasicParsing -TimeoutSec 600

    # Verify signature before running anything
    $sig = Get-AuthenticodeSignature -FilePath $MsiPath
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=Google LLC') {
        throw "MSI signature check failed (status: $($sig.Status), signer: $($sig.SignerCertificate.Subject))"
    }
    Write-Log "Signature OK: $($sig.SignerCertificate.Subject)"

    # Silent install
    $msiArgs = "/i `"$MsiPath`" /qn /norestart /l*v `"$MsiLog`""
    Write-Log "Running: msiexec.exe $msiArgs"
    $proc = Start-Process -FilePath 'msiexec.exe' -ArgumentList $msiArgs -Wait -PassThru -WindowStyle Hidden
    Write-Log "msiexec exit code: $($proc.ExitCode)"
    if ($proc.ExitCode -notin 0, 1641, 3010) {
        throw "msiexec failed with exit code $($proc.ExitCode), see $MsiLog"
    }
    Remove-Item -LiteralPath $MsiPath -Force -ErrorAction SilentlyContinue

    $after = Get-InstalledChrome
    $newVersion = $after.Current
    if ($after.Pending -and $after.Pending -gt $newVersion) { $newVersion = $after.Pending }

    if ($after.Current -lt $newVersion) {
        $msg = "OK: Chrome updated $($chrome.Current) -> $newVersion (applied on next browser restart)"
        Write-Log $msg
        if ($NotifyUser) { Show-UserToast }
    } else {
        $msg = "OK: Chrome updated $($chrome.Current) -> $newVersion"
        Write-Log $msg
    }
    Write-Output $msg
    exit 0
} catch {
    $msg = "FAILED: $($_.Exception.Message)"
    Write-Log $msg
    Write-Output $msg.Substring(0, [Math]::Min($msg.Length, 2000))
    exit 1
}
#endregion
