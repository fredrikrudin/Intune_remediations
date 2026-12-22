<#
.SYNOPSIS
    Intune Remediation - Install the Intune Company Portal app without winget.

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Installs the Intune Company Portal (Microsoft.CompanyPortal) as SYSTEM
    without winget (for environments where winget is blocked).

    Method A (preferred, used when $OfflineSource is set):
      Provisions the offline Company Portal package and its dependencies for
      all users with Add-AppxProvisionedPackage. The source is a folder (local
      or UNC) or an HTTPS URL to a .zip with the package files.
      Needs no winget and no Microsoft Store access.

    Method B (fallback):
      Triggers a Store install through the MDM WMI bridge
      (EnterpriseModernAppManagement CSP, AppInstallation/StoreInstall).
      Needs no winget, but the device must reach the Microsoft Store backend.
      May install per user instead of provisioned.

    Exit codes:
      0 = Company Portal present after remediation
      1 = remediation failed

.NOTES
    Script    : Remediate-CompanyPortal.ps1
    Version   : 1.0.1
    Run as    : SYSTEM, 64-bit PowerShell
    License   : Free to use - no guarantees given

    Changelog :
      1.0.1  2026-12-22  Company name removed: neutral names and paths.
      1.0.0  2026-12-17  First version.
#>

[CmdletBinding()]
param()

#region ---- Configuration ----------------------------------------------------
$ScriptVersion      = '1.0.1'
# Folder (local/UNC) or HTTPS URL to a .zip with the offline package files.
# Empty = skip Method A.
#   UNC  : SYSTEM uses the computer account - give "Domain Computers" read access.
#   HTTPS: e.g. Azure Blob with a read-only SAS URL (works on Entra-only devices).
$OfflineSource      = ''
# MUST be identical in Detect-CompanyPortal.ps1
$RequireProvisioned = $false
# Minutes to wait for the asynchronous Method B install
$StoreWaitMinutes   = 10

$PackageName        = 'Microsoft.CompanyPortal'
$PackageFamilyName  = 'Microsoft.CompanyPortal_8wekyb3d8bbwe'
$StoreId            = '9WZDNCRFJ3PZ'
$StoreSkuId         = '0016'
$LogDir             = Join-Path $env:ProgramData 'IntuneRemediations\Logs'
$LogFile            = Join-Path $LogDir 'Intune-CompanyPortal.log'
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

function Get-CPState {
    $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue |
              Where-Object DisplayName -eq $PackageName)
    $inst = @(Get-AppxPackage -Name $PackageName -AllUsers -ErrorAction SilentlyContinue)
    $ver  = if ($prov.Count -gt 0) { $prov[0].Version } elseif ($inst.Count -gt 0) { $inst[0].Version } else { $null }
    [pscustomobject]@{
        Provisioned = ($prov.Count -gt 0)
        Installed   = ($inst.Count -gt 0)
        Version     = $ver
    }
}

function Test-Compliant {
    $s = Get-CPState
    if ($RequireProvisioned) { return $s.Provisioned }
    return ($s.Provisioned -or $s.Installed)
}
#endregion

#region ---- Method A: offline provisioning -----------------------------------
function Install-Offline {
    param([string]$Source)

    $work = $null
    try {
        if ($Source -match '^https://') {
            $work = Join-Path $env:TEMP ('CompanyPortal_' + [guid]::NewGuid().ToString('N'))
            New-Item -Path $work -ItemType Directory -Force | Out-Null
            $zip = Join-Path $work 'CompanyPortal.zip'
            Write-Log 'Method A: downloading offline package (URL not logged)'
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -Uri $Source -OutFile $zip -UseBasicParsing -ErrorAction Stop
            Expand-Archive -Path $zip -DestinationPath $work -Force
            $folder = $work
        } else {
            if (-not (Test-Path -LiteralPath $Source)) { throw "Offline source not reachable: $Source" }
            $folder = $Source
        }

        $arch  = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
        $files = @(Get-ChildItem -Path $folder -Recurse -File -Include *.appx, *.appxbundle, *.msix, *.msixbundle)

        $main = $files | Where-Object { $_.Name -like 'Microsoft.CompanyPortal*' -and $_.Extension -match 'bundle$' } |
                Select-Object -First 1
        if (-not $main) {
            $main = $files | Where-Object { $_.Name -like 'Microsoft.CompanyPortal*' } | Select-Object -First 1
        }
        if (-not $main) { throw 'No Microsoft.CompanyPortal package found in offline source' }

        $deps = @($files | Where-Object {
            $_.FullName -ne $main.FullName -and
            $_.Name -notlike 'Microsoft.CompanyPortal*' -and
            ($_.Name -match "_$arch[_.]" -or $_.Name -match '_neutral[_.]')
        })

        $license = Get-ChildItem -Path $folder -Recurse -File -Filter *.xml -ErrorAction SilentlyContinue |
                   Where-Object Name -match 'License' | Select-Object -First 1

        Write-Log "Method A: package $($main.Name), $($deps.Count) dependencies ($arch), license file: $([bool]$license)"

        $splat = @{ Online = $true; PackagePath = $main.FullName; ErrorAction = 'Stop' }
        if ($deps.Count -gt 0) { $splat.DependencyPackagePath = @($deps.FullName) }
        if ($license) { $splat.LicensePath = $license.FullName } else { $splat.SkipLicense = $true }

        Add-AppxProvisionedPackage @splat | Out-Null
        Write-Log 'Method A: Add-AppxProvisionedPackage completed'
        return $true
    } catch {
        Write-Log "ERROR Method A: $($_.Exception.Message)"
        return $false
    } finally {
        if ($work -and (Test-Path -LiteralPath $work)) {
            Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
#endregion

#region ---- Method B: MDM WMI bridge StoreInstall -----------------------------
function Install-ViaMdmBridge {
    $namespace = 'root\cimv2\mdm\dmmap'
    $className = 'MDM_EnterpriseModernAppManagement_AppInstallation01_01'
    $parentId  = './Vendor/MSFT/EnterpriseModernAppManagement/AppInstallation'
    $session   = $null
    try {
        $session = New-CimSession

        # Remove a stale instance from an earlier attempt
        Get-CimInstance -Namespace $namespace -ClassName $className -ErrorAction SilentlyContinue |
            Where-Object InstanceID -eq $PackageFamilyName |
            ForEach-Object { try { $session.DeleteInstance($namespace, $_) } catch { } }

        $instance = New-Object Microsoft.Management.Infrastructure.CimInstance $className, $namespace
        $instance.CimInstanceProperties.Add([Microsoft.Management.Infrastructure.CimProperty]::Create('ParentID',   $parentId,          'String', 'Key'))
        $instance.CimInstanceProperties.Add([Microsoft.Management.Infrastructure.CimProperty]::Create('InstanceID', $PackageFamilyName, 'String', 'Key'))

        $xml    = '<Application id="{0}" flags="0" skuid="{1}"/>' -f $StoreId, $StoreSkuId
        $params = New-Object Microsoft.Management.Infrastructure.CimMethodParametersCollection
        $params.Add([Microsoft.Management.Infrastructure.CimMethodParameter]::Create('param', [Security.SecurityElement]::Escape($xml), 'String', 'In'))

        Write-Log 'Method B: calling StoreInstallMethod through the MDM WMI bridge'
        $created = $session.CreateInstance($namespace, $instance)
        $null    = $session.InvokeMethod($namespace, $created, 'StoreInstallMethod', $params)

        # Asynchronous install - poll
        $deadline = (Get-Date).AddMinutes($StoreWaitMinutes)
        while ((Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 20
            if (Test-Compliant) {
                Write-Log 'Method B: package detected'
                return $true
            }
            $st = Get-CimInstance -Namespace $namespace -ClassName $className -ErrorAction SilentlyContinue |
                  Where-Object InstanceID -eq $PackageFamilyName | Select-Object -First 1
            if ($st) {
                Write-Log "Method B: Status=$($st.Status) Progress=$($st.ProgressStatus) LastError=$($st.LastError) $($st.LastErrorDesc)"
                if ($st.LastError -and $st.LastError -ne 0) { return $false }
            }
        }
        Write-Log "Method B: timed out after $StoreWaitMinutes min (install may still finish, detection re-checks)"
        return $false
    } catch {
        Write-Log "ERROR Method B: $($_.Exception.Message)"
        return $false
    } finally {
        if ($session) { Remove-CimSession $session -ErrorAction SilentlyContinue }
    }
}
#endregion

#region ---- Main ---------------------------------------------------------------
if (-not [Environment]::Is64BitProcess) {
    $msg = 'FAILED: script must run in 64-bit PowerShell'
    Write-Log $msg
    Write-Output $msg
    exit 1
}

if (Test-Compliant) {
    $msg = 'OK: Company Portal already present'
    Write-Log $msg
    Write-Output $msg
    exit 0
}

$Method = $null

if ($OfflineSource) {
    if ((Install-Offline -Source $OfflineSource) -and (Test-Compliant)) { $Method = 'offline provisioning' }
} else {
    Write-Log 'Method A skipped ($OfflineSource not set)'
}

if (-not $Method) {
    if ((Install-ViaMdmBridge) -and (Test-Compliant)) { $Method = 'MDM bridge StoreInstall' }
}

$s = Get-CPState
if ($Method) {
    $msg = "OK: Company Portal $($s.Version) installed via $Method (provisioned=$($s.Provisioned))"
    Write-Log $msg
    Write-Output $msg
    exit 0
}

$msg = "FAILED: Company Portal not installed (provisioned=$($s.Provisioned), installed=$($s.Installed)), see $LogFile"
Write-Log $msg
Write-Output $msg.Substring(0, [Math]::Min($msg.Length, 2000))
exit 1
#endregion
