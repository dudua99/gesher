# Fix: the account/intent chooser is not laid out right-to-left in Hebrew

Read RULES.md first (including "Code style" and "UI"). This is a bug fix on current `main`, on a new
branch `fix/chooser-rtl-layout`; the test commit comes first and must fail on main.

## The bug (observed in real Windows runs, 2026-12-15)
The shared native chooser dialog (`compat/credentials/account_chooser.inc`, used by the account
chooser and by the intent chooser) in Hebrew shows Hebrew text, but its layout is left-to-right.
Evidence from fork run 49563628206 (`windows-share-shots.yml` on branch `ci/windows-share-shots`,
job log; the capture tool `tests/windows-share-shots/capture_chooser.c` logs each window):
```
he-after-two | dialog id=0 x=-8..568 layout-rtl=no rtl-reading=yes right=no text=<Hebrew title>
he-after-two | control id=1 x=245..385 layout-rtl=no ...   (Select: x=140 dialog units on main in both languages)
```
The Hebrew dialog's buttons sit where the English ones do, the caption controls stay on the right,
and a numeric layout comparison finds every Hebrew shot closer to the English shot than to its
mirror (same=0.84..0.98, mirrored=2.9..4.3).

## Root cause (history)
Issue gesher-runtime/gesher#520 (closed 2026-11-26) asked that "for Hebrew and other RTL locales,
dialog layouts should follow RTL conventions and native window caption controls should appear on
the left". Commit `1e6a26f04` ("Mirror Gesher permission layouts and native chrome for RTL",
palmoni5, 2026-11-26) did that for `permission_dialog.inc`, `background_permission_dialog.inc`,
`exact_alarm_dialog.inc` and the window frame (`compat/windows/nonclient_rtl.h`,
`GesherDesktopRtl()` in `compat/locale/ui_locale.h`), with tests in
`tests/native/permission_dialog_test.c`. The chooser was not included: on main it sets only
`WS_EX_RTLREADING` and `SS_RIGHT` text, never `GesherSetNonclientRtl`, and its buttons keep their
left-to-right positions. `git log -S LAYOUTRTL -- compat/credentials/account_chooser.inc` is
empty: the chooser was never mirrored (not a regression).

## The fix
Apply the SAME pattern `1e6a26f04` established (read that commit and today's
`permission_dialog.inc`): `rtl_layout = rtl || GesherDesktopRtl()`, `GesherSetNonclientRtl`,
mirrored horizontal positions of the buttons (Add / Select / Cancel), and the list rows drawn
right-aligned with RTL reading in Hebrew (check how the list is drawn today). The package name
stays LTR text (as today), placed as the permission dialog places it in RTL. No restyling, no new
strings, nothing else. Overlap: shishko's open PR #803 restyles the permission dialogs and
`host_dialog_theme.h` but not `account_chooser.inc`; and PR #796 (merged) touched the chooser's
owner lookup. Check `git ls-remote upstream` and recent main again before writing code.

## Tests
Extend `tests/native/account_chooser_test.c` (and its runner
`tests/windows/run-account-chooser-native.ps1`, which already takes `-Locales he-IL`) the way
`1e6a26f04` extended `permission_dialog_test.c`: in Hebrew the frame has right-to-left non-client
layout and the buttons' order is mirrored; in English nothing changes. Commit the test first; push
a test-only branch `ci/chooser-rtl-test-only` (tests without the fix) so CI shows it failing.
MSVC `/W4 /WX` and llvm-mingw `-Werror` for everything you touch.

## Screenshots for the owner (required; no PR without approval)
Reuse the capture harness from `ci/windows-share-shots` (`windows-share-shots.yml`,
`tests/windows-share-shots/take-shots.ps1`, `capture_chooser.c`, the RTL check): add a fork-only
workflow `.github/workflows/chooser-rtl-shots.yml` on a branch `ci/chooser-rtl-shots` that captures
the account chooser and the intent chooser (two rows) in English and Hebrew, BEFORE (main) and
AFTER (your branch), publishes them to draft release `chooser-rtl-shots` (`--clobber`), gated on
the numeric RTL check passing for every AFTER Hebrew shot (BEFORE Hebrew shots are expected to fail
it; report their numbers, do not gate on them). Never open or view the PNGs.

## CI and deliverables
Dispatch `ci.yml` on `fix/chooser-rtl-layout` and on `ci/chooser-rtl-test-only`, and the shots
workflow; watch to completion (known flakes you may rerun once: DNS 10013 in the network track,
a WebView2 AuthenticationException). Notes branch `notes/chooser-rtl-pr` with `PR_BODY.md`
(contract: #520's requirement quoted; before/after with the capture log lines and RTL numbers;
the history above; validation with run ids; Not verified) and `HUMAN_TEST.md`. No PR. Never end
your turn while a run you started is running.
