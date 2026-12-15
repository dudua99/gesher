# Share and calendar chooser rows on the chooser right-to-left fix (fork-only, not a PR)

This is a UI review record, not a contribution. Nothing here goes upstream.

## What was shot

Branch `ci/share-calendar-shots` = `fix/chooser-rtl-layout` (`0431df71`) merged with
`feat/windows-share` (`2475fe96`) and `feat/windows-calendar-insert` (`fa18130d`), plus the
fork-only harness `tests/share-calendar-shots/` and `.github/workflows/share-calendar-shots.yml`
(built from `ci/chooser-rtl-shots`: screen copies, ink report, he-vs-en gate).

Both merges were clean (no conflicts; `ActivityTaskManagerService.java` and `ci.yml`
auto-merged).

Scenes, each in en-US and he-IL, through the production dialog
(`compat/credentials/account_chooser.inc` via `IntentChooser.nativeChoose`) with the rows
Gesher's `IntentChooser` builds:

- `share-send`: requester `com.example.sender`, title `Share via` (an app's
  `createChooser(ACTION_SEND text/plain, "Share via")`), rows `Messages (com.example.messages)`,
  `Notes (com.example.notes)`, then `WindowsShare.label()` text
  (`intent_chooser_windows_share` in the PC's language), as `IntentChooser` appends it after
  the Android rows.
- `calendar-insert`: requester `com.gesher.calendarinsert`, title `Add to calendar`, one row
  `Windows calendar app (com.gesher.urihandlers)` (the probe's `ChooserActivity`, with
  `EXTRA_AUTO_LAUNCH_SINGLE_CHOICE` false; the label is `WindowsUriHandlers.Handler.CALENDAR`'s
  and is not translated).

"before" = upstream main's dialog code with the same rows; "after" = this branch.

## Not verified

- The rows are supplied by a harness driver, not resolved by a running Gesher with real
  packages; the dialog code and row texts are production, the package resolution is not
  exercised here (it is covered by the feature branches' own contracts).
- Shots come from a windows-2022 runner, not the owner's Windows 11 machine.
- The release images were judged only by numbers (rtl-check, ink report, window styles);
  nobody in this session viewed them.
