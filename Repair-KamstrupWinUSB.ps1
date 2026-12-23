#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Adds the original Kamstrup USB Reader interface GUID to the Windows
    in-box WinUSB driver on Windows 11 ARM64.

.DESCRIPTION
    Targets only a connected Kamstrup USB Reader with VID 17A8 / PID 0102.
    WinUSB must already be installed manually in Device Manager.
    The script preserves other interface GUIDs, backs up the device's registry
    parameters before editing them, and restarts the device by default.

.PARAMETER Action
    Apply (default): add the Kamstrup interface GUID.
    Check: display the driver, registry value, and active interface without editing.
    Remove: remove only the Kamstrup interface GUID for an A/B test or rollback.

.PARAMETER NoRestart
    Do not restart the device automatically. Disconnect and reconnect it to the
    same USB port or restart Windows after applying or removing the GUID.

.EXAMPLE
    .\Repair-KamstrupWinUSB.ps1

.EXAMPLE
    .\Repair-KamstrupWinUSB.ps1 -Action Check

.EXAMPLE
    .\Repair-KamstrupWinUSB.ps1 -Action Remove
#>
[CmdletBinding()]
param(
    [ValidateSet('Apply', 'Check', 'Remove')]
    [string]$Action = 'Apply',

    [switch]$NoRestart
)

$ErrorActionPreference = 'Stop'
$guid = '{3C5E1462-5695-4e18-876B-F3F3D08AAF18}'
$valueName = 'DeviceInterfaceGUIDs'
$devicePattern = 'USB\VID_17A8&PID_0102\*'

# Do not edit unrelated devices or stale, disconnected instances.
$devices = @(Get-PnpDevice -PresentOnly | Where-Object {
    $_.InstanceId -like $devicePattern
})

if ($devices.Count -ne 1) {
    throw "Expected exactly one connected Kamstrup USB Reader (17A8:0102); found $($devices.Count). Check the USB connection and UTM USB sharing."
}

$device = $devices[0]
$instanceId = $device.InstanceId
$service = (Get-PnpDeviceProperty -InstanceId $instanceId `
    -KeyName 'DEVPKEY_Device_Service').Data

Write-Host "Device:     $($device.FriendlyName)"
Write-Host "Instance:   $instanceId"
Write-Host "PnP status: $($device.Status)"
Write-Host "Service:    $service"

if ($service -ne 'WinUSB') {
    throw 'The device is not using WinUSB. Install the in-box WinUSB driver manually as described in the README.'
}

$regPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$instanceId\Device Parameters"
$regKey = Get-Item -LiteralPath $regPath
$hasValue = $regKey.GetValueNames() -contains $valueName

if ($hasValue -and $regKey.GetValueKind($valueName) -ne [Microsoft.Win32.RegistryValueKind]::MultiString) {
    throw "$valueName exists with an unexpected registry value type. No changes were made."
}

[string[]]$existing = @()
if ($hasValue) {
    $existing = [string[]]$regKey.GetValue($valueName)
}

if ($Action -eq 'Check') {
    Write-Host "Kamstrup GUID present: $($existing -contains $guid)"
    Write-Host 'Configured interface GUIDs:'
    $existing | ForEach-Object { Write-Host "  $_" }
    Write-Host 'Enabled Kamstrup interfaces:'
    & pnputil.exe /enum-interfaces /enabled /class $guid
    return
}

# Change only the manufacturer-specific interface GUID.
[string[]]$updated = $existing
$changed = $false
if ($Action -eq 'Apply' -and $existing -notcontains $guid) {
    $updated = [string[]](@($existing) + @($guid))
    $changed = $true
}
elseif ($Action -eq 'Remove' -and $existing -contains $guid) {
    $updated = [string[]]@($existing | Where-Object { $_ -ne $guid })
    $changed = $true
}

if ($changed) {
    # Store a uniquely named backup before making any registry changes.
    $backupDir = Join-Path $env:LOCALAPPDATA 'KamstrupWinUSBFix\Backups'
    New-Item -Path $backupDir -ItemType Directory -Force | Out-Null
    $backupFile = Join-Path $backupDir ("DeviceParameters-{0}-{1}.reg" -f `
        (Get-Date -Format 'yyyyMMdd-HHmmss'), ([guid]::NewGuid().ToString('N')))
    $nativePath = $regPath -replace '^HKLM:', 'HKLM'

    & reg.exe export $nativePath $backupFile /y
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $backupFile)) {
        throw 'Registry backup failed. No changes were made.'
    }
    Write-Host "Registry backup: $backupFile"

    if ($updated.Count -eq 0) {
        Remove-ItemProperty -LiteralPath $regPath -Name $valueName
    }
    else {
        New-ItemProperty -LiteralPath $regPath -Name $valueName `
            -PropertyType MultiString -Value $updated -Force | Out-Null
    }
    Write-Host "Registry change completed: $Action" -ForegroundColor Green
}
else {
    Write-Host "No registry change needed for action: $Action"
}

if ($NoRestart) {
    Write-Host 'Reconnect the reader to the same USB port (and attach it to UTM again if prompted), or restart Windows.'
}
else {
    Write-Host 'Restarting the Kamstrup device...'
    & pnputil.exe /restart-device $instanceId
    if ($LASTEXITCODE -ne 0) {
        Write-Warning 'The device restart did not complete successfully. Reconnect the reader or restart Windows before testing.'
    }
}

Write-Host 'Enabled Kamstrup interfaces:'
& pnputil.exe /enum-interfaces /enabled /class $guid
Write-Host 'Run the Check action after reconnecting, then test in USB Meter Reader.'
