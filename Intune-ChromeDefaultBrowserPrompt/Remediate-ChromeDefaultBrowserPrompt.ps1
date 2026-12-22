<#
.SYNOPSIS
    Sets the Chrome policy DefaultBrowserSettingEnabled to 0, so Chrome stops checking
    whether it is default browser and stops asking to become it.
.NOTES
    Free to use - no guarantees given
    Source: https://github.com/fredrikrudin/Intune_remediations
    Name:     Remediate-ChromeDefaultBrowserPrompt.ps1
    Version:  1.0.1
    Context:  SYSTEM, 64-bit PowerShell
    Exit 0 = success, Exit 1 = failed
    Rollback: delete the value DefaultBrowserSettingEnabled from the key below

    Changelog:
      1.0.1  2026-12-22  Company name removed: neutral names and paths.
      1.0.0  2026-12-18  First version.
#>

#region ---- Logging ------------------------------------------------------------
$ScriptVersion = '1.0.1'
$LogDir        = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile       = Join-Path $LogDir 'Intune-ChromeDefaultBrowserPrompt.log'

function Write-Result {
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
    Write-Output $Message.Substring(0, [Math]::Min($Message.Length, 2000))
}
#endregion

$ErrorActionPreference = 'Stop'

$Path  = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
$Name  = 'DefaultBrowserSettingEnabled'
$Value = 0

try {
    # Create the key only if missing, so other Chrome policies are left untouched
    if (-not (Test-Path -LiteralPath $Path)) {
        $null = New-Item -Path $Path -Force
    }
    $null = New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType DWord -Force

    $current = (Get-Item -LiteralPath $Path).GetValue($Name, $null)
    if ($current -ne $Value) { throw "$Name is '$current' after write, expected $Value" }

    Write-Result "OK: $Name set to $Value. Restart Chrome to apply."
    exit 0
}
catch {
    Write-Result "FAILED: $($_.Exception.Message)"
    exit 1
}
