# Copyright (C) 2026 The Gesher Authors; SPDX-License-Identifier: Apache-2.0
# Android Settings navigation: the launcher home, Settings pages, the back stack, recent
# apps and the status bar.
# Dot-sourced by gesher-control-panel.ps1; runs in its scope.

# The launcher is not a shortcut bar. Settings is an app icon alongside
# launchable Android packages. Unlaunchable packages stay in Settings > Apps.
function Update-AndroidHomeApps {
    if (-not $homeApps) { return }
    $installed = @($script:ViewState.AppItems | Where-Object {
        $_.LaunchVisibility -eq [System.Windows.Visibility]::Visible
    })
    $searchTerm = if ($homeSearch) { ([string]$homeSearch.Text).Trim() } else { '' }
    $launcherItems = [Collections.Generic.List[object]]::new()
    foreach ($app in $installed) {
        if (-not $searchTerm -or
            ([string]$app.Label).IndexOf($searchTerm,[StringComparison]::CurrentCultureIgnoreCase) -ge 0 -or
            ([string]$app.Package).IndexOf($searchTerm,[StringComparison]::CurrentCultureIgnoreCase) -ge 0) {
            $launcherItems.Add($app)
        }
    }
    $settingsApp = [PSCustomObject]@{
        Package = '__gesher_settings__'
        Label = (Get-GesherText 'android_settings')
        IconImage = $null
    }
    if (-not $searchTerm -or
        ([string]$settingsApp.Label).IndexOf($searchTerm,[StringComparison]::CurrentCultureIgnoreCase) -ge 0 -or
        'settings'.IndexOf($searchTerm,[StringComparison]::CurrentCultureIgnoreCase) -ge 0) {
        # Settings is pinned as the first app so it remains visible even
        # when many Android packages are installed.
        $launcherItems.Insert(0, $settingsApp)
    }
    $homeApps.ItemsSource = $launcherItems
    $homeEmpty.Visibility = if ($launcherItems.Count -eq 0) { 'Visible' } else { 'Collapsed' }
    $androidAppsCount.Text = ('{0} {1}' -f @($script:ViewState.AppItems).Count,
        (Get-GesherText 'android_apps_count_suffix'))
    $homeSearchHint.Visibility = if ($searchTerm) { 'Collapsed' } else { 'Visible' }
}

function Update-AndroidHostIndicators([switch]$Force) {
    $now = [DateTime]::Now
    if (-not $Force -and ($now - $script:AndroidHostLastRead).TotalSeconds -lt 12) { return }
    $script:AndroidHostLastRead = $now
    try { $snap = Get-AndroidHostSnapshot }
    catch {
        Write-PanelLog "android host status: $($_.Exception.Message)"
        return
    }
    $script:AndroidHostSnapshot = $snap
    $batteryRoot = $window.FindName('AndroidBatteryRoot')
    $batteryDetail = $window.FindName('AndroidBatteryDetailPercent')
    $batteryStatus = $window.FindName('AndroidBatteryDetailStatus')
    if ($snap.BatteryAvailable) {
        $batteryRoot.Visibility = 'Visible'
        $window.FindName('AndroidBatteryFill').Width = 17.0 * ($snap.BatteryPercent / 100.0)
        $window.FindName('AndroidBatteryPercent').Text = "$($snap.BatteryPercent)%"
        $window.FindName('AndroidBatteryPercent').Visibility =
            if ($script:AndroidHostPrefs.ShowBatteryPercent) { 'Visible' } else { 'Collapsed' }
        $window.FindName('AndroidChargingGlyph').Visibility =
            if ($snap.Charging) { 'Visible' } else { 'Collapsed' }
        $batteryDetail.Text = "$($snap.BatteryPercent)%"
        $batteryStatus.Text = Get-GesherText $(if ($snap.Charging) { 'android_battery_charging' } else { 'android_battery_discharging' })
    } else {
        $batteryRoot.Visibility = 'Collapsed'
        $batteryDetail.Text = '—'
        $batteryStatus.Text = Get-GesherText 'android_battery_no_battery'
    }
    $wifiIcon = $window.FindName('AndroidWiFiIcon')
    $ethernetIcon = $window.FindName('AndroidEthernetIcon')
    $offlineIcon = $window.FindName('AndroidOfflineIcon')
    $wifiIcon.Visibility = if ($snap.Network -eq 'wifi') { 'Visible' } else { 'Collapsed' }
    $ethernetIcon.Visibility = if ($snap.Network -eq 'ethernet') { 'Visible' } else { 'Collapsed' }
    $offlineIcon.Visibility = if ($snap.Network -eq 'offline') { 'Visible' } else { 'Collapsed' }
    if ($snap.Network -eq 'wifi') {
        # The number of illuminated arcs follows the actual WLAN signal quality.
        $window.FindName('AndroidWifiHigh').Opacity = if ($snap.WifiSignal -ge 67) { 1.0 } else { 0.2 }
        $window.FindName('AndroidWifiMid').Opacity = if ($snap.WifiSignal -ge 34) { 1.0 } else { 0.2 }
        $window.FindName('AndroidWifiLow').Opacity = 1.0
        $wifiIcon.ToolTip = "Wi-Fi: $($snap.WifiSignal)%"
    }
    $bluetoothStatus = $window.FindName('AndroidBluetoothStatus')
    $bluetoothStatus.Text = Get-GesherText $(if ($snap.BluetoothRadio) { 'android_bluetooth_available' } else { 'android_bluetooth_no_radio' })
}

# Recent apps are *real visible Gesher windows*, not a simulated task list.
# Validate the installation-specific executable on every activate/close request.
function Update-AndroidRecentApps {
    try {
        $expected = Join-Path $here 'dalvikvm.exe'
        $items = @([Gesher.PanelAndroidTasks]::ListWindows($expected))
        $window.FindName('AndroidRecentWindows').ItemsSource = $items
        $window.FindName('AndroidRecentEmpty').Visibility =
            if ($items.Count) { 'Collapsed' } else { 'Visible' }
    } catch {
        Write-PanelLog "Android recent windows: $($_.Exception.Message)"
        $window.FindName('AndroidRecentWindows').ItemsSource = @()
        $window.FindName('AndroidRecentEmpty').Visibility = 'Visible'
    }
    $script:AndroidRecentRefreshAt = [DateTime]::UtcNow.AddSeconds(3)
}

function Update-AndroidClock {
    $now = [DateTime]::Now
    ($window.FindName('AndroidHomeClock')).Text = $now.ToString('HH:mm')
    ($window.FindName('AndroidSystemTime')).Text = $now.ToString('HH:mm')
    $culture = if ($isHe) { [Globalization.CultureInfo]::GetCultureInfo('he-IL') } else {
        [Globalization.CultureInfo]::GetCultureInfo('en-US')
    }
    ($window.FindName('AndroidHomeDate')).Text = $now.ToString('dddd, d MMMM', $culture)
    Update-AndroidHostIndicators
}

function Set-AndroidCategory([string] $page) {
    $rows = $panelLayout.RowDefinitions
    $visibilityNames = @{
        AndroidDeviceCard = ($page -eq 'device')
        AndroidGoogleCard = ($page -eq 'google')
        AndroidStoreCard = ($page -eq 'store')
        AndroidCameraCard = ($page -eq 'camera')
        AndroidStorageCard = ($page -eq 'storage')
        AndroidUpdatesCard = ($page -eq 'updates')
        AndroidFooterCard = ($page -eq 'about')
        ApplicationsSection = ($page -eq 'apps')
        ServicesCards = ($page -in @('google','store'))
        UpperCardsScroll = ($page -in @('google','store','camera','storage','updates'))
    }
    foreach ($key in $visibilityNames.Keys) {
        $target = $window.FindName($key)
        if ($target) { $target.Visibility = if ($visibilityNames[$key]) { 'Visible' } else { 'Collapsed' } }
    }
    $appsSplitter.Visibility = 'Collapsed'
    $zero = [System.Windows.GridLength]::new(0)
    $star = [System.Windows.GridLength]::new(1,[System.Windows.GridUnitType]::Star)
    $rows[0].Height = if ($page -eq 'device') { [System.Windows.GridLength]::Auto } else { $zero }
    $rows[1].Height = if ($page -in @('google','store','camera','storage','updates')) { $star } else { $zero }
    $rows[2].Height = $zero
    $rows[3].MinHeight = if ($page -eq 'apps') { 230 } else { 0 }
    $rows[3].Height = if ($page -eq 'apps') { $star } else { $zero }
    $rows[4].Height = if ($page -eq 'about') { [System.Windows.GridLength]::Auto } else { $zero }
    $upperCardsRow.MaxHeight = [double]::PositiveInfinity
    $upperCardsScroll.MaxHeight = [double]::PositiveInfinity
    $panelScroll.ScrollToTop()
}

function Show-AndroidScreen([string] $page) {
    if ($page -notin @('home','settings','device','apps','allapps','battery','bluetooth','google','store','camera','storage','updates','about','recents')) {
        throw "Invalid Android Settings destination: $page"
    }
    if ($script:InlineAppInfoState) {
        $script:InlineAppInfoState.Destination = $page
        $script:InlineAppInfoState.Frame.Continue = $false
        return
    }
    if ($page -eq 'recents' -and $script:AndroidPage -ne 'recents') {
        $script:AndroidPageBeforeRecents = $script:AndroidPage
    }
    $script:AndroidPage = $page
    $window.FindName('AndroidRecentAppsPage').Visibility = if ($page -eq 'recents') { 'Visible' } else { 'Collapsed' }
    $homePage.Visibility = if ($page -eq 'home') { 'Visible' } else { 'Collapsed' }
    $settingsPage.Visibility = if ($page -in @('home','recents')) { 'Collapsed' } else { 'Visible' }
    if ($page -eq 'recents') { Update-AndroidRecentApps; return }
    $categoryList.Visibility = if ($page -eq 'settings') { 'Visible' } else { 'Collapsed' }
    $detailHost.Visibility = if ($page -notin @('home','settings')) { 'Visible' } else { 'Collapsed' }
    $appsOverview.Visibility = if ($page -eq 'apps') { 'Visible' } else { 'Collapsed' }
    $window.FindName('AndroidBatteryPage').Visibility = if ($page -eq 'battery') { 'Visible' } else { 'Collapsed' }
    $window.FindName('AndroidBluetoothPage').Visibility = if ($page -eq 'bluetooth') { 'Visible' } else { 'Collapsed' }
    $panelScroll.Visibility = if ($page -notin @('home','settings','apps','battery','bluetooth')) { 'Visible' } else { 'Collapsed' }

    if ($page -eq 'home') {
        Update-AndroidHomeApps
        Update-AndroidClock
    } elseif ($page -eq 'settings') {
        $pageTitle.Text = Get-GesherText 'android_settings'
        $categoryList.ScrollToTop()
    } elseif ($page -eq 'apps') {
        $pageTitle.Text = Get-GesherText 'android_all_apps'
        $appsOverview.ScrollToTop()
        Update-AndroidHomeApps
    } elseif ($page -eq 'allapps') {
        $pageTitle.Text = Get-GesherText 'android_see_all_apps'
        Set-AndroidCategory 'apps'
    } elseif ($page -in @('battery','bluetooth')) {
        $key = if ($page -eq 'battery') { 'android_battery' } else { 'android_bluetooth' }
        $pageTitle.Text = Get-GesherText $key
        Update-AndroidHostIndicators -Force
    } else {
        $route = $script:AndroidRoutes | Where-Object { $_.Key -eq $page } | Select-Object -First 1
        $pageTitle.Text = Get-GesherText $route.Label
        Set-AndroidCategory $page
    }
}

function Go-AndroidBack {
    if ($script:InlineAppInfoState) {
        $script:InlineAppInfoState.Destination = 'allapps'
        $script:InlineAppInfoState.Frame.Continue = $false
        return
    }
    if ($script:AndroidPage -eq 'recents') {
        Show-AndroidScreen $script:AndroidPageBeforeRecents
        return
    }
    if ($script:AndroidPage -eq 'home') { return }
    if ($script:AndroidPage -eq 'settings') { Show-AndroidScreen 'home' }
    elseif ($script:AndroidPage -eq 'allapps') { Show-AndroidScreen 'apps' }
    else { Show-AndroidScreen 'settings' }
}

function Update-AndroidSettingsSearch {
    $query = ([string]$settingsSearch.Text).Trim()
    $settingsSearchHint.Visibility = if ($query) { 'Collapsed' } else { 'Visible' }
    $found = 0
    foreach ($route in $script:AndroidRoutes) {
        $button = $window.FindName("SettingsNav$($route.Id)")
        $summary = (Get-GesherText $route.Label) + ' ' + $route.Match
        $show = (-not $query -or $summary.IndexOf($query,[StringComparison]::CurrentCultureIgnoreCase) -ge 0)
        $button.Visibility = if ($show) { 'Visible' } else { 'Collapsed' }
        if ($show) { $found++ }
    }
    $settingsNoMatches.Visibility = if ($found -eq 0) { 'Visible' } else { 'Collapsed' }
}
