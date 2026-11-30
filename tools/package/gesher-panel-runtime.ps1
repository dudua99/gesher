# Copyright (C) 2026 The Gesher Authors; SPDX-License-Identifier: Apache-2.0
# Runtime and device control: device, microG and store status, their views, and
# admission of the background operations that change them.
# Dot-sourced by gesher-control-panel.ps1; runs in its scope.

# Helper to query device running state
function Get-DeviceStatus {
    # The ready file can outlive a crashed device, so the recorded system_server PID must be alive.
    $ready = Join-Path $root 'data/system/gesher-device.ready'
    if (Test-Path -LiteralPath $ready) {
        $text = $null
        try { $text = [string](Get-Content -LiteralPath $ready -Raw -ErrorAction Stop) } catch {
            # The device is rewriting the file; keep the last state shown rather than flicker.
            return [bool]$script:ViewState.Device
        }
        $serverId = 0
        if ([int]::TryParse($text.Trim(), [ref] $serverId)) {
            $p = Get-Process -Id $serverId -ErrorAction SilentlyContinue
            if ($p) {
                try {
                    if ($script:MetadataMonitor) { $script:MetadataMonitor.SetProcess($serverId) }
                } catch { } finally { $p.Dispose() }
                return $true
            }
        }
    }
    try { if ($script:MetadataMonitor) { $script:MetadataMonitor.SetProcess(0) } } catch { }
    return $false
}

# Helper to query microG enabled state
function Get-MicrogStatus {
    $marker = Join-Path $root 'microg.enabled'
    $gmsApk = Join-Path $root 'system/priv-app/com.google.android.gms/base.apk'
    return (Test-Path -LiteralPath $marker) -and (Test-Path -LiteralPath $gmsApk)
}

function Set-Busy([bool] $busy, [string] $msg = '') {
    # While an action runs (including its nested MessageBox loops) live refresh stays out of the way;
    # every action ends with a full Refresh-Dashboard before it clears the busy state.
    $script:IsBusy = $busy
    $btnToggleDevice.IsEnabled = -not $busy
    $servicesCards.IsEnabled = -not $busy
    $applicationsSection.IsEnabled = -not $busy
    $window.AllowDrop = -not $busy
    $btnInstallUpdate.IsEnabled = -not $busy
    $btnReopenPanel.IsEnabled = -not $busy
    if ($busy) {
        $activityBar.Visibility = [System.Windows.Visibility]::Visible
        $activityBar.IsIndeterminate = $true
        $statusMessage.Text = if ($msg) { $msg } else { Get-GesherText 'cp_status_working' }
    } else {
        $activityBar.Visibility = [System.Windows.Visibility]::Hidden
        $activityBar.IsIndeterminate = $false
        $statusMessage.Text = if ($msg) { $msg } else { Get-GesherText 'cp_status_ready' }
    }
}

# Each Update-* part redraws its controls only when the state it shows actually changed.
function Update-DeviceView([bool] $deviceRunning) {
    if ($script:ViewState.Device -eq $deviceRunning) { return }
    $script:ViewState.Device = $deviceRunning
    if ($deviceRunning) {
        $deviceIndicator.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#146C2E')
        $deviceStatusText.Text = Get-GesherText 'cp_device_running'
        $btnToggleDevice.Content = Get-GesherText 'cp_btn_stop'
    } else {
        $deviceIndicator.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#74777F')
        $deviceStatusText.Text = Get-GesherText 'cp_device_stopped'
        $btnToggleDevice.Content = Get-GesherText 'cp_btn_start'
    }
}

function Update-MicrogView([bool] $microgEnabled) {
    if ($script:ViewState.Microg -eq $microgEnabled) { return }
    $script:ViewState.Microg = $microgEnabled
    if ($microgEnabled) {
        $microgBadge.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#E9F5E9')
        $microgBadgeText.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#146C2E')
        $microgBadgeText.Text = Get-GesherText 'cp_microg_enabled'
        $btnEnableMicrog.Visibility = [System.Windows.Visibility]::Collapsed
        $btnGoogleLogin.Visibility = [System.Windows.Visibility]::Visible
        $btnMicrogSettings.Visibility = [System.Windows.Visibility]::Visible
        $btnManageAccounts.Visibility = [System.Windows.Visibility]::Visible
        $btnDisableMicrog.Visibility = [System.Windows.Visibility]::Visible
    } else {
        $microgBadge.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#EEF1F8')
        $microgBadgeText.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#44474E')
        $microgBadgeText.Text = Get-GesherText 'cp_microg_disabled'
        $btnEnableMicrog.Visibility = [System.Windows.Visibility]::Visible
        $btnGoogleLogin.Visibility = [System.Windows.Visibility]::Collapsed
        $btnMicrogSettings.Visibility = [System.Windows.Visibility]::Collapsed
        $btnManageAccounts.Visibility = [System.Windows.Visibility]::Collapsed
        $btnDisableMicrog.Visibility = [System.Windows.Visibility]::Collapsed
    }
}

function Update-StoreView($installed) {
    $hasStore = [bool]($installed | Where-Object { $_.Package -eq 'com.aurora.store' })
    if ($script:ViewState.Store -eq $hasStore) { return }
    $script:ViewState.Store = $hasStore
    if ($hasStore) {
        $storeBadge.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#E9F5E9')
        $storeBadgeText.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#146C2E')
        $storeBadgeText.Text = Get-GesherText 'cp_store_installed'
        $btnInstallStore.Visibility = [System.Windows.Visibility]::Collapsed
        $btnOpenStore.Visibility = [System.Windows.Visibility]::Visible
    } else {
        $storeBadge.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#EEF1F8')
        $storeBadgeText.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#44474E')
        $storeBadgeText.Text = Get-GesherText 'cp_store_not_installed'
        $btnInstallStore.Visibility = [System.Windows.Visibility]::Visible
        $btnOpenStore.Visibility = [System.Windows.Visibility]::Collapsed
    }
}

function Start-PanelAction([string] $operation, $request, [string] $message = '') {
    $state = $script:ActionState
    if ($state.Closed -or $state.Worker -or $state.Completing -or $script:IsBusy -or
        $script:UpdateState.Phase -in 'Confirming', 'Installing') { return $false }
    Set-Busy $true $message
    try {
        $state.Worker = New-PanelActionWorker $operation $request
        return $true
    } catch {
        try { Show-ModernMessageDialog -Title (Get-GesherText 'cp_title') -Message $_.Exception.Message -IsError $true }
        finally { Complete-DashboardAction }
        return $false
    }
}

function Complete-PanelAction {
    $state = $script:ActionState
    $worker = $state.Worker
    if (-not $worker -or -not $worker.Handle.IsCompleted -or $state.Completing) { return }
    $state.Completing = $true
    $failures = [Collections.Generic.List[string]]::new()
    try {
        try {
            $results = @($worker.PowerShell.EndInvoke($worker.Handle))
            foreach ($result in $results) {
                foreach ($failure in $result.Errors) {
                    if ($failure) { $failures.Add([string]$failure) }
                }
            }
            # A terminating runspace error can complete without producing the
            # structured result; don't acknowledge an unobserved action as success.
            if ($results.Count -ne 1) { throw 'Dashboard operation did not return a result.' }
        } catch { $failures.Add($_.Exception.Message) }
        finally {
            try { $worker.PowerShell.Dispose() }
            catch { $failures.Add($_.Exception.Message) }
            finally { $worker.Disposed = $true; $state.Worker = $null }
        }
        if ($failures.Count) {
            Show-ModernMessageDialog -Title (Get-GesherText 'cp_title') -Message ($failures -join "`n`n") -IsError $true
        }
    } finally {
        try { Complete-DashboardAction } finally { $state.Completing = $false }
    }
}

function Test-PanelActionClose {
    # Completion releases ownership even if the dashboard's subsequent refresh
    # needs a retry. A transient read failure must not trap an otherwise idle UI.
    try { Complete-PanelAction } catch { }
    if ($script:ActionState.Worker -or $script:ActionState.Completing) {
        $statusMessage.Text = Get-GesherText 'cp_action_finish'
        return $false
    }
    return $true
}
