# Followed #781's new head and current `main`

shishko updated #781 to `f383af85` ("Merge current main and adapt Android
Control Center to Gesher 0.4.0 protected profiles"). That head already merges
`main` at `c4c35a6` (#818, #821, #822, #823, #825, #826), the current `main`.

- `4099c992` merges `f383af85` into this branch.
- Merging `upstream/main` after that gives "Already up to date", so there is no
  second merge commit.
- `8da312d3` (fix) copies #781's new texts into the message catalog.
- `2eecbd02` (test) updates `Issue32And33Contracts.ps1` for #781's dialog sizing.

Head: `2eecbd02`.

## Where each change to the old files went

This branch splits `gesher-control-panel.ps1` into a composition script and
`gesher-panel-<module>.ps1` modules. It splits the dashboard into
`gesher-panel-page-*.xaml` and `gesher-panel-theme.xaml`. Every change that
#781 and `main` made to the old files is now in the file that owns that code.
The text is unchanged, except that colors already named as theme brushes use
the brush (for example `#415F91` is `PrimaryBrush`).

| Change (#781 `f383af85`, or `main` where marked) | Now in |
| --- | --- |
| `Start-PanelDiagnostics` replaces `Open-PanelLogsFolder` (`main` #823) | `gesher-panel-logs.ps1` |
| Open logs tooltip and click, Export diagnostics button (`main` #823) | `gesher-panel-support.ps1` |
| Error dialogs offer Export diagnostics (`main` #823); message and confirmation dialogs fit the work area | `gesher-panel-dialogs.ps1` |
| `Get-InstalledApps` reads `metadata.properties` as UTF-8 | `gesher-panel-apps.ps1` |
| `Get-AppInstallTimes` returns nothing in a protected profile | `gesher-panel-requests.ps1` |
| `AppIsolationVisibility` window resource removed (App Info now reads `$script:PrivateDesktop`); home launcher package pattern; live timer ticks while the window is visible | `gesher-control-panel.ps1` |
| `Show-AppIsolationMenu` uses the app context-menu styles | `gesher-panel-app-actions.ps1` |
| Battery status "Plugged in" | `gesher-panel-status.ps1` |
| `Get-AndroidRuntimePath` (protected runtime); Recent apps reports a failed close or activate | `gesher-panel-recents.ps1` |
| `Update-AndroidClock` refreshes the indicators on every tick and the clock once a minute; inline App Info Back returns to `ReturnTo` | `gesher-panel-navigation.ps1` |
| Notification settings in a protected profile; the battery switch saves on click and reverts on error | `gesher-panel-device-settings.ps1` |
| `AndroidLauncherTile` padding | `gesher-panel-theme.xaml` |
| Status bar time left to right; charging glyph as a `Path` | `gesher-panel-dashboard.xaml` |
| Home clock placeholder, launcher tile size, label line height | `gesher-panel-page-home.xaml` |
| Notification page names, Windows notification settings button | `gesher-panel-page-notifications.xaml` |
| Package name left to right; his proxy line style | `gesher-panel-page-allapps.xaml` |
| Status line, Open logs and Export diagnostics buttons (`main` #823) | `gesher-panel-page-about.xaml` |
| Comment wording, whitespace | dashboard, `gesher-panel-page-settings.xaml`, `gesher-panel-page-apps.xaml` |
| App Info local-storage block and isolation button; confirmation and message dialog changes | `gesher-panel-appinfo.xaml`, `-confirm.xaml`, `-message.xaml` (merged in place) |
| `gesher-diagnostics.ps1` (`main` #823) | installed by `gesher.iss` next to the modules |
| `ControlPanelLogsChecks.ps1` (`main` #823; it no longer reads the panel source) | taken from `main` |
| Files the restructuring did not touch (`gesher-android-*.ps1`, `gesher-app-context-menu.ps1`, `gesher-panel-native.ps1`, his checks and workflow, `main`'s other files) | merged as they are |

**One copy kept.** #781's new head now does two things this branch had done:

- **#644's isolation in App Info.** His `AppInfoIsolation` button is shown with
  the private runtime. This branch had added an `AppInfoIsolationRow` in
  `a64b2368` (checks in `32485e3f`).
- **Each app's proxy in Settings > Apps.** His row has its own proxy line. This
  branch had added one in `914a1bb7`.

The merge keeps **his** copy of both and drops ours. The conflicting checks
(`AndroidInlineAppInfoChecks.ps1`, `ControlPanelVirtualizationChecks.ps1`,
`ControlPanelPresentationChecks.ps1`) take his version, adapted only to load
the composed panel and to install the theme.

## Found on #781's new head (each fix is its own commit)

- **New texts only in the generated file.** Six new texts and seven changed texts are only in
  `tools/package/ui-messages.json`, not in the source catalog
  `tools/i18n/messages.json`. The new keys are `android_battery_plugged`,
  `android_recent_action_failed`, `android_pref_error`,
  `android_window_options`, `android_open_notifications` and
  `android_protected_notifications`. `tools/i18n/generate.py --check` and
  `tools/test_control_center_ui.py` fail. `8da312d3` copies his texts unchanged
  into the catalog and regenerates the Java and native catalogs.
- **A `ci.yml` check fails on his dialog sizing.** `Issue32And33Contracts.ps1`
  fails on his new dialog sizing with "The property 'MaxHeight' cannot be found on this
  object". It also fails on `f383af85` itself. The check runs the production
  dialog code against a modeled window. `2eecbd02` models the sizes the XAML
  declares and checks that the dialog fits the work area. This is a test-only
  change.
- **Two `ci.yml` checks still fail on `f383af85` alone.** `ControlPanelLaunchChecks.ps1`
  ("The dashboard must define one localized Launch button") and
  `ControlPanelUpdateChecks.ps1` ("Application area was squeezed out") still
  target the old layout. This branch adapted both in `2ee0eded`. They pass here.

## Proof

The reference is the same two merges and the same two commits made on the
branch before the restructuring, `ref/control-center-781-main`:

- `e84763df`: merge
- `befe3611`: catalog fix
- `aea2d8da`: check fix

Fork run <https://github.com/dudua99/gesher/actions/runs/49332314192>
(windows-2022, runner commit `139ba3ab`):

    VIEWS IDENTICAL e84763df -> 4099c992 (2576 lines, sha256 9dc24e0008d894a9)
    VIEWS IDENTICAL befe3611 -> 8da312d3 (2576 lines, sha256 9dc24e0008d894a9)
    VIEWS IDENTICAL aea2d8da -> 2eecbd02 (2576 lines, sha256 9dc24e0008d894a9)
    AST e84763df -> 4099c992: AST DIFFERS: changed function Show-ModernConfirmDialog
    AST befe3611 -> 8da312d3: AST DIFFERS: changed function Show-ModernConfirmDialog
    AST aea2d8da -> 2eecbd02: AST DIFFERS: changed function Show-ModernConfirmDialog

The one AST difference is this branch's intended style-key rename
(`PrimaryButton` -> `DialogPrimaryButton`). All other function definitions and
every top-level statement, in order, are the same. Every view dump also equals
the dump of #781's head `f383af85` (`9dc24e0008d894a9`), so the merged branch
shows exactly what #781 shows.

The table counts the Control Center checks for each commit: 23 `ci.yml` lines
and the 9 steps of `android-control-center-integration.yml`.

| Commit | Passed | Failed |
| --- | --- | --- |
| `f383af85` #781 head | 29/32 | Launch, Update (old layout), Issue32And33 (dialog sizing) |
| `4099c992` merge | 31/32 | Issue32And33 (dialog sizing) |
| `8da312d3` catalog fix | 31/32 | Issue32And33 (dialog sizing) |
| `2eecbd02` head | **32/32** | - |

The reference commits have the same results as their head commits.

Linux at `2eecbd02`:

- `tools/test_control_center_ui.py`: PASS (992 checks, 239 text keys).
- `tools/i18n/generate.py --check` and `tools/i18n/check.py --check`: PASS.
- `tools/ci/test_preflight_plan.py`: 7 tests OK.
- Contrast audit: 104 checked, 0 failures. That is 104 at `f383af85`'s
  reference merge as well; the earlier 105 came from the previous #781 head.

Screenshots were re-rendered from `2eecbd02` by run 49336010872 (Hebrew screens checked right-to-left) into the draft release
`control-center-781-shots` (40 PNGs, all replaced).
