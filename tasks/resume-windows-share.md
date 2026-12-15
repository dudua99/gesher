# RESUME: Windows Share bridge (the first session stopped mid-way)

Read RULES.md and `tasks/bridge-windows-share-revive.md` first; this file only adds where the work
stands. A previous session did most of the work and stopped (usage limit) before reacting to CI.
Continue on the same branches; do not restart, do not force-push.

## State on 2026-12-15 14:30 UTC
- `feat/windows-share` head `562df77d` on main `9f885314`: `17c448f7` refactor(chooser),
  `895ec2c1` tests, `a35962cb` natives, `8b32f92a` chooser integration, `562df77d` test fix.
- `ci/windows-share-shots` at `a39cc3d7` (workflow `windows-share-shots.yml`).
- Notes: `notes/windows-share-pr` at `cfe7a898`.

### Failure 1: the natives do not compile with llvm-mingw (ci run 49546549551, job `build`)
```
compat/devices/share_win.h:38:61: error: unknown type name 'IUnknown'
compat/devices/share_win.h:52:64: error: unknown type name 'IUnknown'
compat/devices/share_win.cc:552:3: error: cannot use 'try' with exceptions disabled
```
(target `framework_runtime`, files `share_jni.cc` and `share_win.cc`). Make the header
self-contained (include what declares `IUnknown`, the way sibling `compat/devices/*_win.h`
headers do), and remove the `try`: production natives build with exceptions off, so report
failures by HRESULT as the rest of `compat/devices` does. RULES requires building every native
you touch with llvm-mingw `-Werror` AND MSVC `/std:c++17 /W4 /WX` before pushing: do it now and
show the commands and output. The tests (`test` jobs) failed only because `build` failed.

### Failure 2: the screenshots fail the right-to-left check (runs 49544383488, 49544114547)
```
shots: 6 PNG (3 Hebrew)
LTR! he-after-only.png   same=0.97 mirrored=2.92
LTR! he-after-two.png    same=0.98 mirrored=4.25
LTR! he-before-two.png   same=0.84 mirrored=3.35
```
The Hebrew shots are almost identical to the English ones (distance < 1), including the BEFORE
shot of today's chooser. So the shot script most likely never switched the dialog to Hebrew
(text and layout), rather than the chooser being mirrored wrongly. Find how the existing native
tests get a Hebrew, right-to-left chooser (`tests/windows/run-account-chooser-native.ps1`,
`tests/native/account_chooser_test.c`, the message catalog's locale selection, `GESHER_LOCALES`)
and do the same in the shot script. Then check from the script's own log that the Hebrew dialog
has Hebrew strings and `WS_EX_LAYOUTRTL` (print them: GetWindowTextW / GetWindowLongPtrW of the
dialog and its rows), before taking the shots. If the BEFORE Hebrew chooser of main is really
left-to-right after the locale is right, that is a separate main bug: stop and report it with the
evidence; do not fix it inside this feature.
Never open or view the PNGs; report counts and the check output only. The publish step stays gated
on the check.

## Then
- Push fixes as new commits; dispatch `ci.yml` on `feat/windows-share` and push/dispatch
  `ci/windows-share-shots` (keep it in step with the feature branch: merge or cherry-pick, no
  force-push). Watch to completion. Known flakes you may rerun once (`gh run rerun <id>
  --failed`): DNS error 10013 in the network track, a WebView2 AuthenticationException.
  Anything else is real.
- Done means: ci green on the feature head; the shots run green with all Hebrew shots
  right-to-left and the release `windows-share-shots` holding the PNGs from that run (check the
  release assets' upload times against the run). Update `notes/windows-share-pr` (validation with
  run ids and output, Not verified). No PR: the owner approves the screenshots first.
- Never end your turn while a run you started is running.
