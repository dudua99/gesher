# Control Center: fixes and architecture on top of #781 (RFC #713)

**Stacked on #781 (head `f383af85`). Please review only the commits not in #781:
`git log f383af85..2eecbd02`.**

## Credits

The design, the Android-style Control Center and everything in #781 (now `f383af85`) are
by **shishko** (#781, <https://github.com/shishkoM/gesher>, branch
`feat/android-control-center-default-upstream`), unchanged and with his
authorship. The project owner chose this design; this branch changes no
design and adds no feature. It adds merges with current `main`, the fixes
step 1 found (each a test commit, then the fix), an architecture
reorganization with no behavior change, and the merge of #781's update to
Gesher 0.4.0 (`f383af85`) into that reorganization. #781 now places #644's
app isolation in App Info and shows each app's proxy itself, so this branch
keeps his version of both.

## Contract

This is Gesher's own desktop UI; no Android-visible API changes. The Android
behaviors the Control Center exposes keep their contracts and their code paths
(only moved between files):

- Special app access, including battery optimization (#674), still goes through
  `SpecialAccess.java` from App Info > Permissions (AOSP
  [`PowerManager.isIgnoringBatteryOptimizations`](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/os/PowerManager.java),
  `Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`).
- App Info requests from Android (ADR 0087) keep the request/result queue
  (`gesher-panel-requests.ps1`, unchanged function bodies).
- App isolation (#644) runs the same `gesher-app.ps1 app-isolation` action
  through #644's menu; it is offered only when the installed private runtime
  is present, as #644's row button was.
- Status bar values remain the PC's real state (battery, network, Bluetooth
  radio), unchanged code in `gesher-panel-status.ps1`.

## Before / after (what the user sees)

- Before (#781 head): shishko's Control Center. An app with its own proxy looks
  like every other app in Settings > Apps > See all apps.
- After: the same Control Center, pixel for pixel in the view dump: since
  `f383af85` the dump of this branch equals #781's own (`9dc24e0008d894a9`),
  including his proxy line in the app list and his Isolation button in App Info.
  Every upstream
  Control Center feature is reachable: #667 updates (Settings > System update),
  #674 battery optimization (App Info > Permissions), #698 support (the Settings
  header button and the About card), #719 storage (Settings > Storage), and
  #644 app isolation (App Info > Permissions > Isolation, with the installed
  private runtime; #644 put it in the old dashboard row, which #781 replaced
  by one App Info action).

## Step 1: what #781 had, against the problems found on the earlier branch

| Check | Found on #781 (`ddc7d60d`) | Commits |
| --- | --- | --- |
| UI texts in the source catalog | **Broken.** 94 texts were only in the generated `tools/package/ui-messages.json`, not in `tools/i18n/messages.json`; `tools/i18n/check.py --check` (ci.yml) fails and the next regeneration would drop them. | `6642838d` test, `dc8a476d` fix |
| Upstream Control Center checks | **Broken.** Five `ci.yml` checks (Presentation, Launch, Virtualization, Update layout, Issue32And33) still targeted the old dashboard layout. | `2ee0eded` (adapted to open pages through the production navigation) |
| Per-app proxy status in Settings > Apps | **Dropped again.** `ProxyText`/`ProxyVisibility` computed, bound nowhere. | `2ee0eded` test (Presentation), `914a1bb7` fix |
| Setup / packaging installs every file | OK: `gesher.iss` installs `gesher-panel-appinfo.xaml`, `gesher-android-{host,appinfo,appdata}.ps1`, `gesher-app-context-menu.ps1`, `gesher-panel-native.ps1`; the portable ZIP is built from the same list (`package-portable.ps1`). The installed-package step of `ci.yml` now also checks them. | `2ee0eded` |
| Upstream features #667, #674, #698, #719 and newer | OK, all reachable (see above). Newer `main` changes under `tools/package` since `2021b054` (#792, `gesher-app.ps1`) do not touch the Control Center. | merge `7b5d0f73` |

Merges: `7b5d0f73` merges `main` at `05af1782` without conflicts.
`42a76368` merges `main` at `9783e4d` (#644, #815) after the restructuring:
each change to the old panel script went to the module that owns that code
(MERGE_NOTE.md lists where), #644's private-runtime code to a new module
`gesher-panel-private-desktop.ps1`. #644's row Isolation button has no place in
#781's Android rows, so `32485e3f` (test) and `a64b2368` (fix) put it in App
Info.
`4099c992` merges #781's new head `f383af85` (which already contains `main` at
`c4c35a6`) the same way. That head now does the two things `914a1bb7` and
`a64b2368` had done, so the merge keeps shishko's copies and drops ours.

### Step 1 again, on #781's new head `f383af85`

| Check | Found | Commits |
| --- | --- | --- |
| UI texts in the source catalog | **Broken again.** 6 new and 7 changed texts are only in `ui-messages.json`. `generate.py --check` and `tools/test_control_center_ui.py` fail. | `8da312d3` fix (the existing static check is the test) |
| Upstream Control Center checks | **Broken.** `Issue32And33Contracts.ps1` fails on his dialog work-area sizing ("The property 'MaxHeight' cannot be found"). Launch and Update still target the old layout on his branch; `2ee0eded` already adapts them here. | `2eecbd02` (test-only: models the sizes) |
| Per-app proxy status | OK on his head (his own proxy line). | ours dropped in `4099c992` |
| #644 isolation reachable | OK on his head (App Info `AppInfoIsolation`, private runtime only). | ours dropped in `4099c992` |
| Setup installs every file | OK: `gesher.iss` installs `gesher-diagnostics.ps1` (#823) and every module and page. `tools/test_control_center_ui.py` checks this. | `4099c992` |
| Upstream features #667, #674, #698, #719, #823 diagnostics | OK, all reachable (Export diagnostics in About and on error dialogs). | `4099c992` |

## Architecture (no behavior change)

- `758cc90b` one theme (`gesher-panel-theme.xaml`) merged into every window by
  the view loader before parsing; a style a window applied implicitly is keyed
  in the theme and the window keeps a one-line implicit style based on it; the
  dialog's `PrimaryButton` is `DialogPrimaryButton` so keys are unique; two
  unused styles dropped.
- `608c84f2` the 19 recurring colors (173 uses) are named theme brushes by
  Material role.
- `b777dd1f` one XAML file per screen (`gesher-panel-page-<name>.xaml`, 15
  screens), included by the loader before parsing: one element tree, one name
  scope.
- `eea3d32e` the 3,498-line `gesher-control-panel.ps1` becomes a 395-line
  composition script and 22 modules by responsibility
  (`gesher-panel-<module>.ps1`); the #817 merge adds a 23rd,
  `gesher-panel-private-desktop.ps1`.
- `1cb57b98` docs/architecture.md describes the structure.
- Tests: `tools/test_control_center_ui.py` (every resource key resolves, every
  used text exists in he/en in the source catalog, Setup installs every view,
  page and module), wired in `ci.yml` and `tools/ci/preflight_plan.py`.

## Validation

### After following #781's new head `f383af85` (#817, round 2)

Fork run <https://github.com/dudua99/gesher/actions/runs/49332314192>
(windows-2022, branch `ci/control-center-781-runner`, runner commit `139ba3ab`).
The reference is the same merges and commits made on `914a1bb7`'s line before
the restructuring: branch `ref/control-center-781-main` (`e84763df` merge,
`befe3611` catalog fix, `aea2d8da` check fix).

    VIEWS IDENTICAL e84763df -> 4099c992 (2576 lines, sha256 9dc24e0008d894a9)
    VIEWS IDENTICAL befe3611 -> 8da312d3 (2576 lines, sha256 9dc24e0008d894a9)
    VIEWS IDENTICAL aea2d8da -> 2eecbd02 (2576 lines, sha256 9dc24e0008d894a9)
    AST e84763df -> 4099c992: AST DIFFERS: changed function Show-ModernConfirmDialog
    AST befe3611 -> 8da312d3: AST DIFFERS: changed function Show-ModernConfirmDialog
    AST aea2d8da -> 2eecbd02: AST DIFFERS: changed function Show-ModernConfirmDialog

That AST difference is the intended style-key rename of `758cc90b`; nothing else differs.
#781's head `f383af85` gives the same dump (`9dc24e0008d894a9`).

| Commit | What | Checks | Failed |
| --- | --- | --- | --- |
| `f383af85` | #781 head | 29/32 | Launch, Update (old layout), Issue32And33 (dialog sizing) |
| `4099c992` | merge #781 head | 31/32 | Issue32And33 |
| `8da312d3` | catalog fix | 31/32 | Issue32And33 |
| `2eecbd02` | head | **32/32** | - |

The reference commits give the same results.

Linux, local (head `2eecbd02`): `tools/test_control_center_ui.py` PASS (992
checks, 239 text keys); `tools/i18n/generate.py --check` and
`tools/i18n/check.py --check` PASS; `tools/ci/test_preflight_plan.py` 7 tests
OK; `tests/windows/shell/android_material_contrast.py` 104 checked, 0 failures
(104 on #781's head as well).

### After merging `main` at `9783e4d` (#817)

Fork run <https://github.com/dudua99/gesher/actions/runs/49282502058>
(windows-2022, branch `ci/control-center-781-runner`, runner commit
`69a2b175`). The reference is the same merge and the same two App Info commits
made on `914a1bb7` (before the restructuring), branch
`ref/control-center-781-main`; each head commit is compared with its
reference by the view dump and the composed-panel AST:

    VIEWS IDENTICAL 6d828821 -> 42a76368 (2420 lines, sha256 d03b1bfd4ac43729)
    VIEWS IDENTICAL 565d8a71 -> a64b2368 (2594 lines, sha256 d8083be2c1c9be24)
    AST 6d828821 -> 42a76368: AST DIFFERS: changed function Show-ModernConfirmDialog
    AST 565d8a71 -> a64b2368: AST DIFFERS: changed function Show-ModernConfirmDialog

(the intended style-key rename of `758cc90b`; nothing else differs). The view
dump at `a64b2368` also holds App Info with the isolation row shown, in both
languages.

| Commit | What | Checks | Failed |
| --- | --- | --- | --- |
| `6d828821` | reference merge on `914a1bb7` | 32/32 | - |
| `42a76368` | merge `main` | **32/32** | - |
| `334153f0` / `32485e3f` | App Info isolation test, reference / head | 30/32 | App Info standalone and integrated lifecycle: "App Info isolation row missing or shown without the private runtime", "App Info does not offer isolation with the installed private runtime" (before the fix) |
| `565d8a71` | reference fix | 32/32 | - |
| `a64b2368` | head | **32/32** | - |

Linux, local (head `a64b2368`):

    $ python3 tools/test_control_center_ui.py
    PASS: Control Center UI resources and texts (967 checks, 231 text keys)
    $ python3 tools/i18n/generate.py --check && python3 tools/i18n/check.py --check
    PASS: UI language selection, Hebrew, RTL, fallback and literal arguments
    PASS: Launcher failure mapping 44 checks (real mapper and catalog; host language selection)
    $ python3 tools/ci/test_preflight_plan.py
    Ran 7 tests ... OK
    $ python3 tests/windows/shell/android_material_contrast.py
    {"checked": 105, "failures": []}
    PASS: accessible literal text contrast across Android panels

Negative control: with the new module left out of `gesher.iss`,
`tools/test_control_center_ui.py` fails ("gesher.iss does not install
gesher-panel-private-desktop.ps1").

### Before the #817 merge (restructuring commits)

Windows: fork run <https://github.com/dudua99/gesher/actions/runs/49245520397>
(GitHub-hosted Windows Server 2022, branch `ci/control-center-781-runner`,
runner commit `3b3fd6a4`). For each commit below the runner exports the commit,
runs **that commit's own** Control Center checks one script per process (the 20
Control Center lines of `ci.yml` `windows-host-contracts` on Windows PowerShell
5.1, its 3 PowerShell 7 lines, and the 9 steps of shishko's
`android-control-center-integration.yml`: 32 checks), and dumps every view.

| Commit | What | Checks | Failed |
| --- | --- | --- | --- |
| `ddc7d60d` | #781 head | 27/32 | Presentation, Launch, Virtualization, Update, Issue32And33 (old layout) |
| `7b5d0f73` | merge `main` | 27/32 | same five |
| `2ee0eded` | adapted checks (test before fix) | 31/32 | Presentation: "Per-app proxy status bindings missing" |
| `914a1bb7` | step 1 final | **32/32** | - |
| `758cc90b` | theme | **32/32** | - |
| `608c84f2` | brushes | **32/32** | - |
| `b777dd1f` | pages | **32/32** | - |
| `eea3d32e` | modules | **32/32** | - |
| `1cb57b98` | head | **32/32** | - |

No behavior change, measured. The view dump loads every view through the
commit's production loader (`New-PanelView`) in English and Hebrew, opens all 15
screens with the commit's production `Show-AndroidScreen`, renders App Info, both
confirmation styles (the keys taken from that commit's
`Show-ModernConfirmDialog`) and the message dialog, and writes every visible
element's presentation properties (brushes, fonts, margins, paddings, sizes,
corner radii, effects, geometry, text, alignment, flow direction, position and
actual size):

    VIEWS IDENTICAL 914a1bb7 -> 758cc90b (2420 lines, sha256 d03b1bfd4ac43729)
    VIEWS IDENTICAL 914a1bb7 -> 608c84f2 (2420 lines, sha256 d03b1bfd4ac43729)
    VIEWS IDENTICAL 914a1bb7 -> b777dd1f (2420 lines, sha256 d03b1bfd4ac43729)
    VIEWS IDENTICAL 914a1bb7 -> eea3d32e (2420 lines, sha256 d03b1bfd4ac43729)
    VIEWS IDENTICAL 914a1bb7 -> 1cb57b98 (2420 lines, sha256 d03b1bfd4ac43729)

(`ddc7d60d` .. `2ee0eded` give 2418 lines: the two extra lines at `914a1bb7`
are the restored proxy line of the fixture app.)

The PowerShell parser, on the panel with its modules inlined, each commit
against the one before:

    AST 914a1bb7 -> 758cc90b: AST DIFFERS: changed function Show-ModernConfirmDialog
    AST 758cc90b -> 608c84f2: AST IDENTICAL: 117 functions, 223 top-level statements in order
    AST 608c84f2 -> b777dd1f: AST IDENTICAL: 117 functions, 223 top-level statements in order
    AST b777dd1f -> eea3d32e: AST IDENTICAL: 117 functions, 223 top-level statements in order
    AST eea3d32e -> 1cb57b98: AST IDENTICAL: 117 functions, 223 top-level statements in order

The one difference is the intended key rename in `Show-ModernConfirmDialog`
(`'PrimaryButton'` -> `'DialogPrimaryButton'`); the dump of the primary-style
confirmation is identical. In the module commit 16 function definitions move to
their module (none that code looks up by name at run time, none referred to by a
statement they cross); statements keep their order.

Also: composing the dashboard with its 15 pages gives the previous element tree
exactly (elements, attributes, text, order).

Linux, local (head `1cb57b98`):

    $ python3 tools/test_control_center_ui.py
    PASS: Control Center UI resources and texts (957 checks, 228 text keys)
    $ python3 tools/i18n/generate.py --check && python3 tools/i18n/check.py --check
    PASS: UI language selection, Hebrew, RTL, fallback and literal arguments
    PASS: Launcher failure mapping 44 checks (real mapper and catalog; host language selection)
    $ python3 tools/ci/test_preflight_plan.py
    Ran 7 tests ... OK
    $ python3 tests/windows/shell/android_material_contrast.py
    {"checked": 105, "failures": []}
    PASS: accessible literal text contrast across Android panels
    $ javac app/java/com/gesher/app/locale/UiMessages.java   # regenerated, compiles

Negative controls for the static check: at `ddc7d60d` it fails with 81 texts
missing from the catalog (`--root` on an export of that commit); at the head, a
misspelled style key, a missing theme brush, an empty Hebrew text, a removed
catalog key, a module and a page left out of `gesher.iss` each fail it. The
contrast audit without the brush resolver fails ("too few actual text surfaces
checked").

## Not verified

- Not run on a real Gesher install or on the owner's Windows 11 machine
  (HUMAN_TEST.md); the fork runner is Windows Server 2022 without a Gesher build,
  installer or Android runtime, and runs only the Control Center checks listed
  above, not this repository's full `ci.yml` (no build, no installer, no e2e).
- #644's private-runtime paths (`gesher-app.exe` present: desktop-state sync,
  public-shell apps, private settings commands, the isolation menu and its
  action) run only as the upstream checks exercise them; not with a real
  installed private runtime. #781's App Info Isolation button was checked
  (by his checks) to appear only with the private runtime and to route its
  package to #644's menu. No check confirmed that it changes an app's isolation.
- #781's protected-profile paths (notification settings, `Get-AndroidRuntimePath`
  under `Gesher Raw USB Broker`, local cache hidden) and `main`'s diagnostics
  helper (#823, UAC, ZIP export) were only checked by the checks listed above.
- The fork runner starts each `ci.yml` line in its own PowerShell process;
  `ci.yml` runs them in one step.
- Screenshots (SCREENSHOTS.md, draft release `control-center-781-shots`) were
  rendered by the runner and not looked at by the author; the owner reviews
  them. They show fixture data and default status texts.
- Real hardware states (battery present, Bluetooth radio, Wi-Fi) are only what
  the runner has.
- shishko's native heads-up notification renderer and Java changes
  (`compat/windows/android_heads_up.cc`, `NotificationManagerService.java`,
  `WindowsHost.java`) are untouched here and were not built or reviewed by this
  branch.
- Remaining structure work, left for later so this stays a no-behavior-change
  change: modules still share the panel's script-scope state (`$script:ViewState`,
  `$script:UpdateState`, control variables such as `$window`); the composition
  script holds the event wiring; dialogs built in code (proxy, accounts) keep
  literal colors; `Update-PanelWindowLayout`'s desktop branch and other legacy
  paths are kept.
- Overlap: no open upstream branch reorganizes the Control Center. shishko's
  #804 and #805 are on an older base without #781's files; #794 adds catalog
  texts and will need a trivial merge in `tools/i18n/messages.json`.
