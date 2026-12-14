# Control Center architecture on top of shishko's PR #781 (RFC #713)

Read RULES.md first ("Code style: modern and readable" applies). Context: forum user shishko
opened gesher-runtime/gesher#781 ("Make Android-style Control Center the built-in default", branch
`feat/android-control-center-default-upstream` of `https://github.com/shishkoM/gesher`, head
`ddc7d60d`, CLA signed). The project owner decided: **his design is the design; our job is only the
architecture, stacked on his PR.** No visual change, no new feature. Never push to shishko's repo,
never post anywhere, never open or view image files.

We already did this once on his older branch: `origin/arch/control-center` (head `e4167faf`, notes in
`origin/notes/control-center-pr`: read PR_BODY.md there first). Reuse its method and tools, not its
commits blindly: his #781 branch is a fresh port onto current main with more code (app context menu,
native heads-up notifications, material parity checks).

## 0. Branch
`git remote add shishko https://github.com/shishkoM/gesher.git && git fetch shishko`. Create
`arch/control-center-781` from `shishko/feat/android-control-center-default-upstream`. If upstream
main moved since his head, merge `upstream/main` (merge commit) and resolve keeping both sides.

## 1. Check his branch for the problems we found last time (test first, then fix, each its own pair)
- UI texts only in the generated `tools/package/ui-messages.json` but missing from the source
  catalog `tools/i18n/messages.json` (find how ui-messages.json is produced and what CI checks it).
- Setup (`tools/package/gesher.iss`) or any packaging/verification list not installing every new
  view/page/script (`gesher-panel-appinfo.xaml`, `gesher-android-*.ps1`, `gesher-app-context-menu.ps1`,
  `gesher-panel-native.ps1`...): grep the consumers of an existing panel file name
  (`tools/package/assemble-artifacts.py`, `tools/package/test-verified-artifact.py`,
  `tools/test_portable_package.py`, ...).
- Per-app proxy status visible in the Apps list (it was dropped once).
- Every upstream Control Center feature still reachable (#667 updater, #674 battery optimization,
  #698 support, #719 storage, and anything newer: `git log 2021b054..upstream/main -- tools/package`).
Report what you found even when nothing is broken.

## 2. Architecture, no behavior change (same method as `origin/arch/control-center`)
- One theme ResourceDictionary merged into every window; repeated colors as named brushes.
- One XAML file per Settings screen, included by the view loader before parsing (same element tree).
- `gesher-control-panel.ps1` becomes a short composition script plus dot-sourced modules by
  responsibility (runtime/device, app catalog/launch, install, navigation back stack, status
  providers, App Info/data, context menu, updater, support/logs, localization). One responsibility
  per module; no module reaching into another's state.
- `tools/test_control_center_ui.py`: every resource key resolves, every used text exists in he/en,
  Setup installs every view/page/module. Wire it like comparable checks (`ci.yml`,
  `tools/ci/preflight_plan.py` + its test).
- **Proof of no behavior change:** reuse the view-dump runner from the old branch (look for it in
  `origin/ci/control-center-runner` if present, else in the old PR_BODY): load every view through the
  production loader in English and Hebrew, open every Settings screen with the production
  navigation, dump each visual element's presentation properties; the dump must be byte-identical
  before and after every structural commit. Plus his Windows checks
  (`tests/windows/shell/Android*Checks.ps1`, his workflow
  `.github/workflows/android-control-center-integration.yml`) and the upstream Control Center
  checks. These need Windows runners: push a runner branch the way the old work did and say exactly
  which run the owner must trigger (gh does not work here).

## 3. Screenshots for the owner (owner's rule: UI work is approved from screenshots)
Same as before: every page in he/en via RenderTargetBitmap on a Windows runner, published as a draft
release `control-center-781-shots`, listed in SCREENSHOTS.md. Do not open them.

## Deliverables
Branch `arch/control-center-781`; branch `notes/control-center-781-pr` with `PR_BODY.md` (stacked
on #781: "review only the commits after ddc7d60d"; credits shishko; findings of step 1; architecture;
the byte-identical proof; not verified), `HUMAN_TEST.md`, `SCREENSHOTS.md`. Final message: head SHAs,
what step 1 found, test results, which Actions runs the owner must start.
