# Screenshots: Windows Share row and "Windows calendar app" row, on the chooser RTL fix

Read RULES.md first. Fork-only CI work: nothing here goes to a PR or to upstream, and nothing is
posted on GitHub. Never open or view an image file; judge shots only by the numbers below.

## Why
The owner approves UI from real screenshots before a PR. Two pending PRs add a row to Gesher's
chooser (`compat/credentials/account_chooser.inc`):
- `feat/windows-share` (`2475fe96`): the "Windows Share" row in SEND choosers.
- `feat/windows-calendar-insert` (`fa18130d`): the `Windows calendar app` handler row
  ("Add to calendar" chooser; probe `tests/apps/calendarinsert`, `.ChooserActivity`).
On main the chooser is never mirrored, so Hebrew shots of both came out left-to-right. That is
fixed on `fix/chooser-rtl-layout` (`0431df71`, CI green; its own shots passed the gate). The
owner wants the Share and calendar shots taken ON TOP of that fix.

## What exists
- `ci/chooser-rtl-shots` (`ec69751c`): the workflow to copy. It learned that PrintWindow
  captures of a DWM-RTL window come out mirrored, so it publishes SCREEN copies, reports ink
  positions (`ink_report.py`) and gates he vs en (Hebrew must be closer to the mirrored English).
  Read its commits and `.github/workflows/chooser-rtl-shots.yml` first.
- `ci/windows-share-shots` (`8ac2693a`): the older Share shot workflow (PrintWindow only, no
  gate that passes on main). Its SEND scene and capture are useful; its capture method is not.

## The work
1. New branch `ci/share-calendar-shots` from `fix/chooser-rtl-layout`; merge `feat/windows-share`
   and `feat/windows-calendar-insert` (merge commits, no rebase, no force-push). If they
   conflict, resolve in the merge and say how in the report.
2. Fork-only workflow `share-calendar-shots.yml` built from the chooser-rtl-shots one (screen
   copies + ink report + gate). Scenes, each in en-US and he-IL:
   - `share-send`: an ACTION_SEND chooser (text/plain is enough) with the Windows Share row and
     at least one other row, so the list is not a single entry.
   - `calendar-insert`: the "Add to calendar" chooser with `Windows calendar app`
     (single-choice auto-launch off, as the probe does).
   Log each chooser window's text, position, and WS_EX_LAYOUTRTL / WS_EX_RTLREADING / WS_EX_RIGHT.
3. Dispatch it. Publish a DRAFT release `share-calendar-shots` on the fork with the PNGs and
   `rtl-check.txt` (one line per scene: `RTL|LTR <scene> same=<d> mirrored=<d>`, as the chooser
   gate prints). Pass = both Hebrew scenes RTL, English scenes laid out as on main.
4. Also dispatch `ci.yml` on the merged branch once, to make sure the three changes build and
   pass together (known flakes you may rerun once: DNS 10013, WebView2 AuthenticationException,
   microg-gms on one image). Report the run id and result; a failure caused by the combination
   is a finding for the owner, not something to fix on the feature branches.

## Report (end of session)
Branch head, workflow run id, release name, every `rtl-check.txt` line, the logged window
styles for each Hebrew scene, the ci.yml run result, and any merge conflict. Never end your turn
while a run you started is running.
