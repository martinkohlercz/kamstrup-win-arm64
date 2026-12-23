# Kamstrup USB Meter Reader on Windows 11 ARM64 (UTM / Apple Silicon)

A workaround for using a Kamstrup USB Reader with the Kamstrup USB Meter Reader application on Windows 11 ARM64, running in UTM on an Apple Silicon Mac.

The original legacy driver package does not install on ARM64. The workaround uses the signed, built-in Microsoft WinUSB driver and registers the original Kamstrup device interface GUID so the application can discover the reader.

> This is an unofficial community workaround, not a driver package or an official Kamstrup product. Use it at your own risk. No vendor binaries are included.

## Confirmed setup

| Component | Configuration |
| --- | --- |
| Host | Apple Silicon Mac (M5) |
| Virtual machine | UTM |
| Guest OS | Windows 11 ARM64 |
| Hardware | Kamstrup USB Reader |
| USB vendor ID | `17A8` |
| USB product ID | `0102` |
| Legacy driver | KamUSB.inf, version 6.7.2.0, October 14, 2015 |

In this setup, the reader was not recognized by the application without the interface GUID. Installing the in-box WinUSB driver and adding the GUID restored detection. Removing the GUID confirmed that the registry change was required.

The exact Windows build, UTM version and application version were not recorded. Other Kamstrup models, product IDs, host configurations and Windows builds have not been verified. This does not claim that all meter-reading operations or firmware updates have been tested.

## Why the original installer fails

The original `KamUSB.inf` supports **NTx86** and **NTamd64**, but does not include an **NTarm64** model section. It also references legacy x86/x64 co-installers. Windows 11 ARM64 can emulate many x86/x64 applications, but requires native kernel-mode drivers.

The legacy INF uses the standard `winusb.sys` function driver and specifies the following device interface GUID as a `REG_MULTI_SZ` registry value:

```text
DeviceInterfaceGUIDs
{3C5E1462-5695-4e18-876B-F3F3D08AAF18}
```

WinUSB is already included in Windows 11 ARM64. The key is to bind the built-in driver to the USB Reader and configure the original interface GUID.

## Requirements

- Windows 11 ARM64 in UTM, with administrator access.
- A connected Kamstrup USB Reader with hardware ID `USB\VID_17A8&PID_0102`.
- Kamstrup USB Meter Reader installed from the official My Kamstrup software portal. Obtain the application yourself; it is not included here.
- Windows PowerShell 5.1 or later.
- The script in this repository.

No changes to Secure Boot or driver signature enforcement are required.

## Installation

### 1. Connect the reader to the virtual machine

1. Shut down the virtual machine before changing its hardware settings.
2. In the UTM VM configuration, ensure USB support and USB sharing are enabled.
3. Start Windows, plug in the USB Reader and select it from the USB menu in the UTM toolbar. Approve the USB accessory in macOS if prompted.
4. Open **Device Manager** and find the Kamstrup USB Meter Reader, usually under **Other devices** if it has no driver.
5. Check **Properties → Details → Hardware Ids**. Confirm that `USB\VID_17A8&PID_0102` is listed.

If the reader is missing, verify the physical USB connection, try another port or data-capable adapter, and make sure UTM has attached it to the guest. The registry fix cannot help a disconnected device.

### 2. Install the built-in WinUSB driver

In Device Manager:

1. Right-click the Kamstrup USB Meter Reader and select **Update driver**.
2. Select **Browse my computer for drivers**.
3. Select **Let me pick from a list of available drivers on my computer**.
4. Select the device type **Universal Serial Bus devices** and click **Next**.
5. Select **WinUsb Device** (in the manufacturer and model lists, where applicable). Use the built-in Microsoft driver, not an unrelated third-party package.
6. Click **Next**. Windows may warn that it cannot verify that this driver is compatible. Confirm only after verifying that the selected device is the Kamstrup reader and the driver is WinUSB.
7. Verify that installation completes without an error.

The device may now have the generic name **WinUsb Device**. This is expected. Do not select or replace the driver of any other USB device.

### 3. Add the Kamstrup device interface GUID

Close the USB Meter Reader application. Open Windows PowerShell **as administrator**, change to the directory containing the downloaded script, review its contents and run:

```powershell
.\Repair-KamstrupWinUSB.ps1
```

If execution of the reviewed local script is restricted, use a temporary policy for the current PowerShell session only:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned
```

If the script was downloaded from the Internet and Windows marks it as such, after reviewing and trusting its contents you can unblock that specific file:

```powershell
Unblock-File -LiteralPath .\Repair-KamstrupWinUSB.ps1
.\Repair-KamstrupWinUSB.ps1
```

A managed Group Policy may override this setting. Do not bypass an organization's policy. Close the PowerShell window when finished; the process-scoped policy is not permanent.

The script:

- Locates exactly one connected reader with VID/PID `17A8:0102`.
- Verifies that its driver service is WinUSB.
- Backs up the reader's device parameters before writing.
- Adds the original Kamstrup GUID without replacing other GUIDs.
- Restarts the reader so WinUSB can register the interface.
- Displays the enabled interface information for verification.

If the device restart fails or UTM disconnects the reader, unplug and reconnect it to the same port, attach it to the guest again, or restart Windows. The script supports `-NoRestart` if you prefer to do this yourself.

### 4. Verify

Run:

```powershell
.\Repair-KamstrupWinUSB.ps1 -Action Check
```

The output should show the WinUSB service, the original Kamstrup GUID in the registry, and an enabled interface corresponding to the connected reader. You can also query PnPUtil directly:

```powershell
pnputil /enum-interfaces /enabled /class "{3C5E1462-5695-4e18-876B-F3F3D08AAF18}"
```

Restart the Kamstrup USB Meter Reader application and verify that the reader is detected and can communicate. A registry value alone does not establish that the application works.

## A/B test and rollback

To verify whether the interface GUID is necessary, keep the in-box WinUSB driver installed, close the application, and remove only the Kamstrup GUID:

```powershell
.\Repair-KamstrupWinUSB.ps1 -Action Remove
```

The script backs up the current registry parameters, removes the one specific GUID (leaving other interface GUIDs intact) and restarts the reader. It does not uninstall WinUSB or the Kamstrup application. Make sure the custom interface is no longer enabled before testing; reconnect the reader or restart Windows if necessary.

If the application no longer recognizes the reader, apply the fix again:

```powershell
.\Repair-KamstrupWinUSB.ps1
```

Registry backups are saved in `%LOCALAPPDATA%\KamstrupWinUSBFix\Backups`. Review the backup and confirm that it belongs to the same device instance before restoring it. Registry import merges data and does not remove a value that was absent from a backup, so use the script's Remove action if the intention is to remove this particular GUID.

If a complete device reset is required, remove **only the Kamstrup reader** in Device Manager, reconnect it, and repeat the manual WinUSB installation. Do not delete the built-in Microsoft WinUSB driver or USB controller drivers. Keep application data and licenses backed up if uninstalling the application separately.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Reader does not appear in Windows | Check physical contact and adapter, macOS accessory approval and UTM USB sharing. |
| Original installer fails on ARM64 | Use the built-in WinUSB procedure rather than the old x86/x64 driver package. |
| Script cannot find the reader | Ensure it is connected to the guest and verify the exact hardware ID. This script deliberately targets PID 0102 only. |
| Script reports that WinUSB is not installed | Complete the manual driver installation first. |
| Registry was changed but reader is not found | Restart/reconnect the reader, verify the active interface with the Check action, and restart the application. |
| Interface is enabled but the application still fails | The remaining issue may involve application compatibility, USB transport, or the hardware; this workaround does not guarantee all features. |

## References

- [Microsoft: WinUSB installation and DeviceInterfaceGUIDs](https://learn.microsoft.com/windows-hardware/drivers/usbcon/winusb-installation)
- [Microsoft: How emulation works on Arm](https://learn.microsoft.com/windows/arm/apps-on-arm-x86-emulation)
- [Microsoft: PnPUtil command syntax](https://learn.microsoft.com/windows-hardware/drivers/devtest/pnputil-command-syntax)
- [Microsoft: PowerShell execution policies](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_execution_policies)
- [UTM: USB sharing documentation](https://docs.getutm.app/guest-support/sharing/usb/)
- [My Kamstrup software portal](https://apps.kamstrup.com/)

## Project status

The manual installation and the GUID modification were confirmed on the setup described above. The repository script packages that procedure with additional safety checks, backups and rollback options; this revised script should be tested on the same hardware before publishing a release.

Kamstrup is the property of its respective owner. This project is not affiliated with or endorsed by Kamstrup, Microsoft or UTM.
