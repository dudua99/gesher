# Copyright (C) 2026 The Gesher Authors; SPDX-License-Identifier: Apache-2.0
# Camera and Storage settings: the settings files Gesher reads (camera.properties,
# pc-storage.properties, app-windows.properties) and their Settings pages.
# Dot-sourced by gesher-control-panel.ps1; runs in its scope.

# Camera image-picker fallback setting (data/system/camera.properties).
function Get-CameraImagePickerEnabled {
    if ([string]::IsNullOrEmpty($script:CameraFile) -or -not (Test-Path -LiteralPath $script:CameraFile)) { return $false }
    $enabled = $false
    try {
        foreach ($line in Get-Content -LiteralPath $script:CameraFile) {
            if ($line -match '^\s*image_picker_fallback\s*[=:]\s*(.+?)\s*$') {
                $enabled = ($Matches[1].Trim().ToLowerInvariant() -eq 'true')
            }
        }
    } catch { return $false }
    return $enabled
}

function Set-CameraImagePickerEnabled([bool] $enabled) {
    $lines = [System.Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $script:CameraFile) {
        foreach ($line in Get-Content -LiteralPath $script:CameraFile) {
            if ($line -match '^\s*image_picker_fallback\s*[=:]') { continue }
            $lines.Add($line)
        }
    } else {
        $lines.Add('#Gesher camera settings')
    }
    if ($enabled) { $lines.Add('image_picker_fallback=true') }
    $directory = Split-Path -Parent $script:CameraFile
    if (-not (Test-Path -LiteralPath $directory)) { [void](New-Item -ItemType Directory -Path $directory) }
    # The system server reads the file at any time: write a sibling, then move it into place.
    $temporary = $script:CameraFile + '.tmp'
    [IO.File]::WriteAllLines($temporary, $lines, [Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $temporary -Destination $script:CameraFile -Force
}

# PC non-system storage settings (data/system/pc-storage.properties).
function Get-PcStorageSettings {
    $result = @{ Enabled = $false; Drives = [string[]]@() }
    if ([string]::IsNullOrEmpty($script:PcStorageFile) -or -not (Test-Path -LiteralPath $script:PcStorageFile)) { return $result }
    try {
        foreach ($line in Get-Content -LiteralPath $script:PcStorageFile) {
            if ($line -match '^\s*pc_storage_enabled\s*[=:]\s*(.+?)\s*$') {
                $result.Enabled = ($Matches[1].Trim().ToLowerInvariant() -eq 'true')
            } elseif ($line -match '^\s*pc_drives\s*[=:]\s*(.*?)\s*$') {
                $drivesList = [System.Collections.Generic.List[string]]::new()
                $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                foreach ($part in ($Matches[1] -split ',')) {
                    $letter = $part.Trim().TrimEnd('\', ':').ToUpperInvariant()
                    if ($letter -match '\A[A-Z]\z' -and $seen.Add($letter)) {
                        $drivesList.Add($letter)
                    }
                }
                $result.Drives = $drivesList.ToArray()
            }
        }
    } catch { return @{ Enabled = $false; Drives = [string[]]@() } }
    return $result
}

function Set-PcStorageSettings([bool] $enabled, [string[]] $drives) {
    $lines = [System.Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $script:PcStorageFile) {
        foreach ($line in Get-Content -LiteralPath $script:PcStorageFile) {
            if ($line -match '^\s*(pc_storage_enabled|pc_drives)\s*[=:]') { continue }
            $lines.Add($line)
        }
    } else {
        $lines.Add('#Gesher PC non-system storage settings')
    }
    $lines.Add('pc_storage_enabled=' + $(if ($enabled) { 'true' } else { 'false' }))
    $cleanDrives = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    if ($null -ne $drives) {
        foreach ($drive in $drives) {
            if ([string]::IsNullOrWhiteSpace($drive)) { continue }
            $letter = $drive.Trim().TrimEnd('\', ':').ToUpperInvariant()
            if ($letter -match '\A[A-Z]\z' -and $seen.Add($letter)) {
                $cleanDrives.Add($letter)
            }
        }
    }
    $lines.Add('pc_drives=' + ($cleanDrives -join ','))
    $directory = Split-Path -Parent $script:PcStorageFile
    if (-not (Test-Path -LiteralPath $directory)) { [void](New-Item -ItemType Directory -Path $directory) }
    # The system server reads the file at any time: write a sibling, then move it into place.
    $temporary = $script:PcStorageFile + '.tmp'
    [IO.File]::WriteAllLines($temporary, $lines, [Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $temporary -Destination $script:PcStorageFile -Force
}

# Packages whose tasks are windows of their own (AppWindows.java's file).
function Get-SeparateWindowApps {
    $set = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    if (-not (Test-Path -LiteralPath $script:AppWindowsFile)) { return ,$set }
    foreach ($line in Get-Content -LiteralPath $script:AppWindowsFile) {
        if ($line -match '^\s*separate\.([A-Za-z0-9_.]+)\s*[=:]\s*true\s*$') { [void]$set.Add($Matches[1]) }
    }
    return ,$set
}

# Saves whether an app's tasks are windows of their own (from its next start).
function Set-AppSeparateWindows([string] $pkg, [bool] $separate) {
    if ($pkg -cnotmatch '\A[A-Za-z0-9_.]+\z') { return }
    $lines = [System.Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $script:AppWindowsFile) {
        foreach ($line in Get-Content -LiteralPath $script:AppWindowsFile) {
            if ($line -match ('^\s*separate\.' + [regex]::Escape($pkg) + '\s*[=:]')) { continue }
            $lines.Add($line)
        }
    } else {
        $lines.Add('#Gesher''s app windows: gesher-app windows PACKAGE separate|shared')
    }
    if ($separate) { $lines.Add("separate.$pkg=true") }
    $directory = Split-Path -Parent $script:AppWindowsFile
    if (-not (Test-Path -LiteralPath $directory)) { [void](New-Item -ItemType Directory -Path $directory) }
    [IO.File]::WriteAllLines($script:AppWindowsFile, $lines, [Text.UTF8Encoding]::new($false))
}

function Update-CameraView {
    if ($null -eq $cameraImagePickerFallback) { return }
    $script:UpdatingCameraView = $true
    try { $cameraImagePickerFallback.IsChecked = [bool](Get-CameraImagePickerEnabled) }
    finally { $script:UpdatingCameraView = $false }
}

function Set-PanelCameraImagePickerFallback([bool] $enabled) {
    if ($script:UpdatingCameraView) { return }
    try {
        Set-CameraImagePickerEnabled $enabled
        $statusMessage.Text = Get-GesherText 'cp_camera_image_picker_saved'
    } catch {
        Show-ModernMessageDialog -Title (Get-GesherText 'cp_title') -Message (Get-GesherText 'cp_camera_image_picker_failed' @($_.Exception.Message)) -IsError $true
        Update-CameraView
    }
}

function Get-AvailablePcDrives {
    try {
        return @([System.IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -in 'Fixed', 'Removable' } | Sort-Object Name)
    } catch {
        return @()
    }
}

function Save-PanelPcStorageSettings {
    if ($script:UpdatingPcStorageView) { return }
    try {
        $enabled = ($null -ne $pcStorageEnabled -and [bool]$pcStorageEnabled.IsChecked)
        $selectedDrives = @()
        $panelLetters = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        if ($null -ne $pcStorageDrivesPanel) {
            foreach ($child in $pcStorageDrivesPanel.Children) {
                if ($child -is [System.Windows.Controls.CheckBox]) {
                    $letter = [string]$child.Tag
                    [void]$panelLetters.Add($letter)
                    if ([bool]$child.IsChecked) {
                        $selectedDrives += $letter
                    }
                }
            }
        }
        foreach ($drive in @((Get-PcStorageSettings).Drives)) {
            $letter = [string]$drive
            if (-not [string]::IsNullOrWhiteSpace($letter) -and -not $panelLetters.Contains($letter)) {
                $selectedDrives += $letter
            }
        }
        Set-PcStorageSettings $enabled $selectedDrives
        $statusMessage.Text = Get-GesherText 'cp_pc_storage_saved'
    } catch {
        Show-ModernMessageDialog -Title (Get-GesherText 'cp_title') -Message (Get-GesherText 'cp_pc_storage_failed' @($_.Exception.Message)) -IsError $true
        Update-PcStorageView
    }
}

function Update-PcStorageView {
    if ($null -eq $pcStorageEnabled -or $null -eq $pcStorageDrivesPanel) { return }
    $script:UpdatingPcStorageView = $true
    try {
        $settings = Get-PcStorageSettings
        $pcStorageEnabled.IsChecked = [bool]$settings.Enabled
        $selectedSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($d in @($settings.Drives)) { [void]$selectedSet.Add([string]$d) }

        $drives = @(Get-AvailablePcDrives)
        $desiredLetters = @($drives | ForEach-Object { $_.Name.TrimEnd('\', ':').ToUpperInvariant() })
        $currentLetters = @(
            $pcStorageDrivesPanel.Children |
                Where-Object { $_ -is [System.Windows.Controls.CheckBox] } |
                ForEach-Object { [string]$_.Tag }
        )

        if (($desiredLetters -join ',') -ne ($currentLetters -join ',')) {
            $pcStorageDrivesPanel.Children.Clear()
            foreach ($drive in $drives) {
                $letter = $drive.Name.TrimEnd('\', ':').ToUpperInvariant()
                if ($letter -notmatch '\A[A-Z]\z') { continue }
                $label = if ($drive.IsReady -and -not [string]::IsNullOrWhiteSpace($drive.VolumeLabel)) {
                    "${letter}: ($($drive.VolumeLabel))"
                } else {
                    "${letter}:"
                }
                $box = [System.Windows.Controls.CheckBox]::new()
                $box.Content = $label
                $box.Tag = $letter
                $box.FontSize = 12
                $box.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#475467')
                $box.Margin = [System.Windows.Thickness]::new(0, 2, 14, 2)
                $box.IsChecked = $selectedSet.Contains($letter)
                $box.Add_Checked({ Save-PanelPcStorageSettings })
                $box.Add_Unchecked({ Save-PanelPcStorageSettings })
                [void]$pcStorageDrivesPanel.Children.Add($box)
            }
        } else {
            foreach ($child in $pcStorageDrivesPanel.Children) {
                if ($child -is [System.Windows.Controls.CheckBox]) {
                    $child.IsChecked = $selectedSet.Contains([string]$child.Tag)
                }
            }
        }
    } finally {
        $script:UpdatingPcStorageView = $false
    }
}
