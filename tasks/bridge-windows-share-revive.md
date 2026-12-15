# Revive the Windows Share bridge (Android SEND → Windows Share) on current main

Read RULES.md first (including "Code style: modern and readable" and "UI"). The owner approved
reviving this bridge on 2026-12-15. Overlap check first (open PRs and recent `main` commits
touching `IntentChooser`, the chooser dialog, `DataTransferManager`, "share"); stop and report if
someone did it. Note shishko's open PR #803 (`compat/windows/host_dialog_theme.h`, a shared theme
for native dialogs): it does not touch the chooser today; do not restyle the chooser, add the row
in the chooser's current style, and say in PR_BODY how it would follow #803 if that lands first.

## The old work (reference, do not merge it)
- Branch `archive/windows-share-2026-11` (`48a107b9`, three commits on main `95fab797` of
  2026-11-24): `47e2f996` tests, `0939350f` natives over the DataTransfer ABI, `48a107b9` chooser
  integration. 22 files, about 2,600 lines: `WindowsShare.java`, `WindowsShareFiles.java`,
  `compat/devices/share_{abi.h,jni.cc,win.cc,win.h}`, `docs/windows-share.md`,
  `tests/share/*`, `tests/windows-share/WindowsShareFilesTest.java`, `tools/test_windows_share.py`,
  changes to `IntentChooser`, `ActivityManagerService`, `ActivityTaskManagerService`,
  `ChooserContractTest`, `ci.yml`.
- Its notes: `archive/windows-share-notes-2026-11` (`PR_BODY.md`, `HUMAN_TEST.md`). Read the
  contract section: it is still the design (DataPackage mapping, no chosen-component callback,
  `RESULT_CANCELED` once, URI grant check before any read, `ShowShareUIForWindow` owned by the
  app's window, cleanup on ShareCompleted/ShareCanceled/Destroyed or 30 minutes).
- `main` has moved about 1,070 commits since, and the branch conflicts. The chooser was reworked
  (read `docs/intent-chooser.md` on main: a system-server-owned native dialog, pause coverage,
  reservations, generations, the busy lifetime). The intent chooser shares its native dialog with
  the account chooser (`compat/credentials/account_chooser.inc`, `tests/native/account_chooser_test.c`,
  `tests/windows/run-account-chooser-native.ps1`).

## The work
Re-apply the feature onto current `main` as new commits on a new branch `feat/windows-share`
(test commit first, then natives, then chooser integration), fitting today's chooser, starter,
grant and lifetime code rather than the old one. Re-verify every AOSP and Windows claim against
current sources and re-quote them. Keep the old truthfulness rules: offered only when Windows
can carry the content unchanged; no fabricated component, callback or success. Hebrew: the row's
text goes through the message catalog (`tools/i18n/messages.json` and its generators) in English
and Hebrew like the chooser's existing strings, and must render right-to-left in the Hebrew
dialog.

## Screenshots for the owner's approval (required before any PR; real software only)
The owner approves UI only from screenshots of the real code on Windows. Add a fork-only workflow
`.github/workflows/windows-share-shots.yml` (on `push` to a branch `ci/windows-share-shots` and
`workflow_dispatch`, `windows-2022`) that builds the production chooser dialog natively (the way
`run-account-chooser-native.ps1` drives it) and captures it with `PrintWindow` in English and in
Hebrew, both **before** (current `main`) and **after** (your branch): a SEND chooser with two
Android rows plus the Windows Share row, and a SEND chooser whose only row is Windows Share.
Publish the PNGs as draft release `windows-share-shots` (`gh release upload --clobber`). Gate the
publish on a numeric right-to-left check of each Hebrew shot against its English shot (reduce both
to layout blocks, the Hebrew one must be closer to the mirrored English; see
`tools/control-center-runner/check_rtl_shots.py` on branch `ci/control-center-781-runner`). Never
open or view the images yourself; report counts and the check output.

## Tests
- Java host contracts (`ChooserContractTest`, `WindowsShareFilesTest`, the python driver) and the
  Windows host tests for the natives, wired into `ci.yml` the way current main wires its siblings.
  Commit the tests first; they must fail on main.
- MSVC `/std:c++17 /W4 /WX` and llvm-mingw `-Werror` for every native you touch.

## Windows CI
You cannot run Windows binaries here. After pushing, try `gh workflow run ci.yml -R dudua99/gesher
--ref feat/windows-share` and push `ci/windows-share-shots`; watch with `gh run list/view`. If `gh`
refuses, say so and the owner's session dispatches them. Never end your turn while a run you
started is still running.

## Deliverables
Branch `feat/windows-share`; `notes/windows-share-pr` with `PR_BODY.md` (rewritten for today's
main: contract with links, before/after as the app observes it, the screenshots' release and run,
validation with real output and failing-before shown, Not verified, the reverse direction Windows
→ Android still not done) and `HUMAN_TEST.md`. Final message: SHAs, decisions, test output, the
screenshot run and the RTL check output.
