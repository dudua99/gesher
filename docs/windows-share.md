# Windows Share

An Android app that shares content (`ACTION_SEND`/`ACTION_SEND_MULTIPLE`,
usually through `Intent.createChooser`) sees Gesher's chooser
([intent-chooser.md](intent-chooser.md)). Besides the installed Android
targets, that chooser now offers **Windows Share**: Windows' own share UI,
opened from the app's window, with the app's content. Windows apps, nearby
devices and contacts then receive what the Android app shared.

The reverse direction, Windows content into Android apps, is described under
[Incoming content](#incoming-content-windows-to-android); this change does not
implement it.

## Contract

| Contract | Evidence (android-16.0.0_r4 / Microsoft docs) | Gesher |
| --- | --- | --- |
| A chosen-component callback names a component | [`Intent.EXTRA_CHOSEN_COMPONENT_INTENT_SENDER`](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/content/Intent.java): "notified if a user successfully chooses a target component". [IntentResolver `ChooserActivity.maybeSendShareResult`](https://github.com/msft-mirror-aosp/platform.packages.modules.IntentResolver/blob/android-16.0.0_r2/java/src/com/android/intentresolver/ChooserActivity.java) (the mirror has no `_r4` tag for this module; `_r1` and `_r2` are the same commit): `final ComponentName target = cti.getResolvedComponentName(); if (target != null) { … onComponentSelected(…) }` | Windows targets are not Android components. Choosing Windows Share sends nothing to `EXTRA_CHOSEN_COMPONENT_INTENT_SENDER` or `EXTRA_CHOOSER_RESULT_INTENT_SENDER`; no `ComponentName` is made up. The docs also say the callback "may never come". |
| System actions do not depend on a callback | IntentResolver offers its copy/edit actions with or without a sender (`ShareResultSender.onActionSelected`) | Windows Share is offered whether or not the chooser carries a callback. (The system document picker keeps its stricter existing rule.) |
| `ACTION_SEND` has no result; the chooser forwards results only to a launched target | `Intent.ACTION_SEND`: "Output: nothing"; `DisplayResolveInfo` adds `FLAG_ACTIVITY_FORWARD_RESULT` only to a launched target | Windows Share launches no activity. The chooser ends as `ChooserActivity` does after a system action: its result recipient (if any) receives `RESULT_CANCELED`, once. |
| The forwarded stream must be grantable by the sender | [`Intent.migrateExtraStreamToClipData`](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/content/Intent.java) adds the read grant only when the sender did not and the platform allows it: `if (stream != null && isMissingGrantFlag(FLAG_GRANT_READ_URI_PERMISSION)) { … if (android.security.Flags.implicitUriGrantsRestrictedForSendAction()) { … "Skipping implicit URI grants" … } else { addFlags(FLAG_GRANT_READ_URI_PERMISSION);`. The chosen launch is then checked by URI grants. | The Windows Share row holds the target as an Android row would launch it (`IntentChooser.prepare`: the framework's own migration). Its streams are read only when that intent carries `FLAG_GRANT_READ_URI_PERMISSION` and each URI passes `UriGrants.checkGrantUriPermission_ignoreNonSystem(creatorUid, null, uri, READ)`, the check for a recipient that has no access of its own. Otherwise the share is canceled (logged); nothing is read and Windows receives nothing. |
| Content mapping | `EXTRA_TEXT`, `EXTRA_HTML_TEXT`, `EXTRA_SUBJECT`, `EXTRA_STREAM`; Windows: `DataPackagePropertySet.Title` "Setting this property is mandatory" | `EXTRA_SUBJECT` → `Title` (else the target's `EXTRA_TITLE`, the chooser's `EXTRA_TITLE`, the sender's label); `EXTRA_TEXT` → `SetText`; `EXTRA_HTML_TEXT` → `SetHtmlFormat(HtmlFormatHelper.CreateHtmlFormat(…))`; streams → read-only `StorageFile`s (`SetStorageItems(items, true)`). No URI, bitmap or other format is added. |
| Owner window | winrt-api `DataTransferManager.ShowShareUI`: "This API is for Universal Windows Platform (UWP) apps. The alternative API to use for a desktop app is described in Display WinRT UI objects that depend on CoreWindow". sdk-api `IDataTransferManagerInterop::ShowShareUIForWindow`: "equivalent to the DataTransferManager.ShowShareUI method, except that you specify a window"; `GetForWindow` likewise for `GetForCurrentView` | The system server creates a transparent, input-transparent anchor window owned by the covered app's top-level window (`GesherDialogOwner`, `compat/windows/dialog_owner.h`, the lookup every system-server dialog uses) and shows the Share UI for that anchor on its own STA thread. |
| End of a share | winrt-api `DataPackage.ShareCompleted`: "triggered when a share is completed"; "Selecting "Copy link" is not considered a *share* and thus does not fire this event, nor `ShareCanceled`." `DataPackage.Destroyed`: "Occurs when the DataPackage is destroyed." | The copies are removed on `ShareCompleted`, `ShareCanceled` or `Destroyed`; a share that ends without them (for example "Copy link") is bounded by the 30-minute limit. |
| The row's text | Gesher's host UI catalog (`tools/i18n/messages.json`) | "Windows Share (Windows apps and devices)", in Hebrew "שיתוף ב־Windows (יישומים ומכשירים של Windows)", from key `intent_chooser_windows_share` in the language of the chooser's other host text (`SystemLocale`, the same order as the native dialog's `GesherUiCurrentLanguage`). The chooser's list renders it right-to-left in the Hebrew dialog (`WS_EX_RTLREADING`). |

### What is not offered

Windows Share is listed only when Windows can represent the share
faithfully. It is not offered (the chooser then shows only Android targets)
when:

- the target is not `SEND`/`SEND_MULTIPLE`, names a component or package, or has a selector;
- a stream is not a `content://` URI (`file://` paths are readable only by the sender);
- `SEND_MULTIPLE` carries several texts or HTML strings (Windows has one; joining them would alter the content);
- there is no text, HTML or stream, or more than 64 streams;
- `DataTransferManager.IsSupported` is false, the window station is not visible, or the natives are absent.

As the only choice (no Android target), it opens directly, like any single
choice; `EXTRA_AUTO_LAUNCH_SINGLE_CHOICE=false` still shows the chooser.

## Streams and temporary files

Windows targets read files, not Android URIs. After the grant check, the
system server reads each stream through its provider, preserving the creator's
identity for server-hosted providers and requiring ownership or an explicit grant
for remote app providers, and copies it to
`%TEMP%\gesher_share\share-<random>\<n>\<display name>`:

- the name is the provider's `OpenableColumns.DISPLAY_NAME`, without path segments, reserved characters, trailing dots or device names; without an extension it gets the MIME type's (`MimeTypeMap`); with no name it is `shared-N`;
- all streams are copied or none: a failing stream, more than 2 GiB in total, or the chooser closing (caller death, task change) removes the partial copies and cancels the share;
- the copies are removed when Windows releases the share (`DataPackage.ShareCompleted`, `ShareCanceled`, `Destroyed`), or 30 minutes after the Share UI opened at the latest; a crash leaves them to the next server's sweep of directories older than an hour.

Copies outlive the chooser while Windows reads them. Admission stays owned until
Windows has released its session, the copies are removed and cancellation work
has finished. There are at most two admitted shares, with at most 2 GiB copied per
share (4 GiB across live shares), two provider/session workers and two cancellation
workers. An additional share is refused as busy, without reading its provider or
claiming a Windows target was selected.

Preparation has a 30-second deadline covering metadata, provider acquisition,
open, copy and native preparation. Caller death, chooser cancellation or the
deadline returns an honest cancellation and releases the chooser. Query/open
receive the provider's cancellation signal and copying registers stream close.
These are best effort: a provider can ignore interruption, cancellation and close.
Such a worker keeps its slot until it really exits; even if cancel/close itself
stalls, no replacement workers or copied-byte budget are admitted for that slot.
If cleanup fails, the slot remains reserved for that server process. A timeout
racing the actual Windows UI opening still retains the session and its files
through Windows completion; it does not invent an Android chosen component.

Before the first file share, the existing sweep removes prior directories older
than an hour. If any earlier copies remain (including a failed sweep), new file
shares are refused, so those bytes cannot accumulate on top of a fresh budget.
Later file-share attempts retry that sweep while blocked. Text-only shares do not
create staging files. A process killed during a provider call can leave a partial
copy; these restart rules apply to both direct single-choice and chooser-row
entry points. Windows' own file-resolution wait uses one 30-second deadline for
all files, and failure to create its STA thread refuses the share.

## Implementation

| Part | File |
| --- | --- |
| Offer, mapping, title | `app/java/com/gesher/server/WindowsShare.java`, `IntentChooser.Option.windowsShare` |
| Grant check, copy, show, release | `ActivityTaskManagerService.shareIntentChoice` |
| Temporary files | `app/java/com/gesher/server/WindowsShareFiles.java` |
| Provider reads | `ActivityManagerService.shareStreams` |
| WinRT session | `compat/devices/share_win.cc` (ABI in `share_abi.h`), JNI `share_jni.cc` |

The native session states are `preparing → showing → ended`, or `failed`.
`Await` reports them; `Cancel` stops a session that has not shown; the Share UI
itself, once shown, belongs to Windows.

## Incoming content (Windows to Android)

Not implemented here. Findings:

- **Share Target needs package identity.** "An unpackaged app must be provided
  with package identity so it can register as a Share Target" (windows-dev-docs
  `integrate-sharesheet-unpackaged.md`), by MSIX or a package with external
  location. Gesher installs unpackaged, so it cannot appear in other apps' Share UI.
- **Drag-and-drop exists** (`compat/windows/drop_target.cc`,
  `WindowSession.handleNativeDrag`): files dropped on an app window arrive as a
  `DragEvent` whose `ClipData` holds `file://` URIs, with no
  `DragAndDropPermissions`. A content-URI form would be a change to that
  existing drag contract, not an `ACTION_SEND`.
- **Open with / Send to do not exist.** The shell registers only `.apk` and the
  custom URL schemes of `BROWSABLE` `VIEW` filters (`gesher-launch view`,
  `AppShell.registerUrlProtocols`). Reaching an app from Explorer needs per-app
  file-type registrations (from its `VIEW`/`SEND` filters), a Send To entry, a
  `gesher-launch send|open <package> <files>` command, and a server path that
  publishes each file through `com.gesher.documents` with a temporary read grant
  to the receiving package.

## Validation

- `tools/test_windows_share.py`: production `WindowsShareWork` admission, deadlines,
  stalled providers/cancel callbacks, real-copy cancellation, session ownership,
  failed cleanup and restart leftovers; `WindowsShareFiles` on real files: names, exact
  bytes, all-or-nothing, byte/count bounds, abandonment, release, crash sweep.
- `ChooserContractTest.windowsShare` (`tools/test_intent_chooser.py`, Windows
  track 95): production chooser, URI grants and lifecycle with the native
  backend and provider reads as fixtures: offer/no-offer rules, the catalog row
  text, mapping, owner PID, grant refusal without reads, the framework's implicit
  SEND grant decision, no launch/grant/callback, `RESULT_CANCELED` once, coverage
  released, copies kept until Windows' release and then removed, single-choice
  opening.
- `.github/workflows/windows-share-shots.yml` (fork-only): builds the production
  chooser dialog natively and captures it in English and Hebrew, before and after,
  for UI review; the Hebrew shots are checked numerically for right-to-left layout.
- `tests/share/share_windows_test.cc` (CI `windows-host-contracts`): resolves a
  real file as a `StorageFile`, invokes the production `DataRequested` handler
  with a real `DataPackage`, reads title, text, HTML and storage item back, checks
  failure text, and runs sessions that fail or are canceled before UI.
- `tests/share/share_probe.cc` and [tests/share/HUMAN_TEST.md](../tests/share/HUMAN_TEST.md):
  the Share UI itself, which needs an interactive desktop.

Limits: `ShowShareUIForWindow` and the ownership of a cross-process owner window
have not run in CI. Microsoft's desktop-support article lists `DataTransferManager`
both as usable through `IDataTransferManagerInterop` and among "APIs that require
package identity"; the human test establishes whether an unpackaged Gesher can
open it. If it cannot, the choice fails (logged) and the chooser ends canceled.
