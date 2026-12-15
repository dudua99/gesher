# Screenshots of the production intent chooser dialog of one source tree with the Windows
# Share row (share-send) and the Windows calendar app row (calendar-insert), in English
# and Hebrew, for UI review (.github/workflows/share-calendar-shots.yml). Fork-only.
#
# Builds <Tree>'s compat/credentials/account_crypto.c (which includes the chooser
# dialog) as a DLL for a HotSpot JVM, opens it through SystemServer.java and captures
# it with capture_chooser.exe. The driver and its row texts always come from the tree
# this script is in, so "before" and "after" show the same rows and differ only in the
# dialog's code. Writes <Out>/<en|he>-<Label>-<scene>.png copied from the screen, as
# the user sees the dialog, with a .log beside each holding the capture tool's layout
# facts, and the PrintWindow capture of the same dialog under the same name in
# <Out>-printwindow. PrintWindow returns the client area mirrored when
# DWMWA_NONCLIENT_RTL_LAYOUT is set, so only the screen copies show the real layout.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $Tree,
    [Parameter(Mandatory)][ValidateSet('before','after')][string] $Label,
    [Parameter(Mandatory)][string] $Out,
    [Parameter(Mandatory)][string] $MingwBin,
    [Parameter(Mandatory)][string] $CaptureExe
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3
Add-Type -AssemblyName System.Drawing

$Tree = (Resolve-Path -LiteralPath $Tree).Path
$work = Join-Path $env:RUNNER_TEMP "share-calendar-$Label"
$printOut = "$Out-printwindow"
New-Item -ItemType Directory -Force -Path $work, $Out, $printOut | Out-Null

function Build-ChooserLibrary {
    $library = Join-Path $work 'chooser.dll'
    & (Join-Path $MingwBin 'x86_64-w64-mingw32-clang.exe') -shared -O2 -UNOGDI -Wall -Wextra -Werror `
        "-I$PSScriptRoot\include" "-I$env:JAVA_HOME\include" `
        (Join-Path $Tree 'compat\credentials\account_crypto.c') -o $library `
        -lcrypt32 -lshell32 -luser32 -lgdi32
    if ($LASTEXITCODE -ne 0) { throw "The chooser library of $Label did not build" }
    $library
}

function Build-Driver {
    $classes = Join-Path $work 'classes'
    $harnessTree = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    & (Join-Path $env:JAVA_HOME 'bin\javac.exe') -encoding UTF-8 -d $classes `
        (Join-Path $PSScriptRoot 'com\gesher\server\SystemServer.java') `
        (Join-Path $harnessTree 'tests\account-chooser-native\com\gesher\server\IntentChooser.java') `
        (Join-Path $harnessTree 'app\java\com\gesher\app\locale\UiMessages.java')
    if ($LASTEXITCODE -ne 0) { throw 'The shot driver did not compile' }
    $classes
}

function Save-Png([string] $bmp, [string] $png) {
    $image = [System.Drawing.Image]::FromFile($bmp)
    try { $image.Save($png, [System.Drawing.Imaging.ImageFormat]::Png) } finally { $image.Dispose() }
    Remove-Item -LiteralPath $bmp
}

function Take-Shot([string] $library, [string] $classes, [string] $locale, [string] $scene) {
    $name = '{0}-{1}-{2}' -f $locale.Substring(0, 2), $Label, $scene
    $log = Join-Path $Out "$name.log"
    $env:GESHER_LOCALES = $locale
    $java = Start-Process -FilePath (Join-Path $env:JAVA_HOME 'bin\java.exe') -PassThru -NoNewWindow `
        -ArgumentList @('-cp', "`"$classes`"", 'com.gesher.server.SystemServer', "`"$library`"", $scene) `
        -RedirectStandardOutput "$log.java" -RedirectStandardError "$log.err"
    $bmp = Join-Path $work "$name.bmp"
    $screenBmp = Join-Path $work "$name-screen.bmp"
    $capture = & $CaptureExe $java.Id $bmp $screenBmp
    $captureExit = $LASTEXITCODE
    if (-not $java.WaitForExit(30000)) { $java.Kill(); throw "$name did not close after Cancel" }
    $lines = @($capture) + @(Get-Content "$log.java") + @(Get-Content "$log.err")
    Set-Content -LiteralPath $log -Value $lines -Encoding UTF8
    Remove-Item -LiteralPath "$log.java", "$log.err"
    $lines | ForEach-Object { Write-Host "  $name | $_" }
    if ($captureExit -ne 0) { throw "Capturing $name failed ($captureExit)" }
    Save-Png $screenBmp (Join-Path $Out "$name.png")
    Save-Png $bmp (Join-Path $printOut "$name.png")
    Write-Host "shot $name.png"
}

$library = Build-ChooserLibrary
$classes = Build-Driver
foreach ($locale in 'en-US', 'he-IL') {
    foreach ($scene in 'share-send', 'calendar-insert') { Take-Shot $library $classes $locale $scene }
}
