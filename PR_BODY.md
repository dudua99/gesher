# Offer Windows Share for SEND choosers (outgoing Android → Windows)

Branch: `feat/windows-share` (dudua99/gesher), based on `gesher-runtime/gesher` main `95fab7979`.
Commits: `47e2f9968` test, `0939350fc` natives, `48a107b91` chooser integration.

## Change and purpose

Before: an Android app's `ACTION_SEND`/`ACTION_SEND_MULTIPLE` chooser listed only installed
Android activities. Content could not reach Windows apps, nearby devices or contacts. A SEND with
no Android target failed with `START_INTENT_NOT_RESOLVED`.

After: when Windows supports it, the chooser lists **"Windows Share (Windows apps and devices)"**
after the Android targets. Choosing it opens Windows' own Share UI from the app's window, with the
app's content:

| Android | Windows `DataPackage` |
| --- | --- |
| `EXTRA_SUBJECT` (else target `EXTRA_TITLE`, chooser `EXTRA_TITLE`, sender label) | `Properties.Title` (Windows requires it) |
| `EXTRA_TEXT` | `SetText` |
| `EXTRA_HTML_TEXT` | `SetHtmlFormat(HtmlFormatHelper.CreateHtmlFormat(...))` |
| `EXTRA_STREAM` (`content://`, ≤ 64) | read-only `StorageFile`s: copies made through the provider, named from `DISPLAY_NAME`, extension from the MIME type |

Windows Share is **not offered** when Windows cannot carry the content unchanged: non-`content://`
streams, several texts/HTML strings in `SEND_MULTIPLE`, no content, an explicit
component/package/selector, or an unsupported host.

The reverse direction (Windows → Android) is investigated, not implemented. See "Not done".

## Android contract and project scope

- **Chosen-component callbacks.** `Intent.EXTRA_CHOSEN_COMPONENT_INTENT_SENDER` (android-16.0.0_r4):
  "notified if a user successfully chooses a target component … In some situations this callback
  may never come". IntentResolver `ChooserActivity.maybeSendShareResult`:
  `final ComponentName target = cti.getResolvedComponentName(); if (target != null) { … onComponentSelected(…) }`.
  Windows targets are not Android components. **No callback is sent and no `ComponentName` is made up.**
  Neither `EXTRA_CHOSEN_COMPONENT_INTENT_SENDER` nor `EXTRA_CHOOSER_RESULT_INTENT_SENDER` is called.
  As with IntentResolver's copy/edit actions, the option is offered whether or not a callback is present.
- **Result.** `ACTION_SEND`: "Output: nothing." Nothing is launched, so nothing is forwarded. The chooser
  ends as `ChooserActivity` does after a non-target action: its result recipient (if any) receives
  `RESULT_CANCELED`, exactly once (existing `finishIntentChoice` path).
- **URI access.** `Intent.migrateExtraStreamToClipData` adds `FLAG_GRANT_READ_URI_PERMISSION`, so a chosen
  Android target receives a stream only if the sender can grant it. Before any read, every stream goes
  through `UriGrants.checkGrantUriPermission_ignoreNonSystem(creatorUid, null, uri, READ, 0)`, the check
  for a recipient that has no access of its own. On refusal nothing is read, Windows receives nothing,
  and the chooser ends canceled (logged). No grant is given to any Android package.
- **Windows mechanism.** `IDataTransferManagerInterop::GetForWindow` / `ShowShareUIForWindow` are the desktop
  forms of `DataTransferManager` (windows-dev-docs `display-ui-objects.md`: "In a desktop app, instead of
  calling DataTransferManager.ShowShareUI … you call ShowShareUIForWindow"; sdk-api: "equivalent to …
  except that you specify a window"). The share UI is owned by a transparent anchor window that belongs to
  the system server's STA thread. That window is owned by the covered app's top-level window, found the
  same way as the document picker's owner. `DataRequested` fills the package. `ShareCompleted`,
  `ShareCanceled` and `Destroyed` (or 30 minutes) end the session and remove the copies.
- **Application-visible differences.** One extra chooser row, after the Android targets, as the
  sharesheet's system actions are. A SEND chooser whose only choice is Windows Share now opens it directly
  (`EXTRA_AUTO_LAUNCH_SINGLE_CHOICE` respected) instead of failing. On Android a SEND sharesheet also opens
  with no app targets.
- **Synthetic inputs / defaults / package-specific behavior.** None. Tests use isolated fixtures only for
  Windows' UI boundary and provider reads (see Validation).
- **Within project scope.** The user performs the requested operation (share this content) through the
  PC's real equivalent. No success, component or capability is reported that did not happen.

Points for the maintainer (not scope blockers as far as I can tell; please confirm):

1. Gesher does not send `ChooserResult(CHOOSER_RESULT_UNKNOWN, null, …)` to
   `EXTRA_CHOOSER_RESULT_INTENT_SENDER` for a Windows share. AOSP only reports `UNKNOWN` for app-defined
   custom actions (`ShareResultSender.onActionSelected`), so sending nothing seemed closest.
2. Existing gap, not changed here: AOSP's `ChooserRequestReader` reads
   `EXTRA_CHOOSER_RESULT_INTENT_SENDER ?: EXTRA_CHOSEN_COMPONENT_INTENT_SENDER`, and
   `Intent.createChooser(target, title, sender)` puts `sender` in `EXTRA_CHOOSER_RESULT_INTENT_SENDER`
   on Android 16. Gesher's `IntentChooser` reads only `EXTRA_CHOSEN_COMPONENT_INTENT_SENDER`. So a
   chosen Android component is not reported to a `createChooser(…, sender)` caller. That fix
   belongs in a separate PR.

## Validation

| Check | What runs for real | Fixtures | Result |
| --- | --- | --- | --- |
| `tools/test_windows_share.py` (`WindowsShareFilesTest`, 38 checks) | production `WindowsShareFiles` on real files: names, exact bytes, all-or-nothing, 2 GiB/64-file bounds, abandonment, release, crash sweep | stream sources | **passed locally** (OpenJDK 21, Linux) |
| `ChooserContractTest.windowsShare` (`tools/test_intent_chooser.py`, Windows track 95) | production ATM chooser, IntentChooser, UriGrants, lifecycle, result delivery, PendingIntent path | `WindowsShare.Backend` (UI boundary), `WindowsShare.Streams` (provider reads) | **compiles** against Android 16 framework classes (Robolectric `android-all` 16; same 1 pre-existing mismatch as main). **Not run**: framework/core class artifacts were not available here |
| `tests/share/share_windows_test.cc` (CI `windows-host-contracts`) | `StorageFile` resolution, the production `DataRequested` handler filling a real `DataPackage`, read back (title, text, HTML, storage item path), failure text, sessions failing/canceled before UI | `DataRequestedEventArgs`/`DataRequest` (Windows creates them) | **cross-compiled and linked** with pinned llvm-mingw 20261006 for x86-64 and ARM64 (`-Wall -Wextra -Wshadow -Wconversion -Werror`). **Not run**: no Windows host here; MSVC `/W4 /WX` build is in CI |
| `tests/share/share_probe.cc` + `tests/share/HUMAN_TEST.md` | the real Share UI | none | **built** (llvm-mingw x64/ARM64); needs an interactive desktop |
| Java server changes | `javac` against Android 16 framework classes, error set identical to main (287 pre-existing API mismatches, 0 new); a deliberate type error in the new code was reported, so the new code is attributed | — | compile-checked only |
| `share_jni.cc` | syntax-checked with stub AOSP headers (x64/ARM64) | — | full framework build not run |

IIDs/vtables: all `share_abi.h` IIDs were checked mechanically against llvm-mingw's generated headers. The
exception is `IStorageFileStatics`, which mingw lacks; it was checked against windows-rs's metadata-generated
binding (`5984c710-daf2-43c8-8bb4-a4d3eacfd03f`, `GetFileFromPathAsync` first). Vtable order follows the
SDK IDL.

**Main open risk:** Microsoft's "Windows Runtime APIs not supported in desktop apps" page lists
`DataTransferManager` under "use IDataTransferManagerInterop instead" **and** under "APIs that require package
identity (… might not be comprehensive)". Whether `ShowShareUIForWindow` works for unpackaged Gesher, and
with a cross-process owner window, is **unverified**. HUMAN_TEST.md part 1 establishes it in minutes. If it
fails, the choice is logged and the chooser ends canceled. No success is reported.

## Not done (exact list)

1. **Windows → Android: Share Target.** Not possible without package identity. windows-dev-docs
   `integrate-sharesheet-unpackaged.md`: "An unpackaged app must be provided with package identity so it can
   register as a Share Target" (MSIX or package with external location). Gesher installs unpackaged.
2. **Explorer "Open with" for app file types.** Not implemented. The shell registers only `.apk` and
   BROWSABLE custom URL schemes (`AppShell.registerUrlProtocols`, `gesher-launch view`).
3. **Explorer "Send to".** Not implemented: no SendTo entry, no `gesher-launch send` command, no server path
   that publishes Windows files through `com.gesher.documents` with a temporary read grant to the receiving
   package.
4. **Drag-and-drop as content URIs.** Drag-and-drop already exists (`compat/windows/drop_target.cc`,
   `WindowSession.handleNativeDrag`) as `DragEvent` with `file://` URIs and no `DragAndDropPermissions`.
   Moving it to content URIs is a change of that existing contract and is left for a separate PR. It is not
   converted to ACTION_SEND.
5. `TargetApplicationChosen` is not observed (no Android-visible use, see point 1 above).
6. `ShareUIOptions` (`IDataTransferManagerStatics3`) and placement hints: unused. The Share UI is positioned
   by Windows relative to the anchor that covers the app window.
7. Stream thumbnails/`Properties.Thumbnail`, `FileTypes`, `ApplicationName`: not set. Only the app's own
   content is passed.
8. The ART/Windows run of `ChooserContractTest` and the MSVC run of `share_windows_test` happen in CI only;
   neither was run in this session.

## Contributor checklist

- [x] I have read the contribution policy and checked this change against it.
- [x] I have explained application-visible behavior and identified any unresolved scope question.
- [ ] I have reviewed the submitted code, including any AI-generated changes. *(for the human submitter)*
- [x] I have identified third-party code and licenses, if any: none copied. IIDs/ABI layouts are
  interface facts from the Windows SDK metadata.
