# Copyright (C) 2026 The Gesher Authors; SPDX-License-Identifier: Apache-2.0
# The Control Center log (logs\control-panel.log) and opening the logs folder.
# Dot-sourced by gesher-control-panel.ps1, so it shares the panel's script scope.

# A diagnostic line in logs\control-panel.log; never fails the caller.
function Write-PanelLog([string] $message) {
    try {
        $directory = Split-Path -Parent $script:PanelLogFile
        if (-not (Test-Path -LiteralPath $directory)) { [void](New-Item -ItemType Directory -Path $directory) }
        [IO.File]::AppendAllText($script:PanelLogFile,
            "$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss')) $message`r`n", [Text.UTF8Encoding]::new($false))
    } catch { }
}

# The profile's logs folder (gesher-app.ps1 writes it; a portable install keeps its profile
# beside the runtime), opened in File Explorer. Created first so a new install opens it too.
function Open-PanelLogsFolder([string] $logs) {
    [void][IO.Directory]::CreateDirectory($logs)
    Start-Process -FilePath (Join-Path $env:WINDIR 'explorer.exe') -ArgumentList ('"' + $logs + '"')
}
