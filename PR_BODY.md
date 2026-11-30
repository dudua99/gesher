# Control Center: Android Settings design (by shishko), brought up to main and organized (RFC #713)

## Credits

The design and the original 90 commits are by **shishko**
(<https://github.com/shishkoM/gesher>, branch `feature/android-preserved-navigation`,
head `8504aa6c`), kept unchanged with his authorship. The project owner chose
this design. This PR adds a merge with `main`, the fixes the merge needed,
tests, and an architecture reorganization with no behavior change.

## Contract

This is Gesher's own desktop UI (the Control Center); no Android-visible API
changes. The Android behaviors it exposes keep their contracts:

- Special app access, including battery optimization exemption (#674), still
  goes through `SpecialAccess.java` via App Info > Permissions (AOSP
  `Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` /
  [`PowerManager.isIgnoringBatteryOptimizations`](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/os/PowerManager.java)).
- App info requests from Android (ADR 0087) keep the request/result queue.
- Status bar values are real Windows state: battery and charging from
  Windows, Wi-Fi signal from WLAN, a Bluetooth radio only when Windows has one;
  nothing is shown when unavailable.

## Before / after (what the user sees)

- Before: the desktop dashboard (cards + app list).
- After: a phone-sized launcher with Settings (shishko's design). Every
  upstream Control Center feature is reachable:
  - #667 updater provenance: Settings > System update (unchanged controls).
  - #674 battery optimization: App Info > Permissions (special access list).
  - #698 support: "Support Gesher" button next to Start/Stop on
    Settings > Device; the pink support card on Settings > About.
  - #719 PC storage: a new Settings > Storage destination (next to Camera).
  - Per-app proxy status is shown again under the package in the Apps list
    (the redesign had dropped it).

## Changes

Merge and fixes (behavior):
- `3b035ad3` merge `main`; conflict in `gesher-panel-dashboard.xaml` (header,
  camera card, support card) resolved as listed above.
- `c2cd4bcd` the 88 new texts were only in the generated `ui-messages.json`;
  they are now in `tools/i18n/messages.json` (CI translation check failed).
- `1f29e650` test, `22424987` fix: Setup did not install
  `gesher-panel-appinfo.xaml` and `gesher-android-{host,appinfo,appdata}.ps1`,
  so an installed Gesher could not open the Control Center.
- `d75d6b63`, `041a5198` five upstream checks adapted to the new layout
  (they open the pages through the production navigation, see commit messages).

Architecture (no behavior change):
- `486bbbb6` (+ `15e96d35`, `4c3b16e6` follow-up fixes) one theme
  `gesher-panel-theme.xaml` merged into every window by the view loader.
- `a14d1317` the 14 recurring colors are named theme brushes.
- `15161a58` one XAML file per screen (`gesher-panel-page-*.xaml`), included by
  the loader before parsing; same element tree, same name scope.
- `12631c06` the 3,412-line script becomes a 629-line composition script and
  12 modules by responsibility.
- `57a47dad` preview installer and ZIP/release publishing removed; checks kept.
- `1f29e650` `tools/test_control_center_ui.py`: every resource key resolves,
  every used text exists in he/en, Setup installs every view/page/module.

## Validation

Fork run <https://github.com/dudua99/gesher/actions/runs/46401834272> (Windows Server
2022, Windows PowerShell 5.1 and PowerShell 7; branch `ci/control-center-runner`,
which checks out each commit below and runs the named steps of that commit's own
`ci.yml` and `android-settings-ui.yml`, one test script at a time).

| Commit | What | Checks |
| --- | --- | --- |
| `8504aa6c` | shishko head (earlier run 46398312153) | Presentation, Launch, Virtualization, Update layout, Issue32And33 fail (layout changed) |
| `3b035ad3` | merge | same five fail |
| `d75d6b63` | adapted tests | Presentation fails (proxy status missing): test before fix |
| `041a5198` | step 1 final | 43 passed, 0 failed |
| `4c3b16e6` | theme + brushes | 43 passed, 0 failed |
| `15161a58` | pages | 42 passed; shishko's text structure step fails (adapted in `57a47dad`) |
| `12631c06` | modules | 42 passed; same step |
| `e4167faf` | head | **43 passed, 0 failed** |

The 43 are: the 25 + 4 Control Center/updater lines of `ci.yml`
`windows-host-contracts` (PS 5.1 and PS 7), Issue32And33 (475 checks), the
portable package contracts, and the 8 steps of `android-settings-ui.yml`
(navigation, real App Info windows, inline App Info, XAML render, live status).

No behavior change, measured: a runner script loads every view through the
production loader in English and Hebrew, opens all 14 Settings screens with the
production `Show-AndroidScreen`, plus App Info, confirmation and message
windows, and dumps each visual element's presentation properties (brushes,
fonts, margins, sizes, text, visibility, actual size). The dump of every
structural commit is byte-identical to step 1 final:

    VIEWS IDENTICAL 041a5198 -> 4c3b16e6 (13924 lines, sha256 1e0dad8d6a0692ea)
    VIEWS IDENTICAL 041a5198 -> 15161a58 (13924 lines, sha256 1e0dad8d6a0692ea)
    VIEWS IDENTICAL 041a5198 -> 12631c06 (13924 lines, sha256 1e0dad8d6a0692ea)
    VIEWS IDENTICAL 041a5198 -> e4167faf (13924 lines, sha256 1e0dad8d6a0692ea)

Also: composing the dashboard shell with its pages gives the previous element
tree exactly; inlining the 12 modules gives the previous 117 function bodies
byte for byte and the previous 472 top-level statements in order.

Linux, local:

    $ python3 tools/test_control_center_ui.py
    PASS: Control Center UI resources and texts (897 checks, 222 text keys)
    $ python3 tools/i18n/check.py
    PASS: UI language selection, Hebrew, RTL, fallback and literal arguments
    PASS: Launcher failure mapping 44 checks (real mapper and catalog; host language selection)
    $ python3 tools/ci/test_preflight_plan.py    # OK (6 tests)

Negative controls for the static check: a misspelled style key, a removed
Hebrew text, a removed catalog key, and (at `1f29e650`) the four files Setup did
not install each fail it.

## Not verified

- Not run on a real Gesher install or on the owner's Windows 11 machine (see
  HUMAN_TEST.md); CI uses GitHub's Windows Server 2022 runners in this fork,
  not this repository's full `ci.yml` (no build, no installer, no e2e).
- Screenshots were rendered but not looked at by the author; the owner
  reviews them (SCREENSHOTS.md, draft release `control-center-shots`).
- Behavior with real hardware states (battery present, Bluetooth radio, Wi-Fi)
  is only exercised on the runner's own state.
- The fork runner runs each listed `ci.yml` test line in its own process, not
  in one script as `ci.yml` does; the upstream `ci.yml` itself was not run.
- Design decisions for the owner: where the #698 header button sits (Device
  page), the Storage icon/tint (taken from the existing palette), and that at
  the minimum window height Settings > Apps scrolls the page and the list.
- Remaining structure work: modules still share script-scope state defined in
  the composition script (`$script:ViewState`, `$script:UpdateState` ...);
  the composition script still holds the event wiring; colors set from code
  (status chips) are literals; dead legacy paths (the old row-button routing
  and `Update-PanelWindowLayout`'s desktop branch) are kept, not removed.
- Intermediate commits `15161a58`..`12631c06` fail shishko's text-based
  structure step, which `57a47dad` adapts to the page files and modules.

## Overlap

- Our own open upstream PR #706 (`work/apps-control-center-690`, default tab)
  changes the same dashboard and conflicts with this design.
- No other open upstream branch reorganizes the Control Center.
