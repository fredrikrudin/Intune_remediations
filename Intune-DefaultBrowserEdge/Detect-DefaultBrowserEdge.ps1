<#
.SYNOPSIS
    Detects whether Microsoft Edge is enforced as default browser (http, https, .htm, .html).
.NOTES
    Free to use - no guarantees given
    Source: https://github.com/fredrikrudin/Intune_remediations
    Name:     Detect-DefaultBrowserEdge.ps1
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
$LogFile       = Join-Path $LogDir 'Intune-DefaultBrowserEdge.log'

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

$ErrorActionPreference = 'Stop'

# --- Keep this block identical in both scripts ---
$XmlPath = Join-Path $env:ProgramFiles 'IntuneRemediations\DefaultApps\DefaultAssociations.xml'
$Xml = @'
<?xml version="1.0" encoding="UTF-8"?>
<DefaultAssociations>
  <Association Identifier=".htm" ProgId="MSEdgeHTM" ApplicationName="Microsoft Edge" />
  <Association Identifier=".html" ProgId="MSEdgeHTM" ApplicationName="Microsoft Edge" />
  <Association Identifier="http" ProgId="MSEdgeHTM" ApplicationName="Microsoft Edge" />
  <Association Identifier="https" ProgId="MSEdgeHTM" ApplicationName="Microsoft Edge" />
</DefaultAssociations>
'@
$Policies = @(
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'DefaultAssociationsConfiguration'; Value = $XmlPath; Type = 'String' }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge';           Name = 'DefaultBrowserSettingEnabled';     Value = 1;        Type = 'DWord'  }
    @{ Path = 'HKLM:\SOFTWARE\Policies\Google\Chrome';            Name = 'DefaultBrowserSettingEnabled';     Value = 0;        Type = 'DWord'  }
)
$CspPath = 'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\ApplicationDefaults'

function Get-RegValue {
    param([string]$Path, [string]$Name)
    $item = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue
    if ($null -ne $item) { $item.$Name }
}
# --- End of shared block ---

try {
    $issues = @()

    if (-not (Get-CimInstance Win32_ComputerSystem).PartOfDomain) {
        $issues += 'Not domain joined (use the Intune policy instead)'
    }
    if (Get-RegValue $CspPath 'DefaultAssociationsConfiguration') {
        $issues += 'Intune ApplicationDefaults policy is also set and overrides this'
    }

    if (Test-Path -LiteralPath $XmlPath) {
        $current = [IO.File]::ReadAllText($XmlPath)
        if (($current -replace '\s+', ' ').Trim() -ne ($Xml -replace '\s+', ' ').Trim()) { $issues += 'XML differs' }
    } else {
        $issues += 'XML missing'
    }

    foreach ($p in $Policies) {
        if ((Get-RegValue $p.Path $p.Name) -ne $p.Value) { $issues += "$($p.Path)\$($p.Name) not set" }
    }

    # Information only: what signed-in users have right now. Changes at their next sign-in.
    $users = foreach ($hive in Get-ChildItem 'Registry::HKEY_USERS' -ErrorAction SilentlyContinue) {
        if ($hive.PSChildName -match '^S-1-(5-21|12-1)-[\d-]+$') {
            $key = "Registry::HKEY_USERS\$($hive.PSChildName)\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice"
            $progId = Get-RegValue $key 'ProgId'
            if ($progId) { $progId } else { 'unset' }
        }
    }
    $info = "Current https handler: $(if ($users) { $users -join ', ' } else { 'no user signed in' })"

    if ($issues) {
        Write-Result "NOT COMPLIANT: $($issues -join '; ') | $info"
        exit 1
    }
    Write-Result "COMPLIANT | $info"
    exit 0
}
catch {
    Write-Result "NOT COMPLIANT: detection error: $($_.Exception.Message)"
    exit 1
}
