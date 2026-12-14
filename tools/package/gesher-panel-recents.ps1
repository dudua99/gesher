# Copyright (C) 2026 The Gesher Authors; SPDX-License-Identifier: Apache-2.0
# Recent apps: the visible Gesher app windows.
# Dot-sourced by gesher-control-panel.ps1, so it shares the panel's script scope.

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
