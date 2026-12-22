<#
.SYNOPSIS
    Intune Remediation - Detect default browser favorites (Edge + Chrome).

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Checks that the managed favorites policies are set with the expected list:
      - Edge   : HKLM\SOFTWARE\Policies\Microsoft\Edge\ManagedFavorites  (REG_SZ JSON)
      - Chrome : HKLM\SOFTWARE\Policies\Google\Chrome\ManagedBookmarks   (REG_SZ JSON)
    Optionally also checks that the favorites/bookmarks bar is forced on.

    The stored JSON is compared exactly with the JSON built from the
    configuration below, so any change to the list triggers remediation.

    Exit codes:
      0 = compliant
      1 = not compliant (remediation runs)

.NOTES
    Script    : Detect-BrowserFavorites.ps1
    Version   : 1.0.1
    Run as    : SYSTEM, 64-bit PowerShell
    License   : Free to use - no guarantees given

    Changelog :
      1.0.1  2026-12-22  Company name removed: neutral names and paths.
      1.0.0  2026-11-25  First version.
#>

[CmdletBinding()]
param()

#region ---- Configuration ----------------------------------------------------
$ScriptVersion    = '1.0.1'
# Favorites. KEEP IN SYNC with Remediate-BrowserFavorites.ps1.
$FolderName       = 'Company'     # Folder shown on the favorites/bookmarks bar
$Favorites        = @(
    [ordered]@{ name = 'Intranet';       url = 'https://intranet.example.com' }
    [ordered]@{ name = 'Microsoft 365';  url = 'https://www.office.com' }
    [ordered]@{ name = 'Company Portal'; url = 'https://portal.manage.microsoft.com' }
    [ordered]@{ name = 'Tools'; children = @(
        [ordered]@{ name = 'My Account'; url = 'https://myaccount.microsoft.com' }
        [ordered]@{ name = 'My Apps';    url = 'https://myapps.microsoft.com' }
    )}
)
$ShowFavoritesBar = $true          # Also require the favorites/bookmarks bar to be forced on
$LogDir           = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile          = Join-Path $LogDir 'Intune-BrowserFavorites.log'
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

function Get-FavoritesJson {
    $list = @([ordered]@{ toplevel_name = $FolderName }) + $Favorites
    ConvertTo-Json -InputObject $list -Depth 10 -Compress
}
#endregion

#region ---- Main ---------------------------------------------------------------
$Targets = @(
    @{ Browser = 'Edge';   Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Value = 'ManagedFavorites'; BarValue = 'FavoritesBarEnabled' }
    @{ Browser = 'Chrome'; Path = 'HKLM:\SOFTWARE\Policies\Google\Chrome';  Value = 'ManagedBookmarks'; BarValue = 'BookmarkBarEnabled' }
)

$Problems = @()

try {
    $Expected = Get-FavoritesJson

    foreach ($t in $Targets) {
        $current = (Get-ItemProperty -Path $t.Path -Name $t.Value -ErrorAction SilentlyContinue).($t.Value)
        if ($null -eq $current) {
            $Problems += "$($t.Browser): favorites missing"
        }
        elseif ($current -ne $Expected) {
            $Problems += "$($t.Browser): favorites outdated"
        }

        if ($ShowFavoritesBar) {
            $bar = (Get-ItemProperty -Path $t.Path -Name $t.BarValue -ErrorAction SilentlyContinue).($t.BarValue)
            if ($bar -ne 1) {
                $Problems += "$($t.Browser): favorites bar not enabled"
            }
        }
    }
}
catch {
    $msg = "Detection error: $($_.Exception.Message)"
    Write-Log $msg
    Write-Output $msg
    exit 1
}

if ($Problems.Count -gt 0) {
    $msg = 'Not compliant - ' + ($Problems -join '; ')
    Write-Log $msg
    Write-Output $msg
    exit 1
}

$msg = 'Compliant - default favorites present in Edge and Chrome'
Write-Log $msg
Write-Output $msg
exit 0
#endregion
