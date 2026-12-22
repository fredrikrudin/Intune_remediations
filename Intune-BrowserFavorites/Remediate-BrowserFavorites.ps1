<#
.SYNOPSIS
    Intune Remediation - Set default browser favorites (Edge + Chrome).

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Writes the managed favorites policies for all users on the device:
      - Edge   : HKLM\SOFTWARE\Policies\Microsoft\Edge\ManagedFavorites  (REG_SZ JSON)
      - Chrome : HKLM\SOFTWARE\Policies\Google\Chrome\ManagedBookmarks   (REG_SZ JSON)
    Optionally forces the favorites/bookmarks bar on
    (FavoritesBarEnabled / BookmarkBarEnabled = 1).

    The browsers show the list as a locked folder on the favorites bar.
    Users cannot edit or delete it; their own favorites are untouched.
    Changes are picked up at the next policy refresh (about 15 min) or
    browser restart.

    Exit codes:
      0 = success
      1 = failure

.NOTES
    Script    : Remediate-BrowserFavorites.ps1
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
# Favorites. KEEP IN SYNC with Detect-BrowserFavorites.ps1.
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
$ShowFavoritesBar = $true          # Also force the favorites/bookmarks bar on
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
        $line = '{0} [Remediate v{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptVersion, $Message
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

$Errors = @()

try {
    $Json = Get-FavoritesJson
}
catch {
    $msg = "Remediation failed - could not build favorites JSON: $($_.Exception.Message)"
    Write-Log $msg
    Write-Output $msg
    exit 1
}

foreach ($t in $Targets) {
    try {
        if (-not (Test-Path -LiteralPath $t.Path)) {
            New-Item -Path $t.Path -Force | Out-Null
        }

        New-ItemProperty -Path $t.Path -Name $t.Value -Value $Json -PropertyType String -Force | Out-Null
        Write-Log "$($t.Browser): set $($t.Value)"

        if ($ShowFavoritesBar) {
            New-ItemProperty -Path $t.Path -Name $t.BarValue -Value 1 -PropertyType DWord -Force | Out-Null
            Write-Log "$($t.Browser): set $($t.BarValue) = 1"
        }
    }
    catch {
        $Errors += "$($t.Browser): $($_.Exception.Message)"
    }
}

if ($Errors.Count -gt 0) {
    $msg = 'Remediation failed - ' + ($Errors -join '; ')
    Write-Log $msg
    Write-Output $msg
    exit 1
}

$msg = 'Remediated - default favorites set for Edge and Chrome'
Write-Log $msg
Write-Output $msg
exit 0
#endregion
