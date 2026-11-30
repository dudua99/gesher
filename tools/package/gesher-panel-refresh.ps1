# Copyright (C) 2026 The Gesher Authors; SPDX-License-Identifier: Apache-2.0
# Live refresh: file stamps, the metadata monitor, the heartbeat and the dashboard refresh.
# Dot-sourced by gesher-control-panel.ps1; runs in its scope.

# Cheap change detection: length and write time of the files the dashboard derives its state from.
# Notifications normally trigger refresh. These UI-thread stamps recover missed events only
# while the panel is visible; native/.NET callbacks never execute PowerShell off the dispatcher.
function Get-FileStamp([string] $path, [hashtable] $ReadStamps = $null) {
    if ($null -ne $ReadStamps -and $ReadStamps.ContainsKey($path)) { return $ReadStamps[$path] }
    $stamp = '-'
    try {
        $info = [System.IO.FileInfo]::new($path)
        if ($info.Exists) { $stamp = "$($info.Length):$($info.LastWriteTimeUtc.Ticks)" }
    } catch { }
    if ($null -ne $ReadStamps) { $ReadStamps[$path] = $stamp }
    return $stamp
}

function Get-StateStamp {
    return (@(
        Get-FileStamp (Join-Path $root 'data/system/gesher-device.ready')
        Get-FileStamp (Join-Path $root 'data/system/packages.list')
        Get-FileStamp (Join-Path $root 'microg.enabled')
        Get-FileStamp (Join-Path $root 'system/priv-app/com.google.android.gms/base.apk')
        Get-FileStamp $script:AppWindowsFile
        Get-FileStamp $script:ProxyFile
        Get-FileStamp $script:CameraFile
        Get-FileStamp $script:PcStorageFile
    ) -join '|')
}

# Shortcut labels and icons are written after packages.list, so they are tracked separately.
function Get-AppFilesStamp([hashtable] $ReadStamps = $null) {
    return (@($script:ViewState.AppFiles | ForEach-Object {
        if ($null -eq $ReadStamps) { Get-FileStamp $_ }
        else {
            if (-not $ReadStamps.ContainsKey($_)) { throw "Application metadata was not captured before reading: $_" }
            $ReadStamps[$_]
        }
    }) -join '|')
}

function Test-PanelMetadataVisible {
    return $window.IsVisible -and $window.WindowState -ne 'Minimized'
}

function Request-PanelMetadataRefresh {
    # Called on the WPF dispatcher, including notifications marshalled by the monitor.
    $now = [DateTime]::UtcNow
    if (-not $script:LiveState.PendingFirst) { $script:LiveState.PendingFirst = $now }
    $script:LiveState.PendingSince = $now
}

function Update-PanelMetadataWatch {
    if (-not $script:MetadataMonitor) { return }
    $paths = @(
        (Join-Path $root 'data/system/gesher-device.ready')
        (Join-Path $root 'data/system/packages.list')
        (Join-Path $root 'microg.enabled')
        (Join-Path $root 'system/priv-app/com.google.android.gms/base.apk')
        $script:AppWindowsFile
        $script:ProxyFile
        $(if (-not [string]::IsNullOrEmpty($script:CameraFile)) { $script:CameraFile })
        $(if (-not [string]::IsNullOrEmpty($script:PcStorageFile)) { $script:PcStorageFile })
    ) + @($script:ViewState.AppFiles)
    $script:MetadataMonitor.SetFiles($root, [string[]]$paths)
}

function Invoke-PanelMetadataVisibilityChanged {
    if (-not (Test-PanelMetadataVisible)) {
        $script:LiveState.InitialShowPending = $false
        $script:LiveState.WasVisible = $false
        return
    }
    if ($script:LiveState.InitialShowPending) {
        $script:LiveState.WasVisible = $true
        return
    }
    # Restore resynchronizes even if the watcher overflowed or a directory was replaced.
    $script:LiveState.WasVisible = $false
    Request-PanelMetadataRefresh
}

function Invoke-PanelMetadataActivated {
    try {
        if ($script:LiveState.InitialShowPending -and (Test-PanelMetadataVisible)) {
            $script:LiveState.InitialShowPending = $false
            $script:LiveState.WasVisible = $true
            return
        }
        Invoke-PanelMetadataVisibilityChanged
        if (-not $script:IsBusy -and (Test-PanelMetadataVisible)) {
            $script:LiveState.WasVisible = $true
            Refresh-Dashboard
        }
    } catch { }
}

function Initialize-PanelMetadata {
    try {
        $context = [System.Windows.Threading.DispatcherSynchronizationContext]::new($window.Dispatcher,
            [System.Windows.Threading.DispatcherPriority]::Background)
        $script:MetadataMonitor = [Gesher.PanelChangeMonitor]::new($context)
        $script:MetadataMonitor.add_Changed({
            try {
                if ($null -ne $script:LiveState.IgnoreChangedGeneration) {
                    $ignored = $script:LiveState.IgnoreChangedGeneration
                    $script:LiveState.IgnoreChangedGeneration = $null
                    if ($script:MetadataMonitor -and $script:MetadataMonitor.Generation -eq $ignored) { return }
                }
                Request-PanelMetadataRefresh
            } catch { }
        })
    } catch { $script:MetadataMonitor = $null }
    $window.Add_StateChanged({ Invoke-PanelMetadataVisibilityChanged })
    $window.Add_IsVisibleChanged({ Invoke-PanelMetadataVisibilityChanged })
    $window.Add_Activated({ Invoke-PanelMetadataActivated })
    $window.Add_Closed({ Close-PanelMetadata })
}

function Close-PanelMetadata {
    if ($script:MetadataMonitor) {
        $script:MetadataMonitor.Dispose()
        $script:MetadataMonitor = $null
    }
}

# Full re-evaluation; used at load, after every panel action and when live refresh sees a change.
function Refresh-Dashboard {
    # Subscribe before the first snapshot. Only the setup notification already covered
    # by that snapshot may be ignored; changes during the read must remain dirty.
    if ($script:MetadataMonitor -and $script:MetadataMonitor.WatcherCount -eq 0) {
        Update-PanelMetadataWatch
        if ($script:MetadataMonitor.WatcherCount -gt 0) {
            $script:LiveState.IgnoreChangedGeneration = $script:MetadataMonitor.Generation
        }
    }
    $generation = if ($script:MetadataMonitor) { $script:MetadataMonitor.Generation } else { 0 }
    # State and per-path app stamps precede their reads so visible recovery also
    # notices changes during a read when no notification arrives. App paths are
    # discovered by this refresh, so serialize the captured stamps only after
    # discovery instead of comparing the previous view's path set with the new one.
    $stateStamp = Get-StateStamp
    $appReadStamps = @{}
    # A transient read/render failure must leave a retry pending even when the files have
    # stopped changing. Commit the observed stamps only after the whole refresh succeeds.
    if (-not $script:LiveState.PendingSince) { Request-PanelMetadataRefresh }
    Update-DeviceView (Get-DeviceStatus)
    Update-MicrogView (Get-MicrogStatus)
    if (Get-Command Update-CameraView -ErrorAction SilentlyContinue) { Update-CameraView }
    if (Get-Command Update-PcStorageView -ErrorAction SilentlyContinue) { Update-PcStorageView }
    $installed = Get-InstalledApps $appReadStamps
    Update-StoreView $installed
    Update-AppsView $installed $appReadStamps
    $appsStamp = Get-AppFilesStamp $appReadStamps
    Update-PanelMetadataWatch
    if ($null -eq $script:LiveState.Stamp -and -not (Test-PanelMetadataVisible)) {
        $script:LiveState.InitialShowPending = $true
    }
    $script:LiveState.Stamp = $stateStamp
    $script:LiveState.AppsStamp = $appsStamp
    $script:LiveState.RecoveryAt = [DateTime]::UtcNow.AddMilliseconds($script:LiveRefreshRecoveryMs)
    # Do not acknowledge an event arriving during the read or a watch replacement gap.
    if ($script:MetadataMonitor -and $script:MetadataMonitor.Generation -ne $generation) {
        Request-PanelMetadataRefresh
    } else { $script:LiveState.PendingSince = $null; $script:LiveState.PendingFirst = $null }
}

# Always release the action guard: a transient refresh failure is retried by the timer.
function Complete-DashboardAction {
    try { Refresh-Dashboard } finally { Set-Busy $false }
}

function Invoke-LiveRefreshTick {
    $live = $script:LiveState
    $live.Tick++
    if (-not (Test-PanelMetadataVisible)) { $live.WasVisible = $false; return }
    if ($script:IsBusy) { return }
    if (-not $live.WasVisible) {
        $live.WasVisible = $true
        Refresh-Dashboard
        return
    }
    $live.InitialShowPending = $false
    $now = [DateTime]::UtcNow
    if (-not $live.RecoveryAt -or $now -ge $live.RecoveryAt) {
        $live.RecoveryAt = $now.AddMilliseconds($script:LiveRefreshRecoveryMs)
        $stamp = Get-StateStamp
        $appsStamp = Get-AppFilesStamp
        Update-DeviceView (Get-DeviceStatus)
        if (($stamp -ne $live.Stamp -or $appsStamp -ne $live.AppsStamp) -and -not $live.PendingSince) {
            Request-PanelMetadataRefresh
        }
        if ($script:MetadataMonitor -and -not $script:MetadataMonitor.Healthy) { Update-PanelMetadataWatch }
    }
    if ($live.PendingSince -and (($now - $live.PendingSince).TotalMilliseconds -ge $script:LiveRefreshDebounceMs -or
            ($live.PendingFirst -and ($now - $live.PendingFirst).TotalMilliseconds -ge $script:LiveRefreshMaximumDelayMs))) {
        Refresh-Dashboard
    }
}

function Invoke-PanelHeartbeat {
    if ($script:ActionState.Closed) { return }
    try { Complete-PanelAction } catch { }
    try { Clear-PanelSpecialAccessWorkers } catch { }
    try { Invoke-PanelRequest } catch { }
    try { Invoke-PanelUpdateTick } catch {
        Set-PanelUpdateStatus 'cp_update_check_failed' @() $_.Exception.Message
        Update-PanelUpdateView
    }
    try { Invoke-LiveRefreshTick } catch { }
}
