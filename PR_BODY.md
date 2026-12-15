# fix(chooser): mirror the account and intent chooser layout for right-to-left locales

## Contract

Issue #520 (closed 2026-11-26) asked that "for Hebrew and other RTL locales, dialog
layouts should follow RTL conventions and native window caption controls should appear
on the left". Commit 1e6a26f04 ("Mirror Gesher permission layouts and native chrome for
RTL") did this for `permission_dialog.inc`, `background_permission_dialog.inc`,
`exact_alarm_dialog.inc`, the host prompt and the app window frame. The shared native
chooser in `compat/credentials/account_chooser.inc` was left out. Applications reach it
through `AccountManager.newChooseAccountIntent` (account chooser) and
`Intent.createChooser` / `ACTION_CHOOSER` (intent chooser):

- https://developer.android.com/reference/android/accounts/AccountManager#newChooseAccountIntent(android.accounts.Account,%20java.util.List%3Candroid.accounts.Account%3E,%20java.lang.String[],%20java.lang.String,%20java.lang.String,%20java.lang.String[],%20android.os.Bundle)
- https://developer.android.com/reference/android/content/Intent#createChooser(android.content.Intent,%20java.lang.CharSequence)

On Android these screens follow the layout direction of the locale. Nothing an
application can observe changes in this PR: the same rows, the same result codes
(selected row index, -1 cancel, -2 add account, -3 no dialog), and the same default
button (Cancel). Only the host dialog's layout changes.

## History

`git log -S LAYOUTRTL -- compat/credentials/account_chooser.inc` is empty, and on `main`
the chooser sets only `WS_EX_RTLREADING` and `SS_RIGHT`, never `GesherSetNonclientRtl`.
The chooser was never mirrored, so this is not a regression. #796 (merged) changed the
chooser's owner lookup only, and that change is already on `main`. #803 restyles the
permission dialogs and `host_dialog_theme.h` but its head does not touch
`account_chooser.inc`. No other pull request head from #700 on changes the chooser
compared with `main`.

## Before and after (what the user sees)

The fork workflow `chooser-rtl-shots` builds the chooser natives of upstream `main`
(before, ebba5f955) and of this branch (after). It opens both choosers in en-US and
he-IL in a HotSpot JVM on `windows-2022` and logs each control
(`capture_chooser.c`). Run: https://github.com/dudua99/gesher/actions/runs/49571703000.
The screenshots are in the draft release `chooser-rtl-shots` of dudua99/gesher.

Before, Hebrew (unchanged from English):
```
he-before-account | control id=1 x=245..385 ...      (Select)
he-before-account | control id=2 x=399..532 ...      (Cancel)
he-before-account | control id=1002 x=28..228 ...    (Add account)
he-before-account | control id=1001 x=28..532 layout-rtl=no rtl-reading=yes right=no   (list)
he-before-account | caption buttons: right x=520..569 of width 576
```
After, Hebrew:
```
he-after-account | control id=1 x=175..315 ...       (Select)
he-after-account | control id=2 x=28..161 ...        (Cancel)
he-after-account | control id=1002 x=333..532 ...    (Add account)
he-after-account | control id=1001 x=28..532 layout-rtl=no rtl-reading=yes right=yes   (list)
he-after-account | caption buttons: left x=7..56 of width 576
```
English is the same before and after (Select 245..385, Cancel 399..532, Add account
28..228, caption buttons on the right). The intent chooser log lines are the same
without Add account.

Numeric RTL check (`check_rtl_shots.py`: each Hebrew shot compared with the English
shot as is and mirrored; lower is closer), on screen copies:

| shot | same | mirrored | result |
|---|---|---|---|
| he-before-account | 1.74 | 5.47 | LTR |
| he-before-intent | 0.84 | 4.55 | LTR |
| he-after-account | 4.72 | 2.70 | RTL |
| he-after-intent | 3.44 | 2.08 | RTL |

The ink report of the after screen copies shows the same thing: in Hebrew the caption's
close button is drawn at x=10..19 and the title at the right, list rows end at the
right border (x=292..531), the brand and prompt are on the right, Cancel is at the far
left, and the package line stays on the left.

## Changes

- `compat/credentials/account_chooser.inc`: `rtl_layout = rtl || GesherDesktopRtl()`.
  When it is set, `GesherSetNonclientRtl` mirrors the caption, and Add account, Select
  and Cancel move to mirrored positions through `AccountChooserX`. That function keeps
  each button's size and swaps its side within the 320-unit dialog, which gives the same
  arithmetic as 1e6a26f04's literals. In Hebrew the list gets `WS_EX_RIGHT`, so rows are
  right-aligned (it already had `WS_EX_RTLREADING`). The package line stays an LTR,
  left-aligned line, as in the permission dialog. No new strings and no restyling.
  Tab order is unchanged.
- `tests/native/account_chooser_test.c`: in Hebrew, Cancel is left of Select (and Select
  left of Add account), the list has `WS_EX_RIGHT`, the caption buttons are on the left,
  and the dialog has no `WS_EX_LAYOUTRTL` (client coordinates stay unmirrored). English
  keeps today's order. The runner already runs every mode in en-US and he-IL
  (`run-microg-security.ps1`).
- `compat/credentials/credentials.cmake`: the fixture links `dwmapi`.
- `.github/workflows/ci.yml` (windows-host-contracts): also compiles the fixture with
  `cl /std:c11 /W4 /WX`.

### How the caption is checked, and two findings about DWMWA_NONCLIENT_RTL_LAYOUT

Probes on `windows-2022` (fork branch `ci/chooser-rtl-probe`, runs 49568220139,
49568569439 and 49568991573) showed:

1. The dialog's own `WM_NCHITTEST`, sent by a program, still answers `HTCLOSE` on the
   right after `DWMWA_NONCLIENT_RTL_LAYOUT` is set, although DWM draws the buttons on the
   left (`DWMWA_CAPTION_BUTTON_BOUNDS` 7..56 instead of 520..569). A real `SendInput`
   click on the drawn Close button at the left does reach `WM_NCLBUTTONDOWN` with
   `HTCLOSE` (20) and closes the dialog. So the fixture reads
   `DWMWA_CAPTION_BUTTON_BOUNDS`. Another process can read it for a dialog on a private,
   never-shown desktop (checked).
2. `PrintWindow(PW_RENDERFULLCONTENT)` returns the whole client area mirrored for a
   window with this attribute, while the screen shows it correctly. The PrintWindow
   captures of the fixed Hebrew chooser therefore look like the English layout
   (same=1.50, mirrored=4.72). The shots workflow publishes and gates on screen copies
   and logs the PrintWindow numbers for the record. This also affects anyone who takes
   PrintWindow screenshots of the permission dialogs from 1e6a26f04. It is not a
   production defect.

## Validation

- Test first: `ci/chooser-rtl-test-only` (the test commits without the fix, head
  40f696e48), ci run https://github.com/dudua99/gesher/actions/runs/49574481796, which
  fails as expected. On windows-2022 and windows-2025, in both the test-compilation and
  test-contracts tracks, the en-US runner passes all 16 modes
  (`AccountChooserNative all 16 account/intent modes passed`). The he-IL runner stops at
  the first dialog mode with `account chooser fixture failed at line 157` (the
  caption-side check, the first new check), then
  `FAIL  Native account chooser regression failed: he-IL`. windows-host-contracts passes
  there, including the new MSVC compile of the fixture.
- This branch (head 0431df715): ci run
  https://github.com/dudua99/gesher/actions/runs/49574488282, success. Both locales print
  `AccountChooserNative all 16 account/intent modes passed`, then
  `PASS  native account chooser Hebrew/English private-desktop JNI and role integration`.
- Earlier runs of the first test version (49565887681, 49565998854, and 49569323493,
  49569328679) were cancelled or superseded. The first caption check used
  `WM_NCHITTEST`, which does not follow the DWM attribute (see above). Adding the MSVC
  compile also exposed C4701 in the fixture's existing cleanup path: MSVC cannot see that
  `length` is set whenever `buffer` is. Commit 0431df715 initializes it.
- Shots: run 49571703000, success. The after Hebrew shots pass the RTL check (table
  above).
- MSVC: `cl /std:c11 /W4 /WX` compiles `account_crypto.c`, including the changed
  chooser, cleanly in the shots run. This is report-only because production builds it
  with llvm-mingw. `_CRT_SECURE_NO_WARNINGS` silences an existing `wcscpy` deprecation
  in `device_admin_dialog.inc`, which this PR does not touch. The fixture compiles with
  `cl /std:c11 /W4 /WX` in windows-host-contracts.
- llvm-mingw 20261006 `-Wall -Wextra -Werror`: `account_crypto.c` (production and the
  shots ABI header), `account_chooser_test.c`, and `capture_chooser.c` with
  `-Wshadow -Wconversion`.

## Not verified

- A Windows display language set to Hebrew (shell language Hebrew). The runners use an
  English shell, where `WS_EX_RIGHT` and `WS_EX_RTLREADING` already took effect as shown.
- An untranslated RTL desktop locale (for example `ar-SA`) driving `rtl_layout` with
  English text. It uses the same `GesherDesktopRtl()` as the permission dialogs, but no
  chooser test covers it.
- High contrast and dark mode in the mirrored layout. The theme code is unchanged.
- The physical test PC (Windows 11 build 26300): see HUMAN_TEST.md.
- Owner review of the screenshots (required before this PR is opened).
- Issue #520's text was not re-read in this session (no API access to the upstream
  repository). The quote comes from the task notes.
