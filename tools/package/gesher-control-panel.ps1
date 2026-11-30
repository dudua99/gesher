# Copyright (C) 2026 The Gesher Authors; SPDX-License-Identifier: Apache-2.0
# Gesher Control Center (לוח הבקרה של גשר) - GUI Dashboard for apps and Google Play services.

$ErrorActionPreference = 'Stop'
$here = if ($PSScriptRoot) { $PSScriptRoot } elseif ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path } else { (Resolve-Path (Join-Path $PWD 'tools/package')).Path }
. (Join-Path $here 'gesher-runtime-files.ps1')
$root = Set-GesherProfileEnvironment $here

# One Control Center. A second start (the Start menu again, or an app's "App info", which
# the system server answers by writing the package here and opening the panel:
# ControlCenter.java) signals the open panel, which comes to the front and takes the
# request on its live-refresh timer, and exits. The mutex is only a name (never owned);
# a panel closes its handles as its window closes, so a start right after that opens a
# new one. "Reopen" after an update starts the new version while the old one is still
# open: GESHER_PANEL_REOPEN lets that start through.
$script:PanelReopen = ($env:GESHER_PANEL_REOPEN -eq '1')
Remove-Item Env:GESHER_PANEL_REOPEN -ErrorAction SilentlyContinue
$script:PanelInstanceCreated = $false
$panelName = Get-GesherControlPanelName $root
$script:PanelInstance = [System.Threading.Mutex]::new($false, $panelName, [ref] $script:PanelInstanceCreated)
$script:PanelShowEvent = [System.Threading.EventWaitHandle]::new($false, [System.Threading.EventResetMode]::AutoReset, ($panelName + '.Show'))
if (-not $script:PanelInstanceCreated -and -not $script:PanelReopen) {
    $null = $script:PanelShowEvent.Set()
    exit 0
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Drawing

# Set explicit AppUserModelID so Windows taskbar groups under Gesher instead of PowerShell host
try {
    . (Join-Path $here 'gesher-panel-native.ps1')
    [Gesher.Win32ShellGroup]::SetCurrentProcessExplicitAppUserModelID("Gesher.ControlPanel")
} catch { }

. (Join-Path $here 'gesher-ui.ps1')
. (Join-Path $here 'gesher-update.ps1')
. (Join-Path $here 'gesher-panel-view.ps1')
. (Join-Path $here 'gesher-android-host.ps1')
$script:UpdateDirectory = Join-Path $root 'updates'
# Legacy single-file requests are imported for an older running server.
$script:PanelRequestFile = Join-Path $root 'data/system/control-panel-request'
$script:PanelRequestsDir = Join-Path $root 'data/system/control-panel-requests'
# Requests waiting for their result: one file per token, holding the package (ControlCenter.java).
$script:PanelResultsDir = Join-Path $root 'data/system/control-panel-results'
# The package whose details are shown for a request: a new request never replaces its tokens.
$script:PanelShowingFile = Join-Path $root 'data/system/control-panel-showing'
$script:PanelLogFile = Join-Path $root 'logs/control-panel.log'
# Apps whose tasks are windows of their own (ADR 0088; AppWindows.java): separate.<package>=true.
$script:AppWindowsFile = Join-Path $root 'data/system/app-windows.properties'
# Gesher's own proxy (ProxySetting.java, docs/network.md): proxy=<every app>, proxy.<package>=<one app>.
$script:ProxyFile = Join-Path $root 'data/system/proxy.properties'
# Gesher's camera settings: image_picker_fallback=true.
$script:CameraFile = Join-Path $root 'data/system/camera.properties'
# Gesher's PC non-system storage settings: pc_storage_enabled=true|false, pc_drives=D,E,...
$script:PcStorageFile = Join-Path $root 'data/system/pc-storage.properties'

$isHe = ($script:GesherUiLanguage -eq 'he')
$flowDirection = if ($isHe) { 'RightToLeft' } else { 'LeftToRight' }

# What the dashboard currently shows ($null = never drawn) and the live-refresh bookkeeping.
# Hashtables are mutated in place so event handlers never need to assign script-scope variables.
$script:IsBusy = $false
$script:ActionState = @{ Worker = $null; Completing = $false; Closed = $false }
$script:ViewState = @{ Device = $null; Microg = $null; Store = $null; AppsSignature = $null; AppFiles = @(); Icons = @{}; AppItems = @() }
$script:LiveState = @{ Stamp = $null; AppsStamp = $null; PendingSince = $null; PendingFirst = $null; Tick = 0; WasVisible = $false; RecoveryAt = $null }
$script:MetadataMonitor = $null
$script:UpdatingCameraView = $false
$script:UpdatingPcStorageView = $false

. (Join-Path $here 'gesher-panel-preferences.ps1')
. (Join-Path $here 'gesher-panel-proxy.ps1')
. (Join-Path $here 'gesher-panel-runtime.ps1')
. (Join-Path $here 'gesher-panel-refresh.ps1')
. (Join-Path $here 'gesher-panel-apps.ps1')

# Build WPF Window in XAML
$window = New-PanelView 'dashboard' @{ PanelFlowDirection = [System.Windows.FlowDirection]$flowDirection }
$window.MaxHeight = [System.Windows.SystemParameters]::WorkArea.Height
$window.MinHeight = [Math]::Min($window.MinHeight, $window.MaxHeight)
$window.Height = [Math]::Min($window.Height, $window.MaxHeight)
# Launch as a portrait-shaped Android phone. Do not scale a 920px dashboard.
$window.Width = [Math]::Min($window.Width, [Math]::Min(412, [System.Windows.SystemParameters]::WorkArea.Width))
$window.MinWidth = [Math]::Min($window.MinWidth, $window.Width)
$window.MinHeight = [Math]::Min($window.MinHeight, $window.Height)

function Get-PanelWindowIcon([string] $path) {
    $stream = [IO.File]::OpenRead($path)
    try {
        $icon = [System.Windows.Media.Imaging.BitmapFrame]::Create($stream,
            [System.Windows.Media.Imaging.BitmapCreateOptions]::None,
            [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
        $icon.Freeze()
        return $icon
    } finally { $stream.Dispose() }
}

# Load the icon completely: setup must be able to replace it while this panel
# monitors the installer. The Uri overload would retain an on-demand file stream.
$icoFile = Join-Path $here 'gesher.ico'
if (Test-Path -LiteralPath $icoFile) {
    try {
        $window.Icon = Get-PanelWindowIcon $icoFile
    } catch { }
}

# Control references
$deviceIndicator = $window.FindName('DeviceIndicator')
$deviceStatusText = $window.FindName('DeviceStatusText')
$btnToggleDevice = $window.FindName('BtnToggleDevice')
$microgBadge = $window.FindName('MicrogBadge')
$microgBadgeText = $window.FindName('MicrogBadgeText')
$btnEnableMicrog = $window.FindName('BtnEnableMicrog')
$btnGoogleLogin = $window.FindName('BtnGoogleLogin')
$btnMicrogSettings = $window.FindName('BtnMicrogSettings')
$btnManageAccounts = $window.FindName('BtnManageAccounts')
$btnDisableMicrog = $window.FindName('BtnDisableMicrog')
$storeBadge = $window.FindName('StoreBadge')
$storeBadgeText = $window.FindName('StoreBadgeText')
$btnInstallStore = $window.FindName('BtnInstallStore')
$btnOpenStore = $window.FindName('BtnOpenStore')
$btnInstallApk = $window.FindName('BtnInstallApk')
$appsList = $window.FindName('AppsList')
$statusMessage = $window.FindName('StatusMessage')
$activityBar = $window.FindName('ActivityBar')
$servicesCards = $window.FindName('ServicesCards')
$applicationsSection = $window.FindName('ApplicationsSection')
$btnProxyAll = $window.FindName('BtnProxyAll')
$updateVersionText = $window.FindName('UpdateVersionText')
$updateStatusText = $window.FindName('UpdateStatusText')
$automaticUpdateChecks = $window.FindName('AutomaticUpdateChecks')
$cameraImagePickerFallback = $window.FindName('CameraImagePickerFallback')
$pcStorageEnabled = $window.FindName('PcStorageEnabled')
$pcStorageDrivesPanel = $window.FindName('PcStorageDrivesPanel')
$btnCheckUpdate = $window.FindName('BtnCheckUpdate')
$btnInstallUpdate = $window.FindName('BtnInstallUpdate')
$btnCancelUpdate = $window.FindName('BtnCancelUpdate')
$btnUpdateNotes = $window.FindName('BtnUpdateNotes')
$btnReopenPanel = $window.FindName('BtnReopenPanel')
$updateProgress = $window.FindName('UpdateProgress')
$panelScroll = $window.FindName('PanelScroll')
$panelLayout = $window.FindName('PanelLayout')
$upperCardsRow = $window.FindName('UpperCardsRow')
$upperCards = $window.FindName('UpperCards')
$upperCardsScroll = $window.FindName('UpperCardsScroll')
$appsSplitter = $window.FindName('AppsSplitter')
$script:AppSearchView = @{
    Box = $window.FindName('AppSearch')
    Placeholder = $window.FindName('AppSearchPlaceholder')
    Clear = $window.FindName('BtnClearAppSearch')
    NoMatches = $window.FindName('AppSearchNoMatches')
}

function Update-PanelWindowLayout {
    if ($script:AndroidPage -and $script:AndroidPage -ne 'legacy') { return }
    # A short or scaled display can scroll the complete dashboard. Its app list
    # keeps a useful viewport rather than being squeezed behind the update and camera cards.
    $panelLayout.Height = [Math]::Max(740, $panelScroll.ActualHeight - 48)
    # The cards above the applications scroll on their own rather than squeeze the
    # applications below their minimum; the splitter moves between these bounds and
    # never stretches the cards past their own height into empty space.
    if ($upperCardsRow -and $upperCards -and $upperCards.ActualHeight -gt 0) {
        $rows = $panelLayout.RowDefinitions
        $room = $panelLayout.Height - $rows[0].ActualHeight - $rows[2].ActualHeight - $rows[4].ActualHeight - $rows[3].MinHeight
        $room = [Math]::Max(0, $room)
        $upperCardsRow.MaxHeight = [Math]::Min($upperCards.ActualHeight, $room)
        # An auto-sized row would clip its cards without a scroll bar; bounding the
        # viewer itself lets it measure against the room it really has.
        if ($upperCardsScroll) { $upperCardsScroll.MaxHeight = $room }
    }
}


# The shared UI heartbeat still services activation, actions and update progress.
# Metadata uses debounced notifications plus visible-only missed-event recovery.
# A hidden/minimized view does no periodic file/PID/icon scans, even when marked dirty.
$script:LiveRefreshIntervalMs = 500
$script:LiveRefreshDebounceMs = 400
$script:LiveRefreshMaximumDelayMs = 2000
$script:LiveRefreshRecoveryMs = 5000

. (Join-Path $here 'gesher-panel-requests.ps1')

# Android Settings' special app access switches the App info shows (SpecialAccess.java):
# the app-op's public name, or a settings: choice that is not an app-op (battery
# optimization), and its label. The device lists only those the app requests.
$script:SpecialAccessLabels = [ordered]@{
    'android:system_alert_window' = 'cp_access_overlay'
    'android:request_install_packages' = 'cp_access_install'
    'android:write_settings' = 'cp_access_write_settings'
    'android:get_usage_stats' = 'cp_access_usage'
    'android:manage_external_storage' = 'cp_access_all_files'
    'settings:ignore_battery_optimizations' = 'cp_access_battery'
}
$script:SpecialAccessTimeoutMs = 120000
# Background queries whose dialog closed before they answered; the live timer disposes them.
$script:OrphanSpecialAccessWorkers = [Collections.Generic.List[object]]::new()

. (Join-Path $here 'gesher-panel-access.ps1')
. (Join-Path $here 'gesher-panel-logs.ps1')

# Shows a pending request: brings the panel to the front and, for a package, its details.
# The details shown and the result tokens of the requests they answer: a request for the
# app already shown joins it instead of opening the details again after they close.
$script:ShowingAppInfo = $false
$script:ShowingPackage = $null
$script:ShowingTokens = [Collections.Generic.List[string]]::new()
$script:SettingsVisitVisible = $false
$script:SettingsVisitMutations = @()
$script:PanelVisitReports = [Collections.Generic.Queue[hashtable]]::new()

. (Join-Path $here 'gesher-panel-updates.ps1')
. (Join-Path $here 'gesher-panel-dialogs.ps1')

$script:UpdateState = New-PanelUpdateState (Get-GesherInstalledVersion -InstallDirectory $here) `
    (Get-GesherUpdatePreferences -StateDirectory $script:UpdateDirectory)
Update-PanelUpdateView
$btnCheckUpdate.Add_Click({ Start-PanelUpdateCheck })
$btnInstallUpdate.Add_Click({
    if ($script:UpdateState.Download) { Start-PanelUpdateInstallation }
    else { Start-PanelUpdateDownload }
})
$btnCancelUpdate.Add_Click({ Request-PanelUpdateCancellation })
$automaticUpdateChecks.Add_Checked({ Set-PanelAutomaticUpdateChecks $true })
$automaticUpdateChecks.Add_Unchecked({ Set-PanelAutomaticUpdateChecks $false })


$cameraImagePickerFallback.Add_Checked({ Set-PanelCameraImagePickerFallback $true })
$cameraImagePickerFallback.Add_Unchecked({ Set-PanelCameraImagePickerFallback $false })


$pcStorageEnabled.Add_Checked({ Save-PanelPcStorageSettings })
$pcStorageEnabled.Add_Unchecked({ Save-PanelPcStorageSettings })
$btnUpdateNotes.Add_Click({
    try {
        if ($script:UpdateState.Release) { Start-Process -FilePath $script:UpdateState.Release.Url }
    } catch { Set-PanelUpdateStatus 'cp_update_notes_failed' @() $_.Exception.Message; Update-PanelUpdateView }
})
$btnReopenPanel.Add_Click({
    try {
        # This panel is still open as the new one starts: let it through (one panel).
        $env:GESHER_PANEL_REOPEN = '1'
        try {
            Start-Process -FilePath (Join-Path $here 'gesher-launch.exe') -ArgumentList 'control-panel' -WindowStyle Hidden
        } finally { Remove-Item Env:GESHER_PANEL_REOPEN -ErrorAction SilentlyContinue }
        $window.Close()
    } catch { Set-PanelUpdateStatus 'cp_update_reopen_failed' @() $_.Exception.Message; Update-PanelUpdateView }
})
$window.Add_SizeChanged({ Update-PanelWindowLayout })
$upperCards.Add_SizeChanged({ Update-PanelWindowLayout })
# Double-clicking the splitter gives the cards their own height again.
$appsSplitter.Add_MouseDoubleClick({ $upperCardsRow.Height = [System.Windows.GridLength]::Auto })
$script:AppSearchView.Box.Add_TextChanged({ Update-AppsFilter })
$script:AppSearchView.Box.Add_PreviewKeyDown({
    param($sender, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::Escape -and $sender.Text) {
        $sender.Clear()
        $e.Handled = $true
    }
})
$script:AppSearchView.Clear.Add_Click({
    $script:AppSearchView.Box.Clear()
    [void]$script:AppSearchView.Box.Focus()
})
$window.Add_ContentRendered({
    Update-PanelWindowLayout
    Start-PanelUpdateCheck -Automatic
    try { Invoke-PanelRequest } catch { }
})

# Toggle device handler
$btnToggleDevice.Add_Click({
    if ($script:IsBusy) { return }
    $command = if (Get-DeviceStatus) { 'shutdown' } else { 'start' }
    [void](Start-PanelAction 'Device' @{ Command = $command })
})

# microG Handlers
$btnEnableMicrog.Add_Click({
    [void](Start-PanelAction 'Microg' @{ Enable = $true } (Get-GesherText 'cp_staging'))
})

$btnGoogleLogin.Add_Click({
    if ($script:IsBusy) { return }
    Start-Process -FilePath (Join-Path $here 'gesher-launch.exe') -ArgumentList 'launch', 'com.google.android.gms' -WindowStyle Hidden
})

$btnMicrogSettings.Add_Click({
    if ($script:IsBusy) { return }
    Start-Process -FilePath (Join-Path $here 'gesher-launch.exe') -ArgumentList 'launch', 'com.google.android.gms' -WindowStyle Hidden
})

. (Join-Path $here 'gesher-panel-accounts.ps1')

$btnManageAccounts.Add_Click({
    if ($script:IsBusy) { return }
    Show-AccountsDialog
})

$btnDisableMicrog.Add_Click({
    [void](Start-PanelAction 'Microg' @{ Enable = $false })
})

. (Join-Path $here 'gesher-panel-actions.ps1')


# Store Handlers
$btnInstallStore.Add_Click({
    [void](Start-PanelAction 'Store' @{} (Get-GesherText 'cp_downloading' @('Aurora Store')))
})

$btnOpenStore.Add_Click({
    if ($script:IsBusy) { return }
    Start-Process -FilePath (Join-Path $here 'gesher-launch.exe') -ArgumentList 'launch', 'com.aurora.store' -WindowStyle Hidden
})


# Install APK Button Handler
$btnInstallApk.Add_Click({
    if ($script:IsBusy) { return }
    $ofd = [Microsoft.Win32.OpenFileDialog]::new()
    $ofd.Filter = "Android Packages (*.apk;*.apks;*.xapk;*.apkm;*.apk+)|*.apk;*.apks;*.xapk;*.apkm;*.apk+|All Files (*.*)|*.*"
    if ($ofd.ShowDialog() -eq $true) {
        $file = $ofd.FileName
        $fileName = [System.IO.Path]::GetFileName($file)
        Invoke-AndroidInstallConfirmation @($file)
    }
})

$window.Add_Drop({ param($sender, $e) Invoke-PanelFileDrop $e })
# A text box refuses dropped files on its own; files dropped on the search box
# install like anywhere else in the window, while dragged text still searches.
$searchFileDragOver = {
    param($sender, $e)
    if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) {
        $e.Effects = if ($window.AllowDrop) { [System.Windows.DragDropEffects]::Copy } else { [System.Windows.DragDropEffects]::None }
        $e.Handled = $true
    }
}
$script:AppSearchView.Box.Add_PreviewDragEnter($searchFileDragOver)
$script:AppSearchView.Box.Add_PreviewDragOver($searchFileDragOver)
$script:AppSearchView.Box.Add_PreviewDrop({
    param($sender, $e)
    if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) {
        $e.Handled = $true
        Invoke-PanelFileDrop $e
    }
})

# Per-app Launch and Uninstall handlers (invoked via event binding or code behind)
$script:OnAppLaunch = {
    param($pkg)
    if ($script:IsBusy) { return }
    Start-Process -FilePath (Join-Path $here 'gesher-launch.exe') -ArgumentList 'launch', $pkg -WindowStyle Hidden
}

# Standalone Android App Info UI; existing special access remains functional.
. (Join-Path $here 'gesher-android-appinfo.ps1')
$script:OnAppDetails = {
    param($pkg)
    Invoke-PanelAppInfoSafely ([string]$pkg)
}

$script:OnAppUninstall = {
    param($pkg)
    if ($script:IsBusy) { return }
    $item = $appsList.ItemsSource | Where-Object { $_.Package -eq $pkg } | Select-Object -First 1
    $label = if ($item -and $item.Label) { $item.Label } else { $pkg }
    $iconImage = if ($item) { $item.IconImage } else { $null }
    Set-Busy $true
    try { $confirmed = Show-UninstallConfirmDialog -pkg $pkg -label $label -iconImage $iconImage }
    finally { Set-Busy $false }
    if ($confirmed) {
        [void](Start-PanelAction 'Uninstall' @{ Package = [string]$pkg; Label = [string]$label })
    }
}


$script:OnAppProxy = {
    param($pkg)
    if ($script:IsBusy) { return }
    $item = $appsList.ItemsSource | Where-Object { $_.Package -eq $pkg } | Select-Object -First 1
    $label = if ($item -and $item.Label) { $item.Label } else { $pkg }
    if (Show-ProxyDialog -pkg $pkg -label $label) {
        Refresh-Dashboard
        $statusMessage.Text = Get-GesherText 'cp_proxy_saved'
    }
}

$btnProxyAll.Add_Click({
    if ($script:IsBusy) { return }
    if (Show-ProxyDialog) { $statusMessage.Text = Get-GesherText 'cp_proxy_saved' }
})


$sponsorUrl = 'https://github.com/sponsors/palmoni5'
$openSponsorPage = {
    try { Start-Process -FilePath $sponsorUrl }
    catch {
        Show-ModernMessageDialog -Title (Get-GesherText 'cp_title') -Message (Get-GesherText 'cp_sponsor_open_failed' @($_.Exception.Message)) -IsError $true
    }
}
$btnSponsor = $window.FindName('BtnSponsor')
$btnSponsor.ToolTip = $sponsorUrl
$btnSponsor.Add_Click($openSponsorPage)
# The header button puts support next to the main controls at the top of the panel.
$btnSponsorHeader = $window.FindName('BtnSponsorHeader')
$btnSponsorHeader.ToolTip = $sponsorUrl
$btnSponsorHeader.Add_Click($openSponsorPage)

$btnOpenLogs = $window.FindName('BtnOpenLogs')
$btnOpenLogs.ToolTip = Join-Path $root 'logs'
$btnOpenLogs.Add_Click({
    try { Open-PanelLogsFolder (Join-Path $root 'logs') }
    catch {
        Show-ModernMessageDialog -Title (Get-GesherText 'cp_title') -Message (Get-GesherText 'cp_open_logs_failed' @($_.Exception.Message)) -IsError $true
    }
})

# Attach click events through visual tree dispatcher
$appsList.AddHandler([System.Windows.Controls.Button]::ClickEvent, [System.Windows.RoutedEventHandler]{
    param($sender, $e)
    $box = $e.OriginalSource -as [System.Windows.Controls.CheckBox]
    if ($box -and $box.Tag) {
        try { Set-AppSeparateWindows ([string]$box.Tag) ([bool]$box.IsChecked) } catch { }
        return
    }
    $btn = $e.OriginalSource -as [System.Windows.Controls.Button]
    if ($btn -and $btn.Tag) {
        $pkg = [string]$btn.Tag
        if ($btn.Name -eq 'AndroidAppInfoRow') {
            & $script:OnAppDetails $pkg
            $e.Handled = $true
            return
        }
        if ($btn.Content -eq (Get-GesherText 'cp_btn_launch')) {
            & $script:OnAppLaunch $pkg
        } elseif ($btn.Content -eq (Get-GesherText 'cp_btn_app_info')) {
            & $script:OnAppDetails $pkg
        } elseif ($btn.Content -eq (Get-GesherText 'cp_btn_uninstall')) {
            & $script:OnAppUninstall $pkg
        } elseif ($btn.Content -eq (Get-GesherText 'cp_btn_proxy')) {
            & $script:OnAppProxy $pkg
        }
    }
})

# Live refresh: reflect devices started/stopped, apps installed and microG toggled outside the panel.
# Handler failures (e.g. a file mid-rewrite) are dropped; the next tick or activation retries.
$script:LiveTimer = [System.Windows.Threading.DispatcherTimer]::new()
$script:LiveTimer.Interval = [TimeSpan]::FromMilliseconds($script:LiveRefreshIntervalMs)
$script:LiveTimer.Add_Tick({ Invoke-PanelHeartbeat })
Initialize-PanelMetadata
$window.Add_Closing({
    param($sender, $event)
    if (-not (Test-PanelActionClose)) { $event.Cancel = $true; return }
    # Finish or cancel the separate setup wizard before closing its progress view.
    # Checking and downloading can always be cancelled by closing this window.
    Complete-PanelUpdateInstallation
    if ($script:UpdateState.Installer -or $script:UpdateState.Phase -eq 'Installing') {
        $event.Cancel = $true
        Set-PanelUpdateStatus 'cp_update_finish_setup'
        Update-PanelUpdateView
    }
})
$window.Add_Closed({
    $script:ActionState.Closed = $true
    if ($script:InlineAppInfoState) { $script:InlineAppInfoState.Frame.Continue = $false }
    Close-PanelUpdates
    $script:LiveTimer.Stop()
    # Free the single-panel name now, not after the update worker drains: a start right
    # after this window closed opens a new panel instead of signalling this one.
    try { $script:PanelShowEvent.Dispose() } catch { }
    try { $script:PanelInstance.Dispose() } catch { }
    $script:PanelShowEvent = $null
})

# Android launcher and Settings screens are initialized after all legacy events.
$script:AndroidPage = 'home'
$script:AndroidPageBeforeRecents = 'home'
$script:InlineAppInfoState = $null
$script:AndroidRecentRefreshAt = [DateTime]::MinValue
$homePage = $window.FindName('AndroidHomePage')
$settingsPage = $window.FindName('AndroidSettingsPage')
$homeApps = $window.FindName('AndroidHomeApps')
$homeEmpty = $window.FindName('AndroidNoApps')
$categoryList = $window.FindName('AndroidSettingsCategories')
$detailHost = $window.FindName('AndroidSettingsDetail')
$pageTitle = $window.FindName('AndroidSettingsPageTitle')
$settingsSearch = $window.FindName('AndroidSettingsSearch')
$settingsSearchHint = $window.FindName('AndroidSettingsSearchPlaceholder')
$settingsNoMatches = $window.FindName('AndroidSettingsNoMatches')
$appsOverview = $window.FindName('AndroidAppsOverview')
$androidAppsCount = $window.FindName('AndroidAppsCount')
$homeSearch = $window.FindName('AndroidHomeSearch')
$homeSearchHint = $window.FindName('AndroidHomeSearchHint')

$script:AndroidRoutes = @(
    @{ Key='device'; Id='Device'; Label='android_device'; Match='runtime device start stop מכשיר הפעלה' },
    @{ Key='apps'; Id='Apps'; Label='android_all_apps'; Match='applications apps permissions אפליקציות הרשאות' },
    @{ Key='battery'; Id='Battery'; Label='android_battery'; Match='battery power percent charging סוללה טעינה אחוזים' },
    @{ Key='bluetooth'; Id='Bluetooth'; Label='android_bluetooth'; Match='bluetooth paired wireless radio בלוטוס התקנים צימוד' },
    @{ Key='google'; Id='Google'; Label='android_google'; Match='microg google accounts גוגל חשבונות' },
    @{ Key='store'; Id='Store'; Label='android_store'; Match='aurora store חנות' },
    @{ Key='camera'; Id='Camera'; Label='android_camera'; Match='camera images מצלמה תמונות' },
    @{ Key='storage'; Id='Storage'; Label='android_storage'; Match='storage drives folders pc אחסון כוננים תיקיות מחשב' },
    @{ Key='updates'; Id='Updates'; Label='android_updates'; Match='updates version עדכון גרסה' },
    @{ Key='about'; Id='About'; Label='android_about'; Match='about logs מידע יומנים' }
)

. (Join-Path $here 'gesher-panel-navigation.ps1')

$script:AndroidHostPrefs = Get-AndroidUiPreferences $root
$script:AndroidHostSnapshot = $null
$script:AndroidHostLastRead = [DateTime]::MinValue


$window.FindName('AndroidRecentWindows').AddHandler(
    [System.Windows.Controls.Button]::ClickEvent, [System.Windows.RoutedEventHandler]{
        param($sender, $event)
        $btn = $event.OriginalSource -as [System.Windows.Controls.Button]
        if (-not $btn -or -not $btn.Tag) { return }
        $expected = Join-Path $here 'dalvikvm.exe'
        try {
            if ($btn.Name -eq 'AndroidRecentClose') {
                [void][Gesher.PanelAndroidTasks]::CloseWindow($btn.Tag,$expected)
                Update-AndroidRecentApps
                $event.Handled = $true
            } elseif ($btn.Name -eq 'AndroidRecentActivate') {
                [void][Gesher.PanelAndroidTasks]::ActivateWindow($btn.Tag,$expected)
                $event.Handled = $true
            }
        } catch { Write-PanelLog "Android recent window action: $($_.Exception.Message)" }
    })


$homeApps.AddHandler([System.Windows.Controls.Button]::ClickEvent,
    [System.Windows.RoutedEventHandler]{
        param($sender,$e)
        $button = $e.OriginalSource -as [System.Windows.Controls.Button]
        if (-not $button -or -not $button.Tag) { return }
        $pkg = [string]$button.Tag
        if ($pkg -eq '__gesher_settings__') {
            Show-AndroidScreen 'settings'
            $e.Handled = $true
        } elseif ($pkg -match '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$') {
            & $script:OnAppLaunch $pkg
            $e.Handled = $true
        }
    })
($window.FindName('AndroidGestureHome')).Add_Click({ Show-AndroidScreen 'home' })
($window.FindName('AndroidNavBack')).Add_Click({ Go-AndroidBack })
($window.FindName('AndroidNavRecents')).Add_Click({
    if ($script:AndroidPage -eq 'recents') {
        Show-AndroidScreen $script:AndroidPageBeforeRecents
    } else { Show-AndroidScreen 'recents' }
})
($window.FindName('AndroidSettingsBack')).Add_Click({ Go-AndroidBack })
($window.FindName('AndroidAppsSeeAll')).Add_Click({ Show-AndroidScreen 'allapps' })
($window.FindName('AndroidAppsInstall')).Add_Click({
    if (-not $script:IsBusy) {
        $btnInstallApk.RaiseEvent([System.Windows.RoutedEventArgs]::new(
            [System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    }
})
($window.FindName('AndroidAppsNetwork')).Add_Click({
    if (-not $script:IsBusy) {
        $btnProxyAll.RaiseEvent([System.Windows.RoutedEventArgs]::new(
            [System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    }
})
foreach ($route in $script:AndroidRoutes) {
    ($window.FindName("SettingsNav$($route.Id)")).Add_Click({
        param($sender,$e)
        Show-AndroidScreen ([string]$sender.Tag)
    })
}
$homeSearch.Add_TextChanged({ Update-AndroidHomeApps })
$settingsSearch.Add_TextChanged({ Update-AndroidSettingsSearch })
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

$window.Add_PreviewKeyDown({
    param($sender,$e)
    if ($e.Key -ne [System.Windows.Input.Key]::Escape -or
        ($script:AndroidPage -eq 'home' -and -not $script:InlineAppInfoState)) { return }
    if ([System.Windows.Input.Keyboard]::FocusedElement -is [System.Windows.Controls.TextBox]) { return }
    Go-AndroidBack
    $e.Handled = $true
})
Update-AndroidHomeApps
Update-AndroidClock
Show-AndroidScreen 'home'
$script:LiveTimer.Add_Tick({
    if ($script:AndroidPage -eq 'home') { Update-AndroidClock }
    if ($script:AndroidPage -eq 'recents' -and [DateTime]::UtcNow -ge $script:AndroidRecentRefreshAt) {
        Update-AndroidRecentApps
    }
})

# Initial load
Refresh-Dashboard
$script:LiveTimer.Start()
try { $window.ShowDialog() | Out-Null }
finally {
    $script:LiveTimer.Stop()
    Complete-PanelVisitReportsOnExit
    Close-PanelMetadata
    Close-PanelUpdates
    # The window is already closed. Drain the cooperatively cancelled, bounded
    # request here so the worker can delete partial files before its runspace ends.
    # EndInvoke is never allowed to wait on the live WPF dispatcher.
    Complete-PanelUpdateWorker -Wait
    if ($script:UpdateState.Installer) { $script:UpdateState.Installer.Dispose() }
}
