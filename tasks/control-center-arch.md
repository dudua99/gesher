# Control Center: adopt shishko's Android-style design, then organize its architecture (RFC #713)

Read RULES.md first (especially "Code style: modern and readable"). The project owner decided:
**use the new Control Center design that forum user shishko published** (his fork
`https://github.com/shishkoM/gesher`, branch `feature/android-preserved-navigation`, head
`8504aa6c`; it is exactly what he shared as a ZIP) and **our job is only the architecture**:
no visual design of our own, no new features. Never push to shishko's repository; never post
anywhere. Never open or view image files (screenshots poison the session) - you may produce them.

## 0. Branch
`git remote add shishko https://github.com/shishkoM/gesher.git && git fetch shishko`. Create
`arch/control-center` from `shishko/feature/android-preserved-navigation`. Keep his commits as they
are (no rebase, no squash): his authorship must stay visible. Push to `origin` early.

## 1. Bring it up to upstream main (merge commit)
`git merge upstream/main`. Known conflict: `tools/package/gesher-panel-dashboard.xaml`. Since his
base (`5392660d`) upstream changed the Control Center in #667 (updater checks), #674 (battery
optimization exemption), #698 (more prominent support section), #719 (non-system PC storage and
pre-selected drives) - recheck with `git log 5392660d..upstream/main -- tools/package compat/windows`.
Every one of those features must keep working inside the new design: put each where his Android
Settings navigation naturally holds it (e.g. battery exemption under Settings > Battery, storage
under Settings > Storage, support where his layout puts help). Run his tests
(`tests/windows/shell/Android*Checks.ps1`, his workflow `.github/workflows/android-settings-ui.yml`)
and the upstream Control Center checks (find them: grep tools/ and tests/ for
`gesher-control-panel`, `gesher-panel-`) - they run on Windows runners, so push and use this fork's
Actions (`gh` does not work here; read results through the GitHub MCP tools if available, else
state what the owner must check).

## 2. Organize the architecture (no behavior change against step 1)
Prove "no behavior change" with the same tests before and after, and say so per commit.
- **One theme.** Extract brushes, styles, control templates and sizes from
  `gesher-panel-dashboard.xaml`, `gesher-panel-appinfo.xaml`, `gesher-panel-confirm.xaml`,
  `gesher-panel-message.xaml` into one ResourceDictionary (e.g. `gesher-panel-theme.xaml`) that every
  window merges; remove the duplicates. Our earlier branch `origin/feat/ui-design-system`
  (`tools/package/GesherTheme.xaml`, `gesher-panel-view.ps1`) shows a loading mechanism you may
  reuse - NOT its colors or visual design; shishko's look is the design.
- **Pages.** Split the 1,300-line dashboard XAML into one XAML file per screen of his navigation
  (home/launcher, Settings list, Apps, App Info inline, network, battery, Bluetooth, storage,
  support/about...), loaded by the view loader. Respect the separation rules of #422
  (`docs/ui-presentation-separation.md`, `docs/architecture.md` "Desktop script responsibilities"
  and "Native presentation boundaries").
- **Script modules.** `gesher-control-panel.ps1` (about 3,200 lines, 111 functions) becomes a short
  composition script plus dot-sourced modules by responsibility: runtime/device control, app catalog
  and launch, install, Settings navigation (back stack), status providers (his
  `gesher-android-host.ps1` already is one), App Info/data (his files), updater, support/logs,
  localization helpers. One responsibility per module, no module reaching into another's state.
- **Packaging.** Every new or removed file must be updated in `tools/package/gesher.iss` and every
  packaging/verification list (`tools/package/assemble-artifacts.py`,
  `tools/package/test-verified-artifact.py`, `tools/test_portable_package.py` and any other
  consumer - grep for an existing panel file name to find them all).
- **Static check.** A small test (see `tools/ui/check_ui.py` on `origin/feat/ui-design-system`)
  that every `StaticResource`/`DynamicResource` key resolves in the theme or the page, and every
  `ui-messages.json` key the scripts/XAML use exists in Hebrew and English. Wire it like
  comparable checks (`ci.yml`, `tools/ci/preflight_plan.py`).
- **Preview tooling stays out.** `tools/ui-preview/*` and the ZIP-publishing parts of his workflow
  are for his forum preview, not for the product: leave them out of the upstream-bound result
  (remove in a clearly named commit), keeping his real tests.

## 3. Screenshots for the owner's approval (owner's rule: UI changes need screenshots first)
On a Windows runner of this fork, render every page in Hebrew and English to PNG (WPF
`RenderTargetBitmap`, the way his tests open the windows) and publish them as a workflow artifact
and a draft release `control-center-shots`. Do not open the images. List them in
`SCREENSHOTS.md` with page names.

## Deliverables
Branch `arch/control-center`; branch `notes/control-center-pr` with `PR_BODY.md` (credits
shishko as the designer and author of the original commits; what the merge kept from upstream;
the architecture changes; test output before/after; not verified), `HUMAN_TEST.md`,
`SCREENSHOTS.md`. Final message: head SHAs, conflicts and how each was resolved, test results.
