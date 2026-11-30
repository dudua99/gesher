# Control Center (arch/control-center): manual test on Windows

Machine: Windows 11 Pro 26300 with the full llvm-mingw Gesher build in WSL.
Everything below uses the installer built from branch `arch/control-center`
(head given in PR_BODY.md). No Android app is needed beyond one installed APK.

## 1. Build and install

In WSL, from the repository root:

    git fetch origin arch/control-center && git checkout arch/control-center
    ./build.sh                      # the usual full Gesher build
    # then build the installer as usual (tools/package, Inno Setup), and
    # install it on Windows over the existing Gesher.

Expected: Setup completes. `%LOCALAPPDATA%\Programs\Gesher` (or the install
directory you chose) contains, next to `gesher-control-panel.ps1`:

- `gesher-panel-theme.xaml` and 14 `gesher-panel-page-*.xaml` files
- `gesher-panel-appinfo.xaml`, `gesher-android-host.ps1`,
  `gesher-android-appinfo.ps1`, `gesher-android-appdata.ps1`
- the 12 modules `gesher-panel-{preferences,proxy,runtime,refresh,apps,requests,access,logs,updates,dialogs,accounts,navigation}.ps1`

PowerShell check (prints nothing when every file is there):

    $d = "$env:LOCALAPPDATA\Programs\Gesher"
    'gesher-panel-theme.xaml','gesher-panel-appinfo.xaml','gesher-android-host.ps1','gesher-android-appinfo.ps1','gesher-android-appdata.ps1' +
      ('home','settings','device','apps','allapps','battery','bluetooth','google','store','updates','camera','storage','about','recents' | % { "gesher-panel-page-$_.xaml" }) +
      ('preferences','proxy','runtime','refresh','apps','requests','access','logs','updates','dialogs','accounts','navigation' | % { "gesher-panel-$_.ps1" }) |
      ? { -not (Test-Path (Join-Path $d $_)) }

## 2. Open the Control Center (Hebrew, then English)

Start menu > Gesher Control Center. Repeat the steps once with Windows display
language Hebrew and once English. Or, from PowerShell, for one session:
`$env:GESHER_LOCALES='he'; powershell -NoProfile -STA -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\Programs\Gesher\gesher-control-panel.ps1"`
(then `'en'`).

Expected on open: a phone-sized window with the home screen (clock, date,
Settings as the first icon, then launchable apps), a status bar with the time,
the real Wi-Fi/Ethernet state and the real battery (no battery icon on a
desktop without one), and the Back / Home / Recents bar. Hebrew is right to
left.

## 3. Walk every page

From home, open Settings, then each destination, and come back with the
bottom Back key each time:

| Destination | Expected |
| --- | --- |
| Device | Status chip (stopped/running), the pink "Support Gesher" button (#698) and Start/Stop. Start the device: the chip turns to running. |
| Apps | See all apps (count), Install app, Network for all apps. |
| Apps > See all apps | Every installed app; an app with a per-app proxy shows the proxy under its package name. Tap an app: App Info opens inside Settings. |
| App Info | Open (hidden for an app without a launcher activity), Uninstall, storage and cache sizes, Clear cache, Permissions (the original App info dialog with special access, including **Battery optimization** from #674), Network, Separate windows. |
| Battery | The PC's battery percentage and charging state, or "no battery". |
| Bluetooth | Whether the PC has a Bluetooth radio; "Open Windows Bluetooth settings" opens ms-settings:bluetooth. |
| Google | microG enable/disable, Google sign-in, microG settings, Manage accounts. |
| App store | Aurora Store install/open. |
| Camera and media | The image-picker fallback switch. |
| Storage | **New in this branch** (#719): "PC Storage" switch and one switch per fixed/removable drive. Turn it on, pick a drive, close and reopen the Control Center: the choice persists (`data\system\pc-storage.properties`). |
| System update | Version, status, automatic checks, Check for updates (#667: a rejected download shows the reason). |
| About | The pink support card with the heart (#698), the status line and Open logs. |

Recents (square key): lists the visible Gesher app windows; tapping one brings
it to the front, the close button closes it.

## 4. Screenshots for the owner

The CI run renders every page in both languages (SCREENSHOTS.md). To capture
the real window instead: open the page and press Win+Shift+S, window mode.

## 5. Report

For each step: pass/fail and, for a failure, the page, language, what you saw,
and `%LOCALAPPDATA%\Gesher\logs\control-panel.log` (Settings > About > Open logs).
