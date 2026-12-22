<#
.SYNOPSIS
    Enables the Teams Meeting add-in in classic Outlook.
.DESCRIPTION
    Sets LoadBehavior, clears Outlook's disabled lists and prevents automatic disabling. Does not close Outlook; shows a toast asking the user to restart it if it is running.
.NOTES
    Free to use - no guarantees given
    Source: https://github.com/fredrikrudin/Intune_remediations
    Name:    Remediate-TeamsOutlookAddin.ps1
    Version: 1.1.1
    Date:    2026-12-22
    Changelog:
      1.1.1  2026-12-22  Toast only when the add-in was actually turned off.
      1.1.0  2026-12-22  Toast asking the user to restart Outlook.
      1.0.0  2026-12-22  First version.
    Context: Logged-on user, 64-bit PowerShell
#>

$ErrorActionPreference = 'Stop'

# Sender shown on the toast
$ToastAppId  = 'Swedavia.IT'
$ToastSender = 'Swedavia IT'

$ProgId     = 'TeamsAddin.FastConnect'
$AddinKey   = "HKCU:\Software\Microsoft\Office\Outlook\Addins\$ProgId"
$AddinKeyLM = "HKLM:\SOFTWARE\Microsoft\Office\Outlook\Addins\$ProgId"
$Resiliency = 'HKCU:\Software\Microsoft\Office\16.0\Outlook\Resiliency'
$KeepKey    = "$Resiliency\DoNotDisableAddinList"
$PolicyKey  = 'HKCU:\Software\Policies\Microsoft\Office\16.0\Outlook\Resiliency'

function Get-RegValue {
    param([string]$Path, [string]$Name)
    if (Test-Path -LiteralPath $Path) { (Get-Item -LiteralPath $Path).GetValue($Name) }
}

function Test-ClassicOutlook {
    $exe = Get-RegValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\OUTLOOK.EXE' ''
    [bool]($exe -and (Test-Path -LiteralPath $exe.Trim('"')))
}

# Returns a reason this script cannot fix, or nothing if the add-in can be enabled.
function Get-Blocker {
    # Policy: AddinList 0 = always disabled. RestrictToList 1 = block everything not listed.
    $listed = Get-RegValue "$PolicyKey\AddinList" $ProgId
    if ("$listed" -eq '0') { return 'Blocked by policy (AddinList = 0)' }
    if ((Get-RegValue $PolicyKey 'RestrictToList') -eq 1 -and "$listed" -notin '1', '2') {
        return 'Blocked by policy (RestrictToList = 1 and add-in not listed)'
    }

    # The add-in must be COM-registered and its DLL must exist.
    $hkcr  = 'Registry::HKEY_CLASSES_ROOT'
    $clsid = Get-RegValue "$hkcr\$ProgId\CLSID" ''
    if (-not $clsid) { $clsid = Get-RegValue "$hkcr\$ProgId.1\CLSID" '' }
    if (-not $clsid) { return 'Add-in not installed (no COM registration)' }

    $dlls = @(
        Get-RegValue "$hkcr\CLSID\$clsid\InprocServer32" ''
        Get-RegValue "$hkcr\WOW6432Node\CLSID\$clsid\InprocServer32" ''
    ) | Where-Object { $_ } | ForEach-Object { $_.Trim('"') }
    if (-not $dlls) { return 'Add-in registration incomplete (no DLL registered)' }
    if (-not ($dlls | Where-Object { Test-Path -LiteralPath $_ })) {
        return 'Add-in registered but its DLL is missing'
    }
}

# Outlook stores disabled/crashed add-ins as binary values containing UTF-16 text.
function Test-TeamsEntry {
    param($Data)
    if ($Data -isnot [byte[]]) { return $false }
    $text = [Text.Encoding]::Unicode.GetString($Data)
    $text -match 'TeamsAddin\.FastConnect|Teams\.AddinLoader|TeamsMeetingAddin'
}

function Get-DisabledEntry {
    foreach ($sub in 'DisabledItems', 'CrashingAddinList') {
        $path = "$Resiliency\$sub"
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $key = Get-Item -LiteralPath $path
        foreach ($name in $key.GetValueNames()) {
            if (Test-TeamsEntry $key.GetValue($name)) {
                [pscustomobject]@{ Path = $path; Name = $name; List = $sub }
            }
        }
    }
}

function Get-Issue {
    $load = Get-RegValue $AddinKey 'LoadBehavior'
    if ($null -eq $load) { $load = Get-RegValue $AddinKeyLM 'LoadBehavior' }
    if ($load -ne 3) { "LoadBehavior=$(if ($null -eq $load) { 'missing' } else { $load })" }
    if ((Get-RegValue $KeepKey $ProgId) -ne 1) { 'Not in DoNotDisableAddinList' }
    Get-DisabledEntry | ForEach-Object { "Listed in $($_.List)" }
}

# Text uses XML character codes so the file stays plain ASCII.
function Get-ToastXml {
    if ((Get-UICulture).TwoLetterISOLanguageName -eq 'sv') {
        $title  = 'Starta om Outlook'
        $body   = 'Teams-till&#228;gget i Outlook har aktiverats. St&#228;ng och starta om Outlook f&#246;r att kunna skapa Teams-m&#246;ten.'
        $button = 'OK'
    }
    else {
        $title  = 'Restart Outlook'
        $body   = 'The Teams add-in for Outlook has been enabled. Close and reopen Outlook to create Teams meetings.'
        $button = 'OK'
    }
    @"
<toast scenario="reminder">
  <visual><binding template="ToastGeneric"><text>$title</text><text>$body</text></binding></visual>
  <actions><action content="$button" arguments="dismiss" activationType="system"/></actions>
</toast>
"@
}

# A toast failure is reported but never fails the remediation.
function Show-RestartToast {
    try {
        $appKey = "HKCU:\Software\Classes\AppUserModelId\$ToastAppId"
        if (-not (Test-Path -LiteralPath $appKey)) { New-Item -Path $appKey -Force | Out-Null }
        New-ItemProperty -LiteralPath $appKey -Name DisplayName -Value $ToastSender -PropertyType String -Force | Out-Null

        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
        $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $xml.LoadXml((Get-ToastXml))
        $toast = New-Object Windows.UI.Notifications.ToastNotification $xml
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($ToastAppId).Show($toast)
        'user notified'
    }
    catch { "toast failed: $($_.Exception.Message)" }
}

try {
    if (-not (Test-ClassicOutlook)) {
        Write-Output 'OK: not applicable, classic Outlook is not installed'
        exit 0
    }
    $blocker = Get-Blocker
    if ($blocker) { Write-Output "FAILED: cannot auto-fix, $blocker"; exit 1 }

    $before = @(Get-Issue)

    # 1. Load at startup
    if (-not (Test-Path -LiteralPath $AddinKey)) {
        New-Item -Path $AddinKey -Force | Out-Null
        $text = 'Microsoft Teams Meeting Add-in for Microsoft Office'
        New-ItemProperty -LiteralPath $AddinKey -Name FriendlyName -Value $text -PropertyType String -Force | Out-Null
        New-ItemProperty -LiteralPath $AddinKey -Name Description  -Value $text -PropertyType String -Force | Out-Null
    }
    New-ItemProperty -LiteralPath $AddinKey -Name LoadBehavior -Value 3 -PropertyType DWord -Force | Out-Null

    # 2. Remove only the Teams entries from Outlook's disabled/crashed lists
    @(Get-DisabledEntry) | ForEach-Object { Remove-ItemProperty -LiteralPath $_.Path -Name $_.Name -Force }

    # 3. Stop Outlook from disabling it again for slow startup
    if (-not (Test-Path -LiteralPath $KeepKey)) { New-Item -Path $KeepKey -Force | Out-Null }
    New-ItemProperty -LiteralPath $KeepKey -Name $ProgId -Value 1 -PropertyType DWord -Force | Out-Null

    $after = @(Get-Issue)
    if ($after.Count) { Write-Output "FAILED: still not compliant, $($after -join '; ')"; exit 1 }

    # Toast only if the add-in was actually off. A missing DoNotDisableAddinList entry
    # alone does not stop the add-in from loading, so no restart is needed for it.
    $wasOff  = @($before | Where-Object { $_ -notlike 'Not in DoNotDisableAddinList*' })
    $restart = ''
    if ($wasOff.Count -and (Get-Process -Name OUTLOOK -ErrorAction SilentlyContinue)) {
        $restart = " (active after Outlook restart; $(Show-RestartToast))"
    }
    Write-Output "OK: remediated, $($before -join '; ')$restart"
    exit 0
}
catch {
    Write-Output "FAILED: $($_.Exception.Message)"
    exit 1
}
