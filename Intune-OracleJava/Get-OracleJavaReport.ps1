<#
.SYNOPSIS
    Exports the result of the "Detect Oracle Java" Intune remediation to CSV.

.DESCRIPTION
    Free to use - no guarantees given.
    Source: https://github.com/fredrikrudin/Intune_remediations

    Reads deviceRunStates for the remediation via Microsoft Graph (beta) and
    parses the output from Detect-OracleJava.ps1 into one row per Oracle Java
    installation (plus one row per device without hits if -IncludeClean is set).

    Requires the Microsoft.Graph.Authentication module and the delegated
    permissions DeviceManagementConfiguration.Read.All and
    DeviceManagementManagedDevices.Read.All.

.PARAMETER RemediationName
    Remediation display name in Intune.

.PARAMETER OutFile
    Path to the CSV file.

.PARAMETER IncludeClean
    Also include devices without Oracle Java and devices with errors.

.EXAMPLE
    .\Get-OracleJavaReport.ps1 -RemediationName 'Swedavia - Detect Oracle Java'

.NOTES
    Name      : Get-OracleJavaReport.ps1
    Package   : Intune-OracleJava
    Version   : 1.0.0
    Date      : 2026-12-03
    License   : Free to use - no guarantees given
#>

#Requires -Modules Microsoft.Graph.Authentication
[CmdletBinding()]
param(
    [string]$RemediationName = 'Swedavia - Detect Oracle Java',
    [string]$OutFile = (Join-Path (Get-Location) ("OracleJava-Report-{0}.csv" -f (Get-Date -Format 'yyyyMMdd-HHmm'))),
    [switch]$IncludeClean
)

$ErrorActionPreference = 'Stop'

function Get-GraphAll {
    param([string]$Uri)
    $items = New-Object System.Collections.Generic.List[object]
    while ($Uri) {
        $resp = Invoke-MgGraphRequest -Method GET -Uri $Uri -OutputType PSObject
        foreach ($v in $resp.value) { $items.Add($v) }
        $Uri = $resp.'@odata.nextLink'
    }
    return $items
}

Connect-MgGraph -Scopes 'DeviceManagementConfiguration.Read.All', 'DeviceManagementManagedDevices.Read.All' -NoWelcome

$scripts = Get-GraphAll -Uri 'https://graph.microsoft.com/beta/deviceManagement/deviceHealthScripts?$select=id,displayName'
$remediation = @($scripts | Where-Object { $_.displayName -eq $RemediationName })

if ($remediation.Count -ne 1) {
    throw "Found $($remediation.Count) remediation(s) named '$RemediationName'. Check the name in Intune."
}
$id = $remediation[0].id
Write-Host "Remediation: $RemediationName ($id)"

$runStates = Get-GraphAll -Uri ("https://graph.microsoft.com/beta/deviceManagement/deviceHealthScripts/$id/deviceRunStates" +
    '?$expand=managedDevice($select=deviceName,userPrincipalName,osVersion,serialNumber)')
Write-Host "Devices with run status: $($runStates.Count)"

$rows = foreach ($rs in $runStates) {
    $out    = [string]$rs.preRemediationDetectionScriptOutput
    $base   = [ordered]@{
        DeviceName     = $rs.managedDevice.deviceName
        User           = $rs.managedDevice.userPrincipalName
        SerialNumber   = $rs.managedDevice.serialNumber
        OSVersion      = $rs.managedDevice.osVersion
        DetectionState = $rs.detectionState
        LastUpdate     = $rs.lastStateUpdateDateTime
    }

    if ($out -match '^FOUND (\d+) \|\| (.*)$') {
        $count    = [int]$Matches[1]
        $itemsRaw = $Matches[2] -split ' \|\| '
        $truncated = ($itemsRaw.Count -lt $count) -or ($out.EndsWith('...'))

        foreach ($item in $itemsRaw) {
            $p = $item -split ' \| '
            $row = [ordered]@{}; foreach ($k in $base.Keys) { $row[$k] = $base[$k] }
            $row.Status    = 'OracleJava'
            $row.Count     = $count
            $row.Name      = $p[0]
            $row.Version   = if ($p.Count -gt 1) { $p[1] } else { '' }
            $row.Arch      = if ($p.Count -gt 2) { $p[2] } else { '' }
            $row.Build     = if ($p.Count -gt 3) { $p[3] } else { '' }
            $row.Path      = if ($p.Count -gt 4) { $p[4] } else { '' }
            $row.Truncated = $truncated
            [pscustomobject]$row
        }
    }
    elseif ($IncludeClean) {
        $row = [ordered]@{}; foreach ($k in $base.Keys) { $row[$k] = $base[$k] }
        $row.Status    = if ($out -like 'OK:*') { 'Clean' } elseif ($out -like 'ERROR:*') { 'Error' } else { 'NoData' }
        $row.Count     = 0
        $row.Name      = ''
        $row.Version   = ''
        $row.Arch      = ''
        $row.Build     = ''
        $row.Path      = if ($out -like 'ERROR:*') { $out } else { '' }
        $row.Truncated = $false
        [pscustomobject]$row
    }
}

$rows = @($rows)
$rows | Export-Csv -LiteralPath $OutFile -NoTypeInformation -Encoding UTF8 -Delimiter ';'

$devicesWithJava = @($rows | Where-Object Status -eq 'OracleJava' | Select-Object -ExpandProperty DeviceName -Unique).Count
Write-Host "Devices with Oracle Java: $devicesWithJava"
Write-Host "Installations: $(@($rows | Where-Object Status -eq 'OracleJava').Count)"
Write-Host "CSV: $OutFile"
