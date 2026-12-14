# Copyright (C) 2026 The Gesher Authors; SPDX-License-Identifier: Apache-2.0
# Dumps what every Control Center screen presents, in English and Hebrew, so two
# commits can be compared byte for byte. The windows come from the production view
# loader (New-PanelView) and the screens are opened by the production navigation
# (Show-AndroidScreen and its routes, taken from the panel source with its
# dot-sourced modules inlined). Host sensors, the clock and the runtime are not
# read: those few functions are replaced by fixed fixtures, the same for every
# commit. Optionally renders each screen to a PNG (RenderTargetBitmap, 192 DPI).
param(
    [Parameter(Mandatory)] [string] $PackageDirectory,
    [Parameter(Mandatory)] [string] $OutFile,
    [string] $ShotsDirectory = ''
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$script:Package = [IO.Path]::GetFullPath($PackageDirectory)
$here = $script:Package
$root = Join-Path ([IO.Path]::GetTempPath()) ('gesher-view-dump-' + [Guid]::NewGuid().ToString('N'))
. (Join-Path $script:Package 'gesher-ui.ps1')
. (Join-Path $script:Package 'gesher-panel-view.ps1')

$script:Invariant = [Globalization.CultureInfo]::InvariantCulture
$script:Lines = [Collections.Generic.List[string]]::new()
$script:Screens = @('home', 'settings', 'device', 'apps', 'allapps', 'battery', 'storage', 'notifications',
    'bluetooth', 'google', 'store', 'camera', 'updates', 'about', 'recents')

# --- The panel source as the panel runs it --------------------------------------
# Modules the panel dot-sources at top level are inlined; the shared helpers it
# loads on its own (view loader, action worker, native helpers) are not needed here.
$script:SharedHelpers = @('gesher-panel-view.ps1', 'gesher-panel-actions.ps1', 'gesher-panel-native.ps1')
$script:InlineModule = [Text.RegularExpressions.MatchEvaluator] {
    param($match)
    $module = $match.Groups[1].Value
    if ($script:SharedHelpers -contains $module) { return $match.Value }
    return [IO.File]::ReadAllText((Join-Path $script:Package $module))
}
$panelSource = [regex]::Replace(
    [IO.File]::ReadAllText((Join-Path $script:Package 'gesher-control-panel.ps1')),
    "(?m)^\s*\. \(Join-Path \`$here '(gesher-panel-[a-z-]+\.ps1)'\)", $script:InlineModule)
$tokens = $null; $parseErrors = $null
$panelAst = [Management.Automation.Language.Parser]::ParseInput($panelSource, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }

foreach ($functionName in 'Update-AndroidHomeApps', 'Set-AndroidCategory', 'Show-AndroidScreen', 'Go-AndroidBack') {
    $definitions = @($panelAst.FindAll({ param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName
    }, $true))
    if ($definitions.Count -ne 1) { throw "Expected one production function: $functionName" }
    . ([scriptblock]::Create($definitions[0].Extent.Text))
}
$styleChoice = [regex]::Match($panelSource, "\`$btnStyle = if \(\`$IsDanger\) \{ '(\w+)' \} else \{ '(\w+)' \}")
if (-not $styleChoice.Success) { throw 'Expected the confirmation style choice of Show-ModernConfirmDialog' }
$script:ConfirmStyleKeys = @($styleChoice.Groups[1].Value, $styleChoice.Groups[2].Value)
$routeTable = @($panelAst.FindAll({ param($node)
    $node -is [Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -eq '$script:AndroidRoutes'
}, $true))
if ($routeTable.Count -ne 1) { throw 'Expected one production Settings route table' }
. ([scriptblock]::Create($routeTable[0].Extent.Text))

# --- Fixtures in place of the host --------------------------------------------
function Write-PanelLog([string] $message) { }
function Update-AndroidHostIndicators([switch] $Force) { }
function Update-PcStorageView { }
function Update-AndroidClock {
    $window.FindName('AndroidHomeClock').Text = '09:41'
    $window.FindName('AndroidSystemTime').Text = '09:41'
    $culture = [Globalization.CultureInfo]::GetCultureInfo($(if ($isHe) { 'he-IL' } else { 'en-US' }))
    $window.FindName('AndroidHomeDate').Text = [DateTime]::new(2026, 12, 14).ToString('dddd, d MMMM', $culture)
}
function Update-AndroidRecentApps {
    $window.FindName('AndroidRecentWindows').ItemsSource = @()
    $window.FindName('AndroidRecentEmpty').Visibility = 'Visible'
}

function New-FixtureApp([string] $label, [string] $package, [bool] $launchable, [string] $proxy) {
    $proxyText = if ($proxy) { Get-GesherText 'cp_proxy_app_value' @($proxy) } else { $null }
    return [PSCustomObject]@{
        Label = $label
        Package = $package
        IconImage = $null
        Launchable = $launchable
        LaunchVisibility = if ($launchable) { [Windows.Visibility]::Visible } else { [Windows.Visibility]::Collapsed }
        SeparateWindows = $false
        ProxyText = $proxyText
        ProxyVisibility = if ($proxyText) { [Windows.Visibility]::Visible } else { [Windows.Visibility]::Collapsed }
    }
}

# --- Presentation properties of the visible tree -----------------------------
$script:Properties = @(
    'Background', 'Foreground', 'BorderBrush', 'BorderThickness', 'CornerRadius', 'Margin', 'Padding',
    'FontFamily', 'FontSize', 'FontWeight', 'FontStyle', 'Opacity', 'FlowDirection',
    'HorizontalAlignment', 'VerticalAlignment', 'HorizontalContentAlignment', 'VerticalContentAlignment',
    'TextAlignment', 'TextWrapping', 'TextTrimming', 'Fill', 'Stroke', 'StrokeThickness', 'Stretch',
    'Width', 'Height', 'MinWidth', 'MinHeight', 'MaxWidth', 'MaxHeight', 'Text', 'Content', 'ToolTip',
    'IsEnabled', 'Effect', 'Data', 'RenderTransform', 'LayoutTransform', 'ActualWidth', 'ActualHeight')

function Format-Number([double] $value) {
    if ([double]::IsNaN($value)) { return 'NaN' }
    if ([double]::IsInfinity($value)) { return 'Inf' }
    return [Math]::Round($value, 2).ToString('0.##', $script:Invariant)
}

function Format-Value($value) {
    if ($null -eq $value) { return $null }
    if ($value -is [double]) { return Format-Number $value }
    if ($value -is [string]) { return '"' + $value.Replace("`r", '\r').Replace("`n", '\n') + '"' }
    if ($value -is [Windows.Media.SolidColorBrush]) { return "Solid($($value.Color),$(Format-Number $value.Opacity))" }
    if ($value -is [Windows.Media.GradientBrush]) {
        $stops = @($value.GradientStops | ForEach-Object { "$($_.Color)@$(Format-Number $_.Offset)" }) -join ' '
        return "$($value.GetType().Name)($stops)"
    }
    if ($value -is [Windows.Thickness]) {
        $sides = @($value.Left, $value.Top, $value.Right, $value.Bottom) | ForEach-Object { Format-Number $_ }
        return 'T(' + ($sides -join ',') + ')'
    }
    if ($value -is [Windows.CornerRadius]) {
        $corners = @($value.TopLeft, $value.TopRight, $value.BottomRight, $value.BottomLeft) | ForEach-Object { Format-Number $_ }
        return 'R(' + ($corners -join ',') + ')'
    }
    if ($value -is [Windows.Media.Effects.DropShadowEffect]) {
        return "Shadow($($value.Color),$(Format-Number $value.BlurRadius),$(Format-Number $value.ShadowDepth),$(Format-Number $value.Direction),$(Format-Number $value.Opacity))"
    }
    if ($value -is [Windows.Media.Transform]) { return "$($value.GetType().Name)($($value.Value))" }
    if ($value -is [Windows.Media.Geometry]) { return $value.ToString($script:Invariant) }
    if ($value -is [Windows.UIElement]) { return "<$($value.GetType().Name)>" }
    return [Convert]::ToString($value, $script:Invariant)
}

function Write-Element($element, [int] $depth, $origin) {
    $name = if ($element -is [Windows.FrameworkElement] -and $element.Name) { "#$($element.Name)" } else { '' }
    $where = ''
    try {
        $point = $element.TransformToAncestor($origin).Transform([Windows.Point]::new(0, 0))
        $where = " @$(Format-Number $point.X),$(Format-Number $point.Y)"
    } catch { }
    $parts = [Collections.Generic.List[string]]::new()
    foreach ($property in $script:Properties) {
        $member = $element.PSObject.Properties[$property]
        if ($null -eq $member) { continue }
        $text = Format-Value $member.Value
        if ($null -ne $text) { $parts.Add("$property=$text") }
    }
    $script:Lines.Add(('  ' * $depth) + $element.GetType().Name + $name + $where + ' ' + ($parts -join ' '))
}

function Write-VisibleTree($element, [int] $depth, $origin) {
    Write-Element $element $depth $origin
    $count = [Windows.Media.VisualTreeHelper]::GetChildrenCount($element)
    for ($index = 0; $index -lt $count; $index++) {
        $child = [Windows.Media.VisualTreeHelper]::GetChild($element, $index)
        if ($child -is [Windows.UIElement] -and -not $child.IsVisible) { continue }
        Write-VisibleTree $child ($depth + 1) $origin
    }
}

function Wait-Layout($view) {
    $view.UpdateLayout()
    $view.Dispatcher.Invoke([Action] { }, [Windows.Threading.DispatcherPriority]::ContextIdle)
    $view.UpdateLayout()
}

function Save-Screen($view, [string] $language, [string] $screen) {
    $script:Lines.Add("== $language $screen")
    $content = $view.Content
    Write-VisibleTree $content 0 $content
    if (-not $ShotsDirectory) { return }
    $width = [int][Math]::Ceiling($content.ActualWidth * 2)
    $height = [int][Math]::Ceiling($content.ActualHeight * 2)
    $bitmap = [Windows.Media.Imaging.RenderTargetBitmap]::new($width, $height, 192, 192,
        [Windows.Media.PixelFormats]::Pbgra32)
    # A RightToLeft window draws its content mirrored and lets the window's own transform turn it
    # back. Rendering the content alone skips that transform (Hebrew came out as mirror writing),
    # so a RightToLeft screen is drawn through a brush that applies the same mirror.
    if ($content.FlowDirection -eq [Windows.FlowDirection]::RightToLeft) {
        $logicalWidth = $content.ActualWidth
        $visual = [Windows.Media.DrawingVisual]::new()
        $drawing = $visual.RenderOpen()
        $drawing.PushTransform([Windows.Media.MatrixTransform]::new(-1, 0, 0, 1, $logicalWidth, 0))
        $brush = [Windows.Media.VisualBrush]::new([Windows.Media.Visual] $content)
        $brush.Stretch = 'None'; $brush.AlignmentX = 'Left'; $brush.AlignmentY = 'Top'
        $drawing.DrawRectangle($brush, $null, [Windows.Rect]::new(0, 0, $logicalWidth, $content.ActualHeight))
        $drawing.Pop(); $drawing.Close()
        $bitmap.Render($visual)
    } else {
        $bitmap.Render($content)
    }
    $encoder = [Windows.Media.Imaging.PngBitmapEncoder]::new()
    $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $stream = [IO.File]::Create((Join-Path $ShotsDirectory "$language-$screen.png"))
    try { $encoder.Save($stream) } finally { $stream.Dispose() }
}

function Show-Offscreen($view, [double] $width, [double] $height) {
    $view.ShowInTaskbar = $false
    $view.ShowActivated = $false
    $view.WindowStartupLocation = 'Manual'
    $view.Left = -12000; $view.Top = 0
    $view.Width = $width
    if ($height -gt 0) { $view.Height = $height }
    $view.Show()
    Wait-Layout $view
}

# --- Every screen, both languages --------------------------------------------
if ($ShotsDirectory) { $null = [IO.Directory]::CreateDirectory($ShotsDirectory) }
foreach ($language in 'en', 'he') {
    $script:GesherUiLanguage = $language
    $isHe = ($language -eq 'he')
    $flowDirection = if ($isHe) { 'RightToLeft' } else { 'LeftToRight' }
    $script:ViewState = @{ AppItems = @(
        (New-FixtureApp 'Notes' 'com.example.notes' $true ''),
        (New-FixtureApp 'Maps' 'com.example.maps' $true '127.0.0.1:8080'),
        (New-FixtureApp 'Background service' 'com.example.service' $false '')
    ) }

    $window = New-PanelView 'dashboard' @{ PanelFlowDirection = [Windows.FlowDirection]$flowDirection }
    $homeApps = $window.FindName('AndroidHomeApps')
    $homeEmpty = $window.FindName('AndroidNoApps')
    $homeSearch = $window.FindName('AndroidHomeSearch')
    $homeSearchHint = $window.FindName('AndroidHomeSearchHint')
    $homeClearSearch = $window.FindName('AndroidHomeClearSearch')
    $androidAppsCount = $window.FindName('AndroidAppsCount')
    $homePage = $window.FindName('AndroidHomePage')
    $settingsPage = $window.FindName('AndroidSettingsPage')
    $categoryList = $window.FindName('AndroidSettingsCategories')
    $detailHost = $window.FindName('AndroidSettingsDetail')
    $appsOverview = $window.FindName('AndroidAppsOverview')
    $pageTitle = $window.FindName('AndroidSettingsPageTitle')
    $panelScroll = $window.FindName('PanelScroll')
    $panelLayout = $window.FindName('PanelLayout')
    $appsSplitter = $window.FindName('AppsSplitter')
    $upperCardsRow = $window.FindName('UpperCardsRow')
    $upperCardsScroll = $window.FindName('UpperCardsScroll')
    $script:InlineAppInfoState = $null
    $script:AndroidPage = 'home'
    $script:AndroidPageBeforeRecents = 'home'
    $window.FindName('AppsList').ItemsSource = $script:ViewState.AppItems
    try {
        Show-Offscreen $window 412 824
        foreach ($screen in $script:Screens) {
            Show-AndroidScreen $screen
            Wait-Layout $window
            Save-Screen $window $language $screen
        }
    } finally { $window.Close() }

    $maps = $script:ViewState.AppItems[1]
    $info = New-PanelView 'appinfo' @{ PanelFlowDirection = [Windows.FlowDirection]$flowDirection }
    $info.Title = $maps.Label
    $info.FindName('AppInfoLabel').Text = $maps.Label
    $info.FindName('AppInfoPackage').Text = $maps.Package
    $info.FindName('AppInfoLaunch').Visibility = $maps.LaunchVisibility
    # #781 on Gesher 0.4.0: Show-AndroidAppInfoWindow shows local storage without the private runtime.
    $localStorage = $info.FindName('AppInfoLocalStorage')
    if ($localStorage) { $localStorage.Visibility = 'Visible' }
    try { Show-Offscreen $info 412 824; Save-Screen $info $language 'appinfo' } finally { $info.Close() }

    # App Info as the installed private runtime shows it (#644 isolation), when the commit has it:
    # a64b2368 shows AppInfoIsolationRow; #781 on Gesher 0.4.0 shows the AppInfoIsolation button
    # and leaves local storage collapsed ($script:PrivateDesktop in Show-AndroidAppInfoWindow).
    $info = New-PanelView 'appinfo' @{ PanelFlowDirection = [Windows.FlowDirection]$flowDirection }
    $isolationRow = $info.FindName('AppInfoIsolationRow')
    if (-not $isolationRow -and $info.FindName('AppInfoLocalStorage')) { $isolationRow = $info.FindName('AppInfoIsolation') }
    if ($isolationRow) {
        $isolationRow.Visibility = 'Visible'
        $info.Title = $maps.Label
        $info.FindName('AppInfoLabel').Text = $maps.Label
        $info.FindName('AppInfoPackage').Text = $maps.Package
        $info.FindName('AppInfoLaunch').Visibility = $maps.LaunchVisibility
        try { Show-Offscreen $info 412 824; Save-Screen $info $language 'appinfo-private' } finally { $info.Close() }
    } else { $info.Close() }

    $brushes = [Windows.Media.BrushConverter]::new()
    # The confirmation dialog with the danger and the primary action style, by the
    # resource keys this commit's Show-ModernConfirmDialog chooses.
    foreach ($kind in 'danger', 'primary') {
        $badge = if ($kind -eq 'danger') { '#FFDAD6' } else { '#EEF1F8' }
        $confirm = New-PanelView 'confirm' @{
            PanelFlowDirection = [Windows.FlowDirection]$flowDirection
            PanelBadgeBackground = $brushes.ConvertFromString($badge)
        }
        $styleKey = if ($kind -eq 'danger') { $script:ConfirmStyleKeys[0] } else { $script:ConfirmStyleKeys[1] }
        $confirm.Resources['PanelConfirmStyle'] = $confirm.Resources[$styleKey]
        $confirm.Title = Get-GesherText 'cp_uninstall_title'
        $confirm.FindName('DialogTitle').Text = $confirm.Title
        $confirm.FindName('DialogMessage').Text = $maps.Package
        $confirm.FindName('BtnConfirm').Content = Get-GesherText 'cp_btn_uninstall'
        $confirm.FindName('BtnCancel').Content = Get-GesherText 'cp_update_cancel'
        $screen = if ($kind -eq 'danger') { 'confirm' } else { 'confirm-primary' }
        try { Show-Offscreen $confirm 480 0; Save-Screen $confirm $language $screen } finally { $confirm.Close() }
    }

    $message = New-PanelView 'message' @{
        PanelFlowDirection = [Windows.FlowDirection]$flowDirection
        PanelBadgeBackground = $brushes.ConvertFromString('#FFDAD6')
        PanelBadgeForeground = $brushes.ConvertFromString('#BA1A1A')
        PanelMessageSymbol = '!'
    }
    $message.Title = Get-GesherText 'cp_title'
    $message.FindName('DialogMessage').Text = Get-GesherText 'cp_open_logs_failed' @('Access is denied.')
    $message.FindName('BtnOk').Content = Get-GesherText 'cp_dialog_ok'
    try { Show-Offscreen $message 460 0; Save-Screen $message $language 'message' } finally { $message.Close() }
}

[IO.File]::WriteAllLines([IO.Path]::GetFullPath($OutFile), $script:Lines, [Text.UTF8Encoding]::new($false))
"VIEW DUMP $($script:Lines.Count) lines"
