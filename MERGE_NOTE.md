# Merged current `main` into this branch

Merge commit `42a76368` merges `main` at `9783e4d` (#644 installed private
runtime and app isolation, #815). Two follow-up commits keep #644's app
isolation reachable in the Android layout: `32485e3f` (test) and `a64b2368`
(fix). Head: `a64b2368`.

## Where each `main` change went

This branch splits `gesher-control-panel.ps1` into a composition script and
`gesher-panel-<module>.ps1` modules, and the dashboard into
`gesher-panel-page-*.xaml`. Every change `main` made to the old files is in the
file that now owns that code, with `main`'s text unchanged:

| `main` change (#644) | Now in |
| --- | --- |
| `$script:PublicShellRoot` | `gesher-control-panel.ps1` (composition, after `$root`) |
| `$script:PrivateDesktop`, the desktop-cache paths, `Invoke-PrivateDesktopCommand`, `Sync-PrivateDesktopState`, `Get-PrivateDeviceStatus` | new module `gesher-panel-private-desktop.ps1`, dot-sourced where those statements ran (after the settings paths); installed by `gesher.iss` |
| private-runtime branches of `Set-CameraImagePickerEnabled`, `Set-PcStorageSettings`, `Set-AppSeparateWindows` | `gesher-panel-preferences.ps1` |
| private-runtime branch of `Set-ProxySetting` | `gesher-panel-proxy.ps1` |
| `Get-DeviceStatus` asks the private runtime first | `gesher-panel-runtime.ps1` |
| `Get-StateStamp` syncs the desktop state and stamps published apps | `gesher-panel-metadata.ps1` |
| `Get-PublicAppStamp`, `Get-InstalledApps` reading `public-shell`, `Update-AppsView` `ShellDir` | `gesher-panel-apps.ps1` |
| `Receive-PanelRequest` claims the request from the private runtime | `gesher-panel-requests.ps1` |
| `Show-AppIsolationMenu` | `gesher-panel-app-actions.ps1` |
| `AppIsolationVisibility` window resource, `cp_btn_app_isolation` branch of the Apps list click handler | `gesher-control-panel.ps1` (event wiring), same place in the statement order |
| Isolation button in the old dashboard's app row (`gesher-panel-dashboard.xaml`) | #781's Android rows have one action (open App Info). Isolation is now in **App Info > Permissions**, after Network, shown only with the installed private runtime, as #644's button was; it opens #644's menu for that app (`32485e3f` test, `a64b2368` fix) |
| `AppIsolation` action (`gesher-panel-actions.ps1`), texts, `gesher.iss`, other files | merged without conflict |
| `ControlPanelVirtualizationChecks.ps1` | keeps #644's private-bridge setup; Android rows still have one visible action |

## Proof

Reference: the same merge and the same two commits made on `914a1bb7` (step 1
final, before the restructuring): branch `ref/control-center-781-main`
(`6d828821` merge, `334153f0` test, `565d8a71` fix). Fork run
<https://github.com/dudua99/gesher/actions/runs/49282502058> (windows-2022,
runner commit `69a2b175`):

    VIEWS IDENTICAL 6d828821 -> 42a76368 (2420 lines, sha256 d03b1bfd4ac43729)
    VIEWS IDENTICAL 565d8a71 -> a64b2368 (2594 lines, sha256 d8083be2c1c9be24)
    AST 6d828821 -> 42a76368: AST DIFFERS: changed function Show-ModernConfirmDialog
    AST 565d8a71 -> a64b2368: AST DIFFERS: changed function Show-ModernConfirmDialog

The one AST difference is this branch's intended style-key rename
(`PrimaryButton` -> `DialogPrimaryButton`, as before the merge); all other
function definitions and every top-level statement, in order, are the same.
The merge's dump equals the pre-merge head's (`d03b1bfd4ac43729`): no visible
change without the private runtime. The fix's dump adds App Info with the
isolation row in both languages.

Control Center checks per commit (23 `ci.yml` lines and 9 steps of
`android-control-center-integration.yml`):

| Commit | Passed | Failed |
| --- | --- | --- |
| `42a76368` merge | 32/32 | - |
| `32485e3f` test | 30/32 | App Info standalone and integrated lifecycle (expected, before the fix) |
| `a64b2368` head | **32/32** | - |

Linux at `a64b2368`: `tools/test_control_center_ui.py` PASS (967 checks, 231
text keys), `tools/i18n/generate.py --check` and `tools/i18n/check.py --check`
PASS, `tools/ci/test_preflight_plan.py` 7 tests OK, contrast audit 105 checked,
0 failures.

Screenshots re-rendered from `a64b2368` into the draft release
`control-center-781-shots` (40 PNGs, adds `en/he-appinfo-private.png`).
