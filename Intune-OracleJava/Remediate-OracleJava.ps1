<#
.SYNOPSIS
    Intune Remediation - Uninstall Oracle Java.

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Uninstalls Oracle Java (JRE/JDK) found by Detect-OracleJava.ps1.

    What is removed:
      - All Oracle Java products registered in Uninstall (HKLM 64/32-bit).
        Oracle only ships installers for Oracle JDK/JRE (commercial builds);
        Oracle OpenJDK is zip-only, so registered = commercial.
        MSI products  -> msiexec /x {ProductCode} /qn /norestart
        Non-MSI       -> QuietUninstallString if present, otherwise logged as manual.
      - "Java Auto Updater" (Oracle) left behind by Java 8.
      - Optional ($RemoveDiskOnlyCommercial): unregistered folders with a
        commercial Oracle build (BUILD_TYPE="commercial") under Program Files\Java.

    What is NOT removed:
      - Oracle OpenJDK (openjdk?) and other vendors (Microsoft, Temurin, Corretto, Azul).
      - Installations matching $ExcludeNamePattern / $ExcludePathPattern.
      - Per-user installs (HKU) - logged only.

    Running java.exe/javaw.exe/javaws.exe/jp2launcher.exe from the folder being
    removed are stopped first if $StopJavaProcesses = $true.

    Exit codes:
      0 = all removals succeeded (reboot may be pending, 3010)
      1 = one or more removals failed / manual action needed

    Local log : %ProgramData%\IntuneRemediations\Logs\Intune-OracleJava.log
    MSI logs  : %ProgramData%\IntuneRemediations\Logs\Intune-OracleJava-msi-<ProductCode>.log

.NOTES
    Name      : Remediate-OracleJava.ps1
    Package   : Intune-OracleJava
    Version   : 1.1.1
    Date      : 2026-12-03
    Run as    : SYSTEM, 64-bit PowerShell
    License   : Free to use - no guarantees given

    Changelog :
      1.1.1  2026-12-22  Company name removed: neutral names and paths.
      1.1.0  2026-12-03  First version (package 1.1.0).
#>

[CmdletBinding()]
param()

#region ---- Configuration ----------------------------------------------------
$ScriptVersion            = '1.1.1'
# Exclusions (regex, '' = none). KEEP IN SYNC with Detect-OracleJava.ps1.
$ExcludeNamePattern       = ''
$ExcludePathPattern       = ''
$StopJavaProcesses        = $true    # Stop Java processes running from the folder before uninstall
$RemoveAutoUpdater        = $true    # Also remove "Java Auto Updater"
$RemoveDiskOnlyCommercial = $false   # Delete unregistered commercial Oracle folders under Program Files\Java
$MsiTimeoutMinutes        = 15
$LogDir                   = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile                  = Join-Path $LogDir 'Intune-OracleJava.log'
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

function Test-Excluded {
    param([string]$Name, [string]$Path)
    if ($ExcludeNamePattern -and $Name -match $ExcludeNamePattern) { return $true }
    if ($ExcludePathPattern -and $Path -and $Path -match $ExcludePathPattern) { return $true }
    return $false
}

function Read-JavaReleaseFile {
    param([string]$JavaHome)
    $result = @{}
    $file = Join-Path $JavaHome 'release'
    if (Test-Path -LiteralPath $file) {
        foreach ($line in (Get-Content -LiteralPath $file -ErrorAction SilentlyContinue)) {
            if ($line -match '^\s*([A-Z_]+)\s*=\s*"?(.*?)"?\s*$') { $result[$Matches[1]] = $Matches[2] }
        }
    }
    return $result
}

function Stop-JavaFromFolder {
    param([string]$Folder)
    if (-not $StopJavaProcesses -or [string]::IsNullOrWhiteSpace($Folder)) { return }
    $prefix = $Folder.TrimEnd('\') + '\'
    Get-Process -Name java, javaw, javaws, jp2launcher -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -and $_.Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) } |
        ForEach-Object {
            Write-Log "Stopping process $($_.Name) (PID $($_.Id)) $($_.Path)"
            try { Stop-Process -Id $_.Id -Force -ErrorAction Stop } catch { Write-Log "Could not stop PID $($_.Id): $($_.Exception.Message)" }
        }
}

function Get-OracleUninstallEntries {
    param([switch]$IncludeAutoUpdater)
    $paths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($p in $paths) {
        Get-ItemProperty -Path $p -ErrorAction SilentlyContinue |
            Where-Object {
                $_.DisplayName -and $_.Publisher -match 'Oracle' -and (
                    ($_.DisplayName -match '^Java\b|Java\(TM\)|Java SE|^JDK\b' -and $_.DisplayName -notmatch 'Auto Updater') -or
                    ($IncludeAutoUpdater -and $_.DisplayName -match 'Java Auto Updater')
                )
            }
    }
}

function Invoke-OracleUninstall {
    param($Entry)

    $name = $Entry.DisplayName
    $code = $Entry.PSChildName
    $path = ([string]$Entry.InstallLocation).Trim().TrimEnd('\')

    Stop-JavaFromFolder -Folder $path

    $isMsi = ($Entry.WindowsInstaller -eq 1) -or ($Entry.UninstallString -match 'msiexec') -or ($code -match '^\{[0-9A-F-]{36}\}$')

    if ($isMsi -and $code -match '^\{[0-9A-F-]{36}\}$') {
        $msiLog = Join-Path $LogDir ("Intune-OracleJava-msi-{0}.log" -f $code.Trim('{}'))
        $msiArgs = "/x $code /qn /norestart /l*v `"$msiLog`""
        Write-Log "Uninstalling (MSI): $name $($Entry.DisplayVersion) $code"
        $proc = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList $msiArgs -PassThru -WindowStyle Hidden
        if (-not $proc.WaitForExit($MsiTimeoutMinutes * 60 * 1000)) {
            Write-Log "Timeout after $MsiTimeoutMinutes min: $name"
            return $false
        }
        $rc = $proc.ExitCode
        switch ($rc) {
            0     { Write-Log "OK: $name";                               return $true }
            3010  { Write-Log "OK (reboot required): $name";             return $true }
            1641  { Write-Log "OK (reboot initiated): $name";            return $true }
            1605  { Write-Log "Already gone (1605): $name";              return $true }
            default { Write-Log "FAILED ($rc): $name. See $msiLog";      return $false }
        }
    }

    if ($Entry.QuietUninstallString) {
        Write-Log "Uninstalling (QuietUninstallString): $name -> $($Entry.QuietUninstallString)"
        $proc = Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList "/c `"$($Entry.QuietUninstallString)`"" -PassThru -WindowStyle Hidden
        if (-not $proc.WaitForExit($MsiTimeoutMinutes * 60 * 1000)) { Write-Log "Timeout: $name"; return $false }
        if ($proc.ExitCode -in 0, 3010, 1641) { Write-Log "OK ($($proc.ExitCode)): $name"; return $true }
        Write-Log "FAILED ($($proc.ExitCode)): $name"
        return $false
    }

    Write-Log "MANUAL: no silent uninstall for $name ($code). UninstallString: $($Entry.UninstallString)"
    return $false
}
#endregion

#region ---- Main ---------------------------------------------------------------
$failed  = 0
$removed = 0
$skipped = 0

try {
    Write-Log "Start. StopJavaProcesses=$StopJavaProcesses RemoveAutoUpdater=$RemoveAutoUpdater RemoveDiskOnlyCommercial=$RemoveDiskOnlyCommercial"

    # 1. Registered Oracle Java (machine)
    $entries = @(Get-OracleUninstallEntries)
    foreach ($e in $entries) {
        $path = ([string]$e.InstallLocation).Trim().TrimEnd('\')
        if (Test-Excluded -Name $e.DisplayName -Path $path) {
            Write-Log "Excluded, keeping: $($e.DisplayName) | $path"
            $skipped++
            continue
        }
        if (Invoke-OracleUninstall -Entry $e) { $removed++ } else { $failed++ }
    }

    # 2. Java Auto Updater
    if ($RemoveAutoUpdater) {
        Get-OracleUninstallEntries -IncludeAutoUpdater |
            Where-Object { $_.DisplayName -match 'Java Auto Updater' } |
            ForEach-Object { [void](Invoke-OracleUninstall -Entry $_) }   # do not fail remediation on updater
    }

    # 3. Per-user installs (log only)
    Get-ChildItem -Path 'Registry::HKEY_USERS' -ErrorAction SilentlyContinue |
        Where-Object { $_.PSChildName -match '^S-1-(5-21|12-1)-[\d-]+$' } |
        ForEach-Object {
            Get-ItemProperty -Path "Registry::HKEY_USERS\$($_.PSChildName)\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue |
                Where-Object { $_.DisplayName -and $_.Publisher -match 'Oracle' -and $_.DisplayName -match '^Java\b|Java\(TM\)|Java SE|^JDK\b' -and $_.DisplayName -notmatch 'Auto Updater' } |
                ForEach-Object { Write-Log "MANUAL (per-user install): $($_.DisplayName) in $($_.PSPath)"; $failed++ }
        }

    # 4. Optional: unregistered commercial folders under Program Files\Java
    if ($RemoveDiskOnlyCommercial) {
        $pf   = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }
        $roots = @((Join-Path $pf 'Java'))
        if (${env:ProgramFiles(x86)}) { $roots += (Join-Path ${env:ProgramFiles(x86)} 'Java') }

        foreach ($root in $roots) {
            if (-not (Test-Path -LiteralPath $root)) { continue }
            Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                $javaHome = $_.FullName
                $javaExe  = Join-Path $javaHome 'bin\java.exe'
                if (-not (Test-Path -LiteralPath $javaExe)) { return }
                if ((Get-Item -LiteralPath $javaExe).VersionInfo.CompanyName -notmatch 'Oracle') { return }
                $rel = Read-JavaReleaseFile -JavaHome $javaHome
                if ($rel['BUILD_TYPE'] -ne 'commercial') { return }
                if (Test-Excluded -Name "Oracle Java $($rel['JAVA_VERSION'])" -Path $javaHome) {
                    Write-Log "Excluded, keeping folder: $javaHome"; return
                }
                Stop-JavaFromFolder -Folder $javaHome
                try {
                    Remove-Item -LiteralPath $javaHome -Recurse -Force -ErrorAction Stop
                    Write-Log "Deleted unregistered commercial folder: $javaHome"
                    $removed++
                } catch {
                    Write-Log "FAILED to delete $javaHome : $($_.Exception.Message)"
                    $failed++
                }
            }
        }
    }

    # 5. Clean up dead Oracle javapath entries in machine PATH
    try {
        $envKey  = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
        $rawPath = (Get-Item -LiteralPath $envKey).GetValue('Path', '', 'DoNotExpandEnvironmentNames')
        $parts   = $rawPath -split ';' | Where-Object { $_ -ne '' }
        $keep    = foreach ($part in $parts) {
            $expanded = [Environment]::ExpandEnvironmentVariables($part)
            if ($part -match '\\Oracle\\Java\\javapath' -and -not (Test-Path -LiteralPath $expanded)) {
                Write-Log "Removing dead PATH entry: $part"
            } else { $part }
        }
        $newPath = ($keep -join ';')
        if ($newPath -ne ($parts -join ';')) {
            Set-ItemProperty -LiteralPath $envKey -Name 'Path' -Value $newPath -Type ExpandString
        }
    } catch { Write-Log "PATH cleanup failed: $($_.Exception.Message)" }

    $msg = "Removed: $removed. Failed/manual: $failed. Excluded: $skipped."
    Write-Log "Done. $msg"
    Write-Output $msg
    if ($failed -gt 0) { exit 1 } else { exit 0 }
}
catch {
    $msg = "ERROR: $($_.Exception.Message)"
    Write-Log $msg
    Write-Output $msg
    exit 1
}
#endregion
