# PR #875 round 2: provider-operation cancellation and aggregate share bounds

**SUPERSEDED (12:20 UTC): do not run.** palmoni5 implemented the cancellation and aggregate bounds
himself in `8eabb2ffe` and reviewed it (08:50 UTC). The owner's session runs the CI.

Read RULES.md first. This continues gesher-runtime/gesher#875 ("feat(chooser): offer Windows Share
for SEND choosers"). Its head is the fork branch `feat/windows-share`. Do NOT open a new PR and do
not force-push: new commits on that branch update #875. **palmoni5 (the maintainer) pushes to this
branch too** (`4f466772d` this morning). Fetch before you start, before every push and after a
rejected push; build on his commits, never drop them.

## The review (palmoni5, COMMENTED, 2026-12-16 08:31 UTC, on 4f466772d; verbatim)
> Reviewed commit: 4f466772d5f6c774ea96100dcdd06e6e1d2ecafa. Scope: compliant for this follow-up.
> Provider reads and metadata now preserve the actual sharing creator identity for server-hosted
> providers, through the same bounded authorization path as APK content reads; app-hosted reads
> still require ownership or an explicit grant. The committed regression uses real DownloadProvider
> owned/foreign rows and proves metadata-level delegability is insufficient. Independent strict code
> QA approved CI publication; the Android regression still needs CI compilation/execution. The
> maintainer explicitly approved the proposed UI: auto-open Windows Share when sole choice, and offer
> it even with chooser callbacks without inventing an Android target or sending a chosen-component
> result. Full merge approval remains blocked by provider-operation cancellation and aggregate
> active-session/thread/disk bounds. Approved for CI publication only; no merge label added.

## What is there today (read the code; this is only orientation)
- `WindowsShareFiles`: per-share limits only (`MAX_FILES` 64, `MAX_BYTES` 2 GiB, `STALE_MS` 1 h
  sweep, 64 KiB chunks). `copy(...)` reads each `Source.open()` stream; `live(active)` checks a
  `BooleanSupplier` between chunks. A provider call that blocks (opening the stream, `query` for
  `DISPLAY_NAME`/size, a slow `read`) is not cancelled; only the next check notices.
- `WindowsShare.WINDOWS.show(...)`: polls `nativeAwait` every 100 ms while PREPARING and calls
  `nativeCancel` once `active` turns false; while SHOWING it waits in 60 s steps. Find out which
  threads exist per share (chooser thread, copy, native STA/UI) and who owns them.
- Nothing bounds the number of concurrent shares, their threads, or their total disk use across
  shares (several apps, or one app sharing repeatedly).

## The work
0. Before code: `git fetch`, read palmoni5's `4f466772d`, and dispatch `ci.yml` on the current head
   (`gh workflow run ci.yml --ref feat/windows-share`). The review says his Android regression still
   needs CI compilation/execution: report that run's result (and fix a failure in his test only if it
   is clearly a compile/harness slip; otherwise stop and describe it).
1. **Provider-operation cancellation.** When the share ends early (chooser/app gone, `active` false,
   Windows ShareCanceled/Destroyed, the 30-minute end, process death of the sender), every
   provider operation still in flight for that share must be cancelled through Android's own
   mechanism, not just abandoned: `CancellationSignal` on `ContentResolver.query` and on the
   `openTypedAssetFile`/`openAssetFileDescriptor` path (AOSP `android-16.0.0_r4`: quote
   `ContentResolver` and `ContentProvider.Transport` lines that carry `ICancellationSignal`), close
   the open descriptors, delete partial copies, and release the session. Check how Gesher's
   ContentResolver/provider transport carries cancellation today (it may need a fix there; if that is
   outside the share code, say so and keep it a separate commit).
2. **Aggregate bounds** across all shares of the environment: active share sessions, worker threads,
   and total disk of the copy folders. Propose concrete values with a short rationale (Windows Share
   shows one UI per window; disk relative to the existing 2 GiB per-share cap), document them in
   `docs/windows-share.md`, and make the failure honest: a share that would exceed a bound is not
   offered or ends canceled with a log line, never truncated or partially delivered.
3. Tests first (RFC #713 order: test commit failing before each behavior change; structural commits
   separate). Extend `WindowsShareFilesTest` / `ChooserContractTest.windowsShare` /
   `share_windows_test.cc` as fits: a provider that blocks until cancelled (prove the signal reaches
   it and the copy is removed), N+1 concurrent sessions, threads returned to zero, total-disk refusal
   with no partial file. MSVC `/W4 /WX` and llvm-mingw `-Werror` for native changes.
4. CI: `ci.yml` on the branch; also push the tests alone to `ci/windows-share-r2-test-only` to show
   them failing. Known flakes you may rerun once: DNS 10013, WebView2 AuthenticationException,
   microg-gms on one image, `ControlPanelActionChecks.ps1:632` "being used by another process" on
   windows-2022 (main's #870, intermittent).
5. Update `notes/windows-share-pr:PR_BODY.md`: the maintainer's UI approval (points 1 and 2 of
   "Points for the maintainer" are now decided), the new design, bounds, CI evidence, and what is
   not verified. The owner's session updates #875's description from it. Do not comment on GitHub.

If a bound or the cancellation path needs a decision the review does not settle, stop after writing
the question with options and their AOSP basis into PR_BODY, push the notes, and end. Never end your
turn while a run you started is running.
