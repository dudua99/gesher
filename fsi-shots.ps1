# Screenshots of the Control Center's App info dialog (its special access switches) for
# review of the "Full-screen notifications" switch (#662). The production panel functions
# run as in tests/windows/shell/ControlPanelSpecialAccessChecks.ps1; only the device
# (gesher-app special-access) is a stand-in that answers one app's switches.
param(
    [Parameter(Mandatory)] [string] $Root,
    [Parameter(Mandatory)] [string] $Out,
    [Parameter(Mandatory)] [ValidateSet('en', 'he')] [string] $Language,
    [Parameter(Mandatory)] [string] $Label
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$PanelPath = Join-Path $Root 'tools/package/gesher-control-panel.ps1'
$UiMessagesPath = Join-Path $Root 'tools/package/ui-messages.json'
. (Join-Path $Root 'tests/windows/shell/ControlCenterSource.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$tokens = $null; $parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput(
    (Get-ControlCenterSource $PanelPath), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
foreach ($name in 'ConvertFrom-SpecialAccessOutput', 'Invoke-PanelSpecialAccess', 'Start-PanelSpecialAccess',
        'Test-PanelSpecialAccessDone', 'Receive-PanelSpecialAccess', 'Clear-PanelSpecialAccessWorkers',
        'Test-PanelPackageName', 'Test-PanelSpecialAccessOp', 'Read-AppSpecialAccessResult',
        'Read-SetSpecialAccessResult', 'Get-AppSpecialAccess', 'Set-AppSpecialAccess', 'ConvertFrom-PanelRequest',
        'Receive-PanelResultTokens', 'Write-PanelLog', 'Get-PanelVisitIdentity',
        'Send-PanelSettingsShown', 'Send-PanelSettingsClosed', 'Update-PanelVisitReports', 'Complete-PanelVisitReportsOnExit') {
    $functions = @($ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true))
    if ($functions.Count -ne 1) { throw "Expected one production function: $name" }
    . ([scriptblock]::Create($functions[0].Extent.Text))
}
foreach ($variable in '$script:SpecialAccessLabels', '$script:SpecialAccessTimeoutMs', '$script:OrphanSpecialAccessWorkers', '$script:PanelVisitReports') {
    $assignments = @($ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -eq $variable
    }, $true))
    if ($assignments.Count -ne 1) { throw "Expected one production assignment: $variable" }
    . ([scriptblock]::Create($assignments[0].Extent.Text))
}
$catalog = Get-Content -LiteralPath $UiMessagesPath -Raw -Encoding UTF8 | ConvertFrom-Json
$uiAst = [System.Management.Automation.Language.Parser]::ParseFile([IO.Path]::GetFullPath(
    (Join-Path (Split-Path -Parent $PanelPath) 'gesher-ui.ps1')), [ref]$tokens, [ref]$parseErrors)
foreach ($pair in @(@($uiAst, 'Get-GesherText'), @($ast, 'Show-ModernConfirmDialog'), @($ast, 'Initialize-PanelDeviceAdminControls'))) {
    $definition = $pair[0].Find({ param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $pair[1]
    }, $false)
    . ([scriptblock]::Create($definition.Extent.Text))
}
. (Join-Path (Split-Path -Parent $PanelPath) 'gesher-panel-view.ps1')
$script:GesherUiCatalog = $catalog
$script:GesherUiLanguage = $Language
$flowDirection = if ($Language -eq 'he') { 'RightToLeft' } else { 'LeftToRight' }
$script:ShowingPackage = $null
$script:SettingsVisitVisible = $false

# The device's answer for an app that requests overlay, full-screen intents and battery
# optimization (as Me does). A panel that does not know a switch leaves it out.
$script:QueryAnswer = [PSCustomObject]@{ ExitCode = 0; Lines = @(
    "special-access`tandroid:system_alert_window`tallowed",
    "special-access`tandroid:use_full_screen_intent`tallowed",
    "special-access`tsettings:ignore_battery_optimizations`tdenied") }
function Start-PanelSpecialAccess([string[]] $arguments, [string] $command = 'special-access') {
    $result = switch ($command) {
        'special-access' { $script:QueryAnswer }
        'device-admin' { [PSCustomObject]@{ ExitCode = 0; Lines = @("device-admin`tinactive") } }
        default { [PSCustomObject]@{ ExitCode = 0; Lines = @() } }
    }
    return [PSCustomObject]@{ Polls = 0; Result = $result }
}
function Test-PanelSpecialAccessDone($worker) { $worker.Polls++; return $worker.Polls -ge 2 }
function Receive-PanelSpecialAccess($worker) { return $worker.Result }
$script:OrphanSpecialAccessWorkers = [Collections.Generic.List[object]]::new()

# As tools/control-center-runner/ViewDump.ps1 (9f706414): a RightToLeft window draws its content
# mirrored and turns it back with its own transform, which rendering the content alone skips,
# so a RightToLeft dialog is drawn through a brush under the same mirror.
function Save-Png($element, [string] $path) {
    $element.UpdateLayout()
    $width = [int][math]::Ceiling($element.ActualWidth * 2); $height = [int][math]::Ceiling($element.ActualHeight * 2)
    $bitmap = [System.Windows.Media.Imaging.RenderTargetBitmap]::new($width, $height, 192, 192,
        [System.Windows.Media.PixelFormats]::Pbgra32)
    if ($element.FlowDirection -eq [System.Windows.FlowDirection]::RightToLeft) {
        $visual = [System.Windows.Media.DrawingVisual]::new()
        $drawing = $visual.RenderOpen()
        $drawing.PushTransform([System.Windows.Media.MatrixTransform]::new(-1, 0, 0, 1, $element.ActualWidth, 0))
        $brush = [System.Windows.Media.VisualBrush]::new([System.Windows.Media.Visual] $element)
        $brush.Stretch = 'None'; $brush.AlignmentX = 'Left'; $brush.AlignmentY = 'Top'
        $drawing.DrawRectangle($brush, $null, [System.Windows.Rect]::new(0, 0, $element.ActualWidth, $element.ActualHeight))
        $drawing.Pop(); $drawing.Close()
        $bitmap.Render($visual)
    } else {
        $bitmap.Render($element)
    }
    $encoder = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
    $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $stream = [IO.File]::Create($path)
    try { $encoder.Save($stream) } finally { $stream.Dispose() }
    return "${width}x${height}"
}

New-Item -ItemType Directory -Force -Path $Out | Out-Null
$file = Join-Path $Out "$Label-$Language.png"
$script:Shot = @{ Ticks = 0; Stable = 0; Last = -1; Failure = $null; Report = $null }
$script:window = [System.Windows.Window]::new()
$window.ShowInTaskbar = $false; $window.ShowActivated = $false; $window.Opacity = 0
$window.Width = 80; $window.Height = 80
$window.Show()
$timer = [System.Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromMilliseconds(100)
$timer.Add_Tick({
    $dialog = @($window.OwnedWindows)[0]
    if (-not $dialog -or -not $dialog.IsLoaded) { return }
    $script:Shot.Ticks++
    $done = $false
    try {
        $boxes = @($dialog.FindName('SwitchList').Children)
        # The switches are in when their count stays the same for a few ticks.
        if ($boxes.Count -gt 0 -and $boxes.Count -eq $script:Shot.Last) { $script:Shot.Stable++ } else { $script:Shot.Stable = 0 }
        $script:Shot.Last = $boxes.Count
        if ($script:Shot.Stable -ge 5) {
            $target = if ($dialog.Content -is [System.Windows.Media.Visual]) { $dialog.Content } else { $dialog }
            $size = Save-Png $target $file
            $rows = @($boxes | ForEach-Object { "$([string]$_.Content)=$(if ($_.IsChecked) { 'on' } else { 'off' })" })
            $script:Shot.Report = "$Label/$Language ${size} flow=$($dialog.FlowDirection) title=[$($dialog.FindName('SwitchTitle').Text)] rows=[$($rows -join ' | ')]"
            $done = $true
        } elseif ($script:Shot.Ticks -gt 300) { $script:Shot.Failure = 'timed out waiting for the switches'; $done = $true }
    } catch { $script:Shot.Failure = $_.Exception.Message; $done = $true }
    if ($done) { $timer.Stop(); $dialog.Close() }
})
$timer.Start()
$null = Show-ModernConfirmDialog -Title 'Example' -SubTitle 'com.example.app' `
    -Message (Get-GesherText 'cp_app_info_installed' @('2026-12-20 12:00')) `
    -Detail (Get-GesherText 'cp_app_info_detail') -CancelText (Get-GesherText 'cp_app_info_close') `
    -SpecialAccessPackage 'com.example.app' -OwnerWindow $window -CloseOnly
$window.Close()
if ($script:Shot.Failure) { throw "No screenshot ($Label/$Language): $($script:Shot.Failure)" }
Write-Output $script:Shot.Report
