<#
.SYNOPSIS
    Detects whether Chrome is blocked by policy from checking for, or asking to be, default browser.
.NOTES
    Free to use - no guarantees given
    Source: https://github.com/fredrikrudin/Intune_remediations
    Name:     Detect-ChromeDefaultBrowserPrompt.ps1
    Version:  1.0.1
    Context:  SYSTEM, 64-bit PowerShell
    Exit 0 = compliant, Exit 1 = run remediation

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
        $line = '{0} [Detect v{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptVersion, $Message
        Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
    } catch { }
    Write-Output $Message.Substring(0, [Math]::Min($Message.Length, 2000))
}
#endregion

$Path  = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
$Name  = 'DefaultBrowserSettingEnabled'
$Value = 0

try {
    $current = $null
    if (Test-Path -LiteralPath $Path) {
        $current = (Get-Item -LiteralPath $Path -ErrorAction Stop).GetValue($Name, $null)
    }

    if ($null -eq $current) {
        Write-Result "NOT COMPLIANT: $Name is not set"
        exit 1
    }
    if ($current -ne $Value) {
        Write-Result "NOT COMPLIANT: $Name is $current, expected $Value"
        exit 1
    }
    Write-Result "COMPLIANT: $Name is $Value"
    exit 0
}
catch {
    Write-Result "NOT COMPLIANT: detection error: $($_.Exception.Message)"
    exit 1
}
