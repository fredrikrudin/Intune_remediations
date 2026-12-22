<#
.SYNOPSIS
    Enforces Microsoft Edge as default browser (http, https, .htm, .html) through the
    Windows default associations policy. Takes effect at the user's next sign-in.
.NOTES
    Free to use - no guarantees given
    Source: https://github.com/fredrikrudin/Intune_remediations
    Name:     Remediate-DefaultBrowserEdge.ps1
    Version:  1.0.1
    Context:  SYSTEM, 64-bit PowerShell
    Exit 0 = success, Exit 1 = failed or conflicting configuration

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
        $line = '{0} [Remediate v{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptVersion, $Message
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
    # Stop on anything that would make the result wrong or overwrite someone else's configuration
    if (-not (Get-CimInstance Win32_ComputerSystem).PartOfDomain) {
        throw 'Device is not domain joined. Use the Intune ApplicationDefaults policy for Entra joined devices.'
    }
    if (Get-RegValue $CspPath 'DefaultAssociationsConfiguration') {
        throw 'The Intune ApplicationDefaults policy is already set and takes precedence. Change it there.'
    }
    $existing = Get-RegValue $Policies[0].Path $Policies[0].Name
    if ($existing -and $existing -ne $XmlPath) {
        throw "Another default associations file is configured ($existing), probably by GPO. Merge the Edge lines into it instead."
    }
    $edge = @(${env:ProgramFiles(x86)}, $env:ProgramFiles) | Where-Object {
        $_ -and (Test-Path -LiteralPath (Join-Path $_ 'Microsoft\Edge\Application\msedge.exe'))
    }
    if (-not $edge) { throw 'Microsoft Edge is not installed.' }

    $null = New-Item -ItemType Directory -Path (Split-Path $XmlPath) -Force
    [IO.File]::WriteAllText($XmlPath, $Xml, (New-Object Text.UTF8Encoding($false)))

    foreach ($p in $Policies) {
        if (-not (Test-Path -LiteralPath $p.Path)) { $null = New-Item -Path $p.Path -Force }
        $null = New-ItemProperty -LiteralPath $p.Path -Name $p.Name -Value $p.Value -PropertyType $p.Type -Force
    }

    Write-Result 'OK: Edge set as default browser by policy. Applies at next sign-in.'
    exit 0
}
catch {
    Write-Result "FAILED: $($_.Exception.Message)"
    exit 1
}
