# Control Center screenshots

Every Control Center page in English and Hebrew, rendered on a GitHub-hosted
Windows Server 2022 runner (fork `dudua99/gesher`, workflow "Control Center
checks (fork runner)" on branch `ci/control-center-runner`) with WPF
`RenderTargetBitmap` at 192 DPI (2x), from the production view loader
(`New-PanelView`) and the production navigation (`Show-AndroidScreen`), window
412 x 824. Dialogs are 460 wide.

Where to get them:

- Draft release **`control-center-shots`** in `dudua99/gesher` (all 34 PNG files).
- Workflow artifact `shots-<commit>` of the same run (see PR_BODY.md for the run).

The images were produced by the run and not opened by the author of this
branch; please review them before the PR.

Notes on what the renders show: no Android runtime is running, so status
texts are their defaults (device stopped, store not installed, no battery or
network state read on the runner), app icons are empty, and the Apps list
holds three fixture apps. The Recent apps page is shown in its empty state.

| Page | What it shows | English | Hebrew |
| --- | --- | --- | --- |
| `home` | Home screen (launcher): clock, Settings icon, launchable apps, app search | `en-home.png` | `he-home.png` |
| `settings` | Settings: searchable list of destinations | `en-settings.png` | `he-settings.png` |
| `device` | Settings > Device: runtime status, Support Gesher button, Start/Stop | `en-device.png` | `he-device.png` |
| `apps` | Settings > Apps: see all apps, install, network for all apps | `en-apps.png` | `he-apps.png` |
| `allapps` | Settings > Apps > See all apps: installed apps (fixture: Notes, Maps with a proxy, Background service) | `en-allapps.png` | `he-allapps.png` |
| `battery` | Settings > Battery | `en-battery.png` | `he-battery.png` |
| `bluetooth` | Settings > Bluetooth | `en-bluetooth.png` | `he-bluetooth.png` |
| `google` | Settings > Google (microG, accounts) | `en-google.png` | `he-google.png` |
| `store` | Settings > App store (Aurora Store) | `en-store.png` | `he-store.png` |
| `camera` | Settings > Camera and media | `en-camera.png` | `he-camera.png` |
| `storage` | Settings > Storage (PC storage, new destination for #719) | `en-storage.png` | `he-storage.png` |
| `updates` | Settings > System update | `en-updates.png` | `he-updates.png` |
| `about` | Settings > About: support card, status line, Open logs | `en-about.png` | `he-about.png` |
| `recents` | Recent apps (empty state) | `en-recents.png` | `he-recents.png` |
| `appinfo` | App Info window (fixture: Maps) | `en-appinfo.png` | `he-appinfo.png` |
| `confirm` | Confirmation dialog (uninstall Maps) | `en-confirm.png` | `he-confirm.png` |
| `message` | Message dialog (PC storage error) | `en-message.png` | `he-message.png` |
