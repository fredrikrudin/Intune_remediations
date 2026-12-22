<#
.SYNOPSIS
    Detects whether the Teams Meeting add-in is enabled in classic Outlook.
.DESCRIPTION
    Exit 0 = enabled or not applicable. Exit 1 = needs remediation.
.NOTES
    Free to use - no guarantees given
    Source: https://github.com/fredrikrudin/Intune_remediations
    Name:    Detect-TeamsOutlookAddin.ps1
    Version: 1.1.1
    Date:    2026-12-22
    Changelog:
      1.1.1  2026-12-22  Toast only when the add-in was actually turned off.
      1.1.0  2026-12-22  Toast asking the user to restart Outlook.
      1.0.0  2026-12-22  First version.
    Context: Logged-on user, 64-bit PowerShell
#>

$ErrorActionPreference = 'Stop'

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

try {
    if (-not (Test-ClassicOutlook)) {
        Write-Output 'COMPLIANT: not applicable, classic Outlook is not installed'
        exit 0
    }
    $blocker = Get-Blocker
    if ($blocker) { Write-Output "NOT COMPLIANT: cannot auto-fix, $blocker"; exit 1 }

    $issues = @(Get-Issue)
    if ($issues.Count) { Write-Output "NOT COMPLIANT: $($issues -join '; ')"; exit 1 }

    Write-Output 'COMPLIANT: Teams add-in is enabled'
    exit 0
}
catch {
    Write-Output "NOT COMPLIANT: detection error, $($_.Exception.Message)"
    exit 1
}
