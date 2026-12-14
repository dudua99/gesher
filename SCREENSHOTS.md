# Control Center screenshots (#781 with the architecture commits)

Every Control Center screen in English and Hebrew, rendered on a GitHub-hosted
Windows Server 2022 runner (fork `dudua99/gesher`, workflow "Control Center
checks (fork runner, #781)", branch `ci/control-center-781-runner`) with WPF
`RenderTargetBitmap` at 192 DPI (2x). The windows come from the production view
loader (`New-PanelView`) and the screens are opened by the production navigation
(`Show-AndroidScreen`); the main window is 412 x 824, App Info 412 x 824, the
confirmation dialogs 480 wide and the message dialog 460 wide.

Where to get them:

- Draft release **`control-center-781-shots`** in `dudua99/gesher` (40 PNG files),
  replaced by run <https://github.com/dudua99/gesher/actions/runs/49336010872>
  from commit `2eecbd02` (the branch head after following #781's `f383af85`), runner
  commit `1f035b0d` (Hebrew screens rendered through their mirror and checked to be
  right-to-left before publishing).
- The workflow artifact `control-center-runner-<runner commit>` of the run named
  above (folder `shots/`); artifacts expire after 90 days.

The images were produced by the run and not opened by the author of this
branch; please review them before the PR.

What the renders show: no Android runtime runs on the runner, so status texts
are their defaults (device stopped, store not installed), the status bar shows
no battery or network state, the clock reads 09:41 (set by the dump script) and the date 14 December,
app icons are empty and the app lists hold three fixture apps (Notes, Maps with
its own proxy 127.0.0.1:8080, and Background service without a launcher
activity). Recent apps is shown in its empty state.

| Screen | What it shows | English | Hebrew |
| --- | --- | --- | --- |
| `home` | Home screen: clock, Settings icon, launchable apps, app search | `en-home.png` | `he-home.png` |
| `settings` | Settings: searchable list of destinations, Support button in the header | `en-settings.png` | `he-settings.png` |
| `device` | Settings > Device: runtime status, Start/Stop | `en-device.png` | `he-device.png` |
| `apps` | Settings > Apps: see all apps, install, network for all apps | `en-apps.png` | `he-apps.png` |
| `allapps` | Settings > Apps > See all apps: the fixture apps; Maps shows its proxy (restored line) | `en-allapps.png` | `he-allapps.png` |
| `battery` | Settings > Battery | `en-battery.png` | `he-battery.png` |
| `storage` | Settings > Storage (PC storage, #719) | `en-storage.png` | `he-storage.png` |
| `notifications` | Settings > Notifications (Windows or Android style) | `en-notifications.png` | `he-notifications.png` |
| `bluetooth` | Settings > Bluetooth | `en-bluetooth.png` | `he-bluetooth.png` |
| `google` | Settings > Google (microG, accounts) | `en-google.png` | `he-google.png` |
| `store` | Settings > App store (Aurora Store) | `en-store.png` | `he-store.png` |
| `camera` | Settings > Camera and media | `en-camera.png` | `he-camera.png` |
| `updates` | Settings > System update (#667) | `en-updates.png` | `he-updates.png` |
| `about` | Settings > About: support card, status line, Open logs (#698) | `en-about.png` | `he-about.png` |
| `recents` | Recent apps (empty state) | `en-recents.png` | `he-recents.png` |
| `appinfo` | App Info window (fixture: Maps) | `en-appinfo.png` | `he-appinfo.png` |
| `appinfo-private` | App Info as the installed private runtime shows it (#781 `f383af85`): Permissions shows Isolation (#644) before Network, storage and cache are hidden | `en-appinfo-private.png` | `he-appinfo-private.png` |
| `confirm` | Confirmation dialog, danger action (uninstall) | `en-confirm.png` | `he-confirm.png` |
| `confirm-primary` | Confirmation dialog, primary action style | `en-confirm-primary.png` | `he-confirm-primary.png` |
| `message` | Message dialog (an Open logs error) | `en-message.png` | `he-message.png` |
