# Control Center on #781 (arch/control-center-781): manual test on Windows

Machine: Windows 11 Pro 26300 with the full llvm-mingw Gesher build in WSL.
Everything below uses the installer built from branch `arch/control-center-781`
(head given in PR_BODY.md). One installed APK is enough; a second one with its
own proxy shows the restored proxy line.

## 1. Build and install

In WSL, from the repository root:

    git fetch origin arch/control-center-781 && git checkout arch/control-center-781
    ./build.sh                      # the usual full Gesher build
    # then build the installer as usual (tools/package, Inno Setup) and install
    # it on Windows over the existing Gesher.

Expected: Setup completes. The install directory (`%LOCALAPPDATA%\Programs\Gesher`
by default) contains, next to `gesher-control-panel.ps1`, every Control Center
file. PowerShell check (prints nothing when every file is there):

    $d = "$env:LOCALAPPDATA\Programs\Gesher"
    $pages = 'home','settings','device','apps','allapps','notifications','battery','storage','bluetooth','google','store','camera','updates','about','recents'
    $modules = 'private-desktop','logs','preferences','proxy','runtime','metadata','apps','refresh','access','requests','dialogs','updates','camera','storage','accounts','background-actions','install','app-actions','support','navigation','status','recents','device-settings'
    @('gesher-panel-theme.xaml','gesher-panel-dashboard.xaml','gesher-panel-appinfo.xaml','gesher-panel-confirm.xaml','gesher-panel-message.xaml',
      'gesher-android-host.ps1','gesher-android-appinfo.ps1','gesher-android-appdata.ps1','gesher-app-context-menu.ps1','gesher-panel-native.ps1') +
      ($pages | % { "gesher-panel-page-$_.xaml" }) + ($modules | % { "gesher-panel-$_.ps1" }) |
      ? { -not (Test-Path (Join-Path $d $_)) }

## 2. Give one app its own proxy (for the restored proxy line)

    & "$env:LOCALAPPDATA\Programs\Gesher\gesher-app.cmd" proxy <package> 127.0.0.1:8080

(or Settings > Apps > See all apps > the app > Network, in the Control Center).

## 3. Open the Control Center (Hebrew, then English)

Start menu > Gesher Control Center. Repeat the walk below once with Windows
display language Hebrew and once English, or for one session from PowerShell:

    $env:GESHER_PANEL_UI_LANGUAGE = 'he'   # then 'en'
    powershell -NoProfile -STA -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\Programs\Gesher\gesher-control-panel.ps1"

Expected on open: shishko's phone-sized window with the home screen (clock,
date, Settings as the first icon, then launchable apps), the status bar (time,
the PC's real network state and battery) and the Back / Home / Recents bar.
Hebrew is right to left. Nothing should look different from #781 except the
proxy line of step 4.

## 4. Walk every screen

From home open Settings, then each destination; come back with the bottom
Back key each time.

| Destination | Expected |
| --- | --- |
| Device | Status, the Support button (#698) in the Settings header, Start/Stop. Start the device: the status turns to running. |
| Apps | See all apps, Install app, Network for all apps. |
| Apps > See all apps | Every installed app. **The app from step 2 shows its proxy under its package name** (the only visible change against #781). Tap an app: App Info opens inside Settings. Right-click an app: shishko's context menu. |
| App Info | Open (hidden for an app without a launcher activity), Uninstall, storage, Clear cache, Permissions (special access, including Battery optimization from #674), Network, Separate windows. With the installed private runtime (`gesher-app.exe` in the install directory), storage and Clear cache are hidden and Permissions shows **Isolation** (#644) before Network: it opens a menu with "Restore isolation and close app" and "Disable isolation…"; choosing one runs `gesher-app.ps1 app-isolation <package> <isolated or unisolated>` (Windows may ask for consent; cancelling leaves the app as it was). Without the private runtime the Isolation button is not shown. |
| Notifications | The Windows / Android notification style choice. |
| Battery | The PC's battery and charging state, the battery percentage switch. |
| Storage | PC storage switch and one switch per drive (#719); the choice persists after reopening. |
| Bluetooth | Whether the PC has a Bluetooth radio; Open Windows Bluetooth settings. |
| Google | microG enable/disable, sign-in, microG settings, Manage accounts. |
| App store | Aurora Store install/open. |
| Camera and media | The image picker fallback switch. |
| System update | Version, status, automatic checks, Check for updates (#667). |
| About | The support card, the status line and Open logs. |

Recents (square key): the visible Gesher app windows; tapping one brings it to
the front, its close button closes it.

Also: an uninstall confirmation (App Info > Uninstall, then Cancel) and a
message dialog (for example Open logs with the logs folder removed) look as in
#781.

## 5. Screenshots for the owner

The fork runner renders every screen in both languages (SCREENSHOTS.md). To
capture the real window instead: open the screen and press Win+Shift+S, window
mode, once in Hebrew and once in English.

## 6. Report

For each step: pass/fail and, for a failure, the screen, the language, what you
saw, and `%LOCALAPPDATA%\Gesher\logs\control-panel.log` (Settings > About >
Open logs).
