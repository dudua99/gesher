# Copyright (C) 2026 The Gesher Authors; SPDX-License-Identifier: Apache-2.0
# Support Gesher and the Open logs button.
# Dot-sourced by gesher-control-panel.ps1, so it shares the panel's script scope.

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
