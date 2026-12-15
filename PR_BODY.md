# Offer Windows Share for SEND choosers (Android → Windows)

Branch `feat/windows-share` (dudua99/gesher), based on gesher-runtime/gesher `main`
`9f8853145`. Commits, oldest first:

| Commit | |
| --- | --- |
| `17c448f76` refactor(chooser) | names the chooser's pause wait (`awaitCoveredPause`) and caller lookup (`callerInfo`); no behavior change |
| `895ec2c17` test(share) | `ChooserContractTest.windowsShare`, `WindowsShareFilesTest`, `share_windows_test.cc`, probe, `ci.yml` wiring |
| `a35962cb7` feat(devices) | `share_win.cc`/`share_abi.h`/`share_jni.cc` over the DataTransfer ABI |
| `8b32f92a2` feat(chooser) | chooser row, grant check, copies, Share UI, catalog text, docs |
| `562df77d8` test(share) | host test: Windows' own format names, long-path comparison (fix found by CI) |
| `4714449c5` fix(devices) | natives build with llvm-mingw: `objbase.h` for `IUnknown`, no `try` under `-fno-exceptions` (found by CI `build`) |
| `2475fe96f` test(share) | `ChooserContractTest.windowsShare` runs under Android's MIME map, as production does (found by CI `test-contracts`) |

This revives the November work (`archive/windows-share-2026-11`) on today's chooser:
the system-server-owned native dialog, pause coverage, reservations and busy lifetime
(`docs/intent-chooser.md`), `gesher_jni.h` (#816) and `GesherDialogOwner`.

## Change as the app observes it

Before: an app's `ACTION_SEND`/`ACTION_SEND_MULTIPLE` chooser lists only installed
Android activities. A SEND that no Android activity accepts fails with
`START_INTENT_NOT_RESOLVED`.

After: when Windows can carry the content unchanged, the chooser lists
**"Windows Share (Windows apps and devices)"** (Hebrew: "שיתוף ב־Windows (יישומים
ומכשירים של Windows)") after the Android rows. Choosing it opens Windows' own Share UI
over the app's window with the app's content. The app sees: no activity launched, no
chosen-component or chooser-result callback, and — if it asked for a result —
`RESULT_CANCELED` once, as after any non-target action of Android's chooser. A SEND
chooser whose only choice is Windows Share opens it directly (unless
`EXTRA_AUTO_LAUNCH_SINGLE_CHOICE=false`, which shows the one-row chooser).

| Android | Windows `DataPackage` |
| --- | --- |
| `EXTRA_SUBJECT` (else target `EXTRA_TITLE`, chooser `EXTRA_TITLE`, sender label) | `Properties.Title` (mandatory in Windows) |
| `EXTRA_TEXT` | `SetText` |
| `EXTRA_HTML_TEXT` | `SetHtmlFormat(HtmlFormatHelper.CreateHtmlFormat(…))` |
| `EXTRA_STREAM` (`content://`, ≤ 64, ≤ 2 GiB) | read-only `StorageFile` copies made through the provider, named from `DISPLAY_NAME` |

Not offered (no reduced or altered share): non-`content://` streams, several texts/HTML
strings in `SEND_MULTIPLE`, no content, an explicit component/package/selector, an
unavailable host (`DataTransferManager` unsupported, no visible window station, no natives).

## Contract (re-verified against current sources)

- **Callback.** [`Intent.EXTRA_CHOSEN_COMPONENT_INTENT_SENDER`](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/content/Intent.java)
  (android-16.0.0_r4): "An IntentSender that will be notified if a user successfully
  chooses a target component … In some situations this callback may never come".
  [IntentResolver `ChooserActivity.maybeSendShareResult`](https://github.com/msft-mirror-aosp/platform.packages.modules.IntentResolver/blob/android-16.0.0_r2/java/src/com/android/intentresolver/ChooserActivity.java)
  (the mirror has no `_r4` tag for this mainline module; `_r1`/`_r2` are commit
  `074ffbce`, branch `android16-release`):
  `final ComponentName target = cti.getResolvedComponentName(); if (target != null) { … mShareResultSender.onComponentSelected(…) }`.
  Windows targets are not components: nothing is sent and no `ComponentName` is made up.
- **Result.** `Intent.ACTION_SEND`: "Output: nothing." Nothing is launched or forwarded;
  the existing `finishIntentChoice` path delivers `RESULT_CANCELED` once.
- **URI access.** `Intent.migrateExtraStreamToClipData` (r4):
  `if (stream != null && isMissingGrantFlag(FLAG_GRANT_READ_URI_PERMISSION)) { … if (android.security.Flags.implicitUriGrantsRestrictedForSendAction()) { … "Skipping implicit URI grants" … } else { addFlags(FLAG_GRANT_READ_URI_PERMISSION);`.
  **New since November:** the implicit grant depends on a platform flag. The Windows
  row therefore holds the target exactly as an Android row would launch it
  (`IntentChooser.prepare`, the framework's own migration) and reads streams only if that
  intent carries `FLAG_GRANT_READ_URI_PERMISSION` **and** each URI passes
  `UriGrants.checkGrantUriPermission_ignoreNonSystem(creatorUid, null, uri, READ, 0)`.
  Otherwise nothing is read, Windows receives nothing, the chooser ends canceled (logged).
- **Windows mechanism.** winrt-api `DataTransferManager.ShowShareUI`: "This API is for
  Universal Windows Platform (UWP) apps. The alternative API to use for a desktop app is
  described in Display WinRT UI objects that depend on CoreWindow". sdk-api
  `IDataTransferManagerInterop::ShowShareUIForWindow`: "This method is equivalent to the
  DataTransferManager.ShowShareUI method, except that you specify a window"; `GetForWindow`
  likewise for `GetForCurrentView`. winrt-api `DataPackagePropertySet.Title`: "Setting
  this property is mandatory. Without it, any share operations involving the DataPackage
  will fail." The Share UI is shown for a transparent anchor owned by the app's window
  (`GesherDialogOwner`, the lookup every system-server dialog uses).
- **End of a share.** winrt-api `DataPackage.ShareCompleted`: "Selecting "Copy link" is
  not considered a *share* and thus does not fire this event, nor `ShareCanceled`."
  Copies are removed on `ShareCompleted`/`ShareCanceled`/`Destroyed`, or after 30 minutes.
- **Text.** The row comes from `tools/i18n/messages.json` (`intent_chooser_windows_share`,
  English and Hebrew, generated into `UiMessages`/`ui_messages.h`), chosen by
  `SystemLocale` — the same preference order as the dialog's `GesherUiCurrentLanguage`.

**Scope.** The user performs the requested operation (share this content) through the
PC's real equivalent; nothing is reported that did not happen. No new
application-visible default, no synthetic content, no package-specific behavior.
Fixtures (UI boundary, provider reads, screenshot driver) live in tests only.

### Points for the maintainer

1. **Callback-bearing choosers.** Windows Share is offered even when the chooser carries
   `EXTRA_CHOSEN_COMPONENT_INTENT_SENDER`/`EXTRA_CHOOSER_RESULT_INTENT_SENDER` (as
   IntentResolver offers copy/edit), and sends nothing. The system document picker on
   main uses the stricter rule (not listed with a callback). Please confirm or ask me to
   align with the picker.
2. No `ChooserResult(CHOOSER_RESULT_UNKNOWN, …)` is sent for a Windows share; AOSP
   reports `UNKNOWN` only for app-defined custom actions.
3. Existing gap, unchanged: `IntentChooser` reads only `EXTRA_CHOSEN_COMPONENT_INTENT_SENDER`,
   while `Intent.createChooser(target, title, sender)` puts `sender` in
   `EXTRA_CHOOSER_RESULT_INTENT_SENDER` (r4: `intent.putExtra(EXTRA_CHOOSER_RESULT_INTENT_SENDER, sender);`).
4. **Hebrew dialog layout: a bug on main, not in this PR (blocks the screenshot release).**
   The chooser dialog (`account_chooser.inc`) sets only `WS_EX_RTLREADING`
   (`dialog->dwExtendedStyle = GesherUiRtl(state.language) ? WS_EX_RTLREADING : 0;`) and
   places its buttons at fixed left-to-right dialog units, so the Hebrew chooser of
   unmodified main has Hebrew text in a left-to-right layout. Other native dialogs mirror
   (`compat/shell/portable_password_dialog.h`: `WS_EX_LAYOUTRTL`). Logged evidence in
   "Screenshots" below. Fixing it changes main's chooser for every caller and is kept out
   of this feature; it needs its own issue/PR (or #803's theme) and the owner's decision.

### Relation to #803 (`compat/windows/host_dialog_theme.h`)

This PR does not touch the chooser's style: the row is one more list item drawn by the
existing dialog. If #803 lands first and the chooser adopts its shared theme (including
its RTL layout reconciliation), the Windows Share row follows automatically — no change in
this PR's code; only the screenshots would be retaken. If this lands first, #803 needs no
change for it either.

## Screenshots for approval

Fork-only workflow `.github/workflows/windows-share-shots.yml` on branch
`ci/windows-share-shots` (head `8ac2693a6`, which merges the feature head `2475fe96f`), run
https://github.com/dudua99/gesher/actions/runs/49577839053 (windows-2022; runs 49563628206
at `dc023e799`, 49544383488 and 49544114547 gave the same result): builds the
production chooser dialog (`account_crypto.c` + `account_chooser.inc`) and opens it from a
test-only HotSpot driver, captures with `PrintWindow`, before = upstream main, after =
this branch.

| Shot | Rows |
| --- | --- |
| en/he-before-two | Messages, Notes |
| en/he-before-only | no dialog (`START_INTENT_NOT_RESOLVED` on main) |
| en/he-after-two | Messages, Notes, Windows Share |
| en/he-after-only | Windows Share |

6 PNGs captured (none viewed by the author); the right-to-left gate **failed for all three
Hebrew shots, including the unmodified main dialog**, so the draft release
`windows-share-shots` was **not published**:

```
shots: 6 PNG (3 Hebrew)
LTR! he-after-only.png            same=  0.97 mirrored=  2.92
LTR! he-after-two.png             same=  0.98 mirrored=  4.25
LTR! he-before-two.png            same=  0.84 mirrored=  3.35
3 Hebrew screens not right-to-left
```

The locale does reach the dialog. `capture_chooser.exe` logs every window's
`GetWindowTextW` and `GetWindowLongPtrW(GWL_EXSTYLE)` before the shot (run 49563628206, same in 49577839053):

```
en-before-two | dialog id=0 x=-8..568 layout-rtl=no rtl-reading=no right=no text=Gesher \u2014 choose an app
en-before-two | control id=1 x=245..385 layout-rtl=no rtl-reading=no right=no text=Select
en-before-two | control id=2 x=399..532 layout-rtl=no rtl-reading=no right=no text=Cancel
he-before-two | dialog id=0 x=-8..568 layout-rtl=no rtl-reading=yes right=no text=\u05d2\u05e9\u05e8 \u2014 \u05d1\u05d7\u05d9\u05e8\u05ea \u05d9\u05d9\u05e9\u05d5\u05dd
he-before-two | control id=1001 x=28..532 layout-rtl=no rtl-reading=yes right=no text=
he-before-two | control id=1 x=245..385 layout-rtl=no rtl-reading=no right=no text=\u05d1\u05d7\u05d9\u05e8\u05d4
he-before-two | control id=2 x=399..532 layout-rtl=no rtl-reading=no right=no text=\u05d1\u05d9\u05d8\u05d5\u05dc
he-after-two  | row 2: \u05e9\u05d9\u05ea\u05d5\u05e3 \u05d1\u05beWindows (\u05d9\u05d9\u05e9\u05d5\u05de\u05d9\u05dd \u05d5\u05de\u05db\u05e9\u05d9\u05e8\u05d9\u05dd \u05e9\u05dc Windows)
```

Hebrew title ("גשר — בחירת יישום"), buttons ("בחירה", "ביטול") and the Windows Share row
come from the catalog, but no window has `WS_EX_LAYOUTRTL` and the buttons sit at the same
x in both languages: main's chooser layout is left-to-right in Hebrew (point 4). The
Windows Share row adds nothing new to that. Owner decision needed before any PR.

## Validation

| Check | Real code | Fixtures | Result |
| --- | --- | --- | --- |
| `tools/test_windows_share.py` (`WindowsShareFilesTest`) | production `WindowsShareFiles` on real files | stream sources | **38 checks passed** (Linux JDK 21, and `WindowsShareFilesTest all passed: 38 checks` in CI on windows-2022/2025). Before: `error: file not found: …/WindowsShareFiles.java` |
| `share_windows_test.cc` (CI `windows-host-contracts`, MSVC `/W4 /WX`) | `StorageFile` resolution, production `DataRequested` handler on a real `DataPackage`, failure text, sessions ending before UI | `DataRequestedEventArgs`/`DataRequest` | CI run [49546549551](https://github.com/dudua99/gesher/actions/runs/49546549551): **`share_windows_test: 21 checks, 0 failed`** on windows-2022 and windows-2025 (Share UI available: no / yes, informational). The first run (49543600262) failed 2 checks: a format-name literal and GetTempPathW's 8.3 path in the test; fixed in `562df77d8`. Before: `fatal error: 'share_abi.h' file not found` |
| `ChooserContractTest.windowsShare` | production ATM, IntentChooser, UriGrants, lifecycle, PendingIntent | `WindowsShare.Backend`, `WindowsShare.Streams` | First executed in CI run 49563816099 (`test-contracts`, both images): **failed** `AssertionError: The stream did not reach Windows once, as its bytes under its display name and type`. Cause: the harness had libcore's minimal MIME map (`MimeMap.java:89` r4: `.addMimeMapping("text/plain", Arrays.asList("text", "txt"))`, so `note.text`), while production installs `DefaultMimeMapFactory` (`Main.installMimeMap`); on a JDK 21 with `android-all` 16: `libcore minimal: text/plain -> text`, `DefaultMimeMapFactory: text/plain -> txt`. Fixed in the test (`2475fe96f`). CI run [49577817032](https://github.com/dudua99/gesher/actions/runs/49577817032): **`PASS  services: chooser and intent sharing contracts (ACTION_CHOOSER)`**, `0 test(s) failed` on windows-2022 and windows-2025. Before (main): the test does not exist |
| Java production | `javac` of all `app/java` against `android-all` 16 | — | 381 errors on main and on the branch, **identical sets** (pre-existing Robolectric API mismatches); a planted error in the new code is reported |
| natives | llvm-mingw 20261006 x86_64, production flags (`-fno-exceptions -DWIN32_LEAN_AND_MEAN …`) + `-Wall -Wextra -Werror` | — | The first claim here was wrong: CI run 49546549551 (`build`) failed with `share_win.h:38:61: error: unknown type name 'IUnknown'` and `share_win.cc:552:3: error: cannot use 'try' with exceptions disabled`. Fixed in `4714449c5` (include `objbase.h`; no `try`). Now `share_win.cc`, a TU of only `share_win.h`, `winrt.cc`, `share_windows_test.cc` and `share_probe.cc` (`-municode`) build with rc=0. `share_jni.cc` (needs AOSP headers) is checked by CI only: CI run 49577817032 `build` **succeeded** (all of `framework_runtime` with llvm-mingw). MSVC `/W4 /WX` of `share_win.cc`, test and probe: `windows-host-contracts` succeeded on both images in runs 49563816099 and 49577817032 (`share_windows_test: 21 checks, 0 failed`; `WindowsShareFilesTest all passed: 38 checks`) |
| i18n | `tools/i18n/generate.py --check`, `tools/i18n/check.py` | — | passed |

## Not verified

1. `ShowShareUIForWindow` for unpackaged Gesher with a cross-process owner window
   (HUMAN_TEST part 1). If it fails, the choice is logged and the chooser ends canceled.
2. `ChooserContractTest.windowsShare` on a Linux host run (`tools/test_intent_chooser.py`); it runs on Windows in CI (above).
3. A real Android app through the full Gesher build (HUMAN_TEST part 2).
4. Screenshot approval: blocked by the RTL gate, which main's own Hebrew chooser fails (point 4).
5. The full `ci.yml` run on `2475fe96f`: **green**, run [49577817032](https://github.com/dudua99/gesher/actions/runs/49577817032) attempt 2. Attempt 1 failed only `test-windowing (windows-2022)` on the known WebView2 flake (`error: AuthenticationException: Authentication failed, see inner exception.` in `FeaturesActivity`); its rerun passed.

## Not done

1. **Windows → Android (reverse direction): still not done.** Share Target needs package
   identity (Gesher installs unpackaged); Explorer "Open with"/"Send to" do not exist;
   drag-and-drop delivers `file://` `DragEvent`s, not `ACTION_SEND`. See
   `docs/windows-share.md`.
2. `TargetApplicationChosen`, `ShareUIOptions`, thumbnails, `FileTypes`, `ApplicationName`: unused.

## Contributor checklist

- [x] I have read the contribution policy and checked this change against it.
- [x] I have explained application-visible behavior and identified any unresolved scope question.
- [ ] I have reviewed the submitted code, including any AI-generated changes. *(for the human submitter)*
- [x] Third-party code: none copied. IIDs/ABI layouts are interface facts from the Windows SDK metadata.
