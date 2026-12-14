# Copyright (C) 2026 The Gesher Authors; SPDX-License-Identifier: Apache-2.0
# Settings > Notifications, the battery percentage switch and Settings > Bluetooth.
# Dot-sourced by gesher-control-panel.ps1, so it shares the panel's script scope.

# The native renderer and Settings both read HKCU (one desktop-user preference).
# Do not rewrite Android's channel importance, posting permissions or histories.
$notifyKey = 'Software\Gesher\Notifications'
$notifyWindows = $window.FindName('AndroidNotifyWindows')
$notifyAndroid = $window.FindName('AndroidNotifyAndroid')
$script:LoadingNotifyChoice = $true
try {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($notifyKey)
    $mode = if ($key) { [int]$key.GetValue('PopupStyle', 0) } else { 0 }
    if ($key) { $key.Dispose() }
    $notifyAndroid.IsChecked = ($mode -eq 1)
    $notifyWindows.IsChecked = ($mode -ne 1)
} finally { $script:LoadingNotifyChoice = $false }
$saveNotifyChoice = {
    if ($script:LoadingNotifyChoice) { return }
    try {
        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($notifyKey)
        try { $key.SetValue('PopupStyle', [int]$(if ($notifyAndroid.IsChecked) { 1 } else { 0 }),
                             [Microsoft.Win32.RegistryValueKind]::DWord) }
        finally { $key.Dispose() }
    } catch { Write-PanelLog "Android notification style: $($_.Exception.Message)" }
}
$notifyWindows.Add_Checked($saveNotifyChoice)
$notifyAndroid.Add_Checked($saveNotifyChoice)

$batteryPercentSwitch = $window.FindName('AndroidShowBatteryPercentage')
$batteryPercentSwitch.IsChecked = [bool]$script:AndroidHostPrefs.ShowBatteryPercent
$batteryPercentSwitch.Add_Checked({
    $script:AndroidHostPrefs.ShowBatteryPercent = $true
    Set-AndroidBatteryPreference $script:AndroidHostPrefs.File $true
    Update-AndroidHostIndicators -Force
})
$batteryPercentSwitch.Add_Unchecked({
    $script:AndroidHostPrefs.ShowBatteryPercent = $false
    Set-AndroidBatteryPreference $script:AndroidHostPrefs.File $false
    Update-AndroidHostIndicators -Force
})
($window.FindName('AndroidBluetoothOpenWindows')).Add_Click({
    try { Start-Process -FilePath 'explorer.exe' -ArgumentList 'ms-settings:bluetooth' }
    catch { Write-PanelLog "open Windows Bluetooth: $($_.Exception.Message)" }
})
($window.FindName('AndroidBluetoothRefresh')).Add_Click({ Update-AndroidHostIndicators -Force })
