<#
===============================================================================
  Free to use - no guarantees given
  Source: https://github.com/fredrikrudin/Intune_remediations
===============================================================================
  Package   : REM-08  Reboot / Uptime Notification
  Script    : Remediate-RebootRequired.ps1
  Type      : Remediation
  Version   : 1.0.2
  Date      : 2026-11-25
  Run as    : LOGGED-ON USER | 64-bit PowerShell: Yes
-------------------------------------------------------------------------------
  LOGIC SUMMARY
  1. Builds a Windows toast notification ("reminder" scenario, so it stays on
     screen until dismissed) with the configurable IT Support title and text.
     The text is XML-escaped.
  2. Shows it through the Windows.UI.Notifications runtime, using the built-in
     Windows PowerShell AppUserModelID, so no app registration is needed.
  3. NEVER restarts the device. It only informs the user.
  Exit 0 if the toast was shown, exit 1 if it failed (for example, no
  interactive session). Text is English by default; localize $ToastTitle and
  $ToastBody as needed (save the file as UTF-8 if you use non-ASCII
  characters).
-------------------------------------------------------------------------------
  CHANGELOG
  1.0.0  2026-11-25  Initial release.
  1.0.1  2026-12-03  Log path aligned with repo convention.
  1.0.2  2026-12-22  Company name removed: neutral names and paths.
===============================================================================
#>

$ScriptName    = 'Remediate-RebootRequired'
$ScriptVersion = '1.0.2'

# ---- Configuration ----------------------------------------------------------
$ToastTitle  = 'IT Support: Please restart your computer'
$ToastBody   = 'Your computer has not been restarted for a while or has updates waiting. Save your work and choose Start > Power > Restart at a convenient time today.'
$ButtonText  = 'OK'
$AppId       = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
# -----------------------------------------------------------------------------

$LogDir = Join-Path $env:TEMP 'IntuneRemediations\Logs'
function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -Path $LogDir -ItemType Directory -Force | Out-Null }
        $file = Join-Path $LogDir 'Intune-RebootRequired.log'
        if ((Test-Path $file) -and ((Get-Item $file).Length -gt 1MB)) { Move-Item $file "$file.old" -Force }
        Add-Content -Path $file -Value ('{0} [{1} v{2}] {3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptName, $ScriptVersion, $Message)
    } catch { }
}

try {
    [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
    [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null

    $t = [Security.SecurityElement]::Escape($ToastTitle)
    $b = [Security.SecurityElement]::Escape($ToastBody)
    $k = [Security.SecurityElement]::Escape($ButtonText)
    $xml = @"
<toast scenario="reminder">
  <visual>
    <binding template="ToastGeneric">
      <text>$t</text>
      <text>$b</text>
    </binding>
  </visual>
  <actions>
    <action activationType="system" arguments="dismiss" content="$k"/>
  </actions>
</toast>
"@
    $doc = New-Object Windows.Data.Xml.Dom.XmlDocument
    $doc.LoadXml($xml)
    $toast = New-Object Windows.UI.Notifications.ToastNotification $doc
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($AppId).Show($toast)

    $msg = "v$ScriptVersion | REMEDIATED | Restart reminder shown to $env:USERNAME"
    Write-Log $msg; Write-Output $msg; exit 0
} catch {
    $msg = "v$ScriptVersion | FAILED | Toast not shown: $($_.Exception.Message)"
    Write-Log $msg; Write-Output $msg; exit 1
}
