# Review fixes on three open PRs (Java): #340, #451, #452

A reviewer left findings on our open upstream PRs. Fix each on its own PR branch in the fork
(plain `git push origin <branch>`, never force). For every finding follow the bug-fix procedure:
reproduce it in a host harness, commit a regression test that fails, then the root-cause fix, run
the branch's whole host suite, push. Topic for notes branch: `review-replies-java`; put one
`REPLY_<pr>.md` per PR there (5 to 10 lines: what was wrong, what changed, commit SHAs, test
counts before/after, what is still not verified). No `HUMAN_TEST.md` is needed.

## PR #340, branch `feat/biometric-windows-hello` (head 604c4560)
Finding [P3], `app/java/com/gesher/server/AuthService.java:153`: "Enforce the permission on the
sensor-enumeration entry point. AOSP's `getSensorProperties` enforces `TEST_BIOMETRIC` before
returning an empty list on a sensor-less device. Here the call is inherited and `StandIn` returns
an empty list without that check. Override the method, enforce `TEST_BIOMETRIC` and return the
empty list. Check the allowed and denied cases through the Binder-facing path."
- Read android-16.0.0_r4 `services/core/java/com/android/server/biometrics/AuthService.java`
  and audit EVERY `IAuthService` method the same way: any method AOSP guards with a permission
  that this class inherits from `IAuthService.Default` must be overridden with the same check.
  List what you audited in the reply.
- Do not touch branch `feat/biometric-hello-native` (it is stacked on this one; a human merges).

## PR #451, branch `feat/tts-windows-voices` (head f4f8a9fc)
Finding [P2], `app/gesher-tts/java/com/gesher/tts/WindowsTtsService.java:166`: "Carry a stop
through backend startup. AOSP can call `onStop()` once the synthesis callback exists. If it
arrives while `mBackend.start()` is running, `mCurrent` is still null. The returned synthesis then
enters `await()` and can hold the synthesis thread for up to 120 seconds after the client has
already received `onStop`. I reproduced the missing cancel with a host backend that invokes stop
before returning its handle. Track cancellation per utterance before startup and immediately
cancel the returned handle if that utterance was stopped."
- Reference: AOSP `core/java/android/speech/tts/TextToSpeechService.java` (when `onStop` may run
  relative to `onSynthesizeText`). Add the host check with a backend that calls stop during
  `start()`, and one where stop arrives between two utterances (must not cancel the next one).

## PR #452, branch `feat/print-windows` (head a63b33e5)
Finding, merge blocker, `app/java/com/gesher/server/PrintSpooler.java:682`: "Preserve the
selected pages after the final layout. I ran the production spooler with a scripted adapter that
reports three pages in the preview and two in the final layout, with the user selecting only
page 3. `kept.isEmpty()` turns the selection into `ALL_PAGES`, so the adapter writes the whole
document and the spooler completes the job. If an explicit selection has no overlap with the
final document, ask the user to choose again or cancel before `write`."
- Check what AOSP's PrintSpooler does when the selected pages fall outside the laid-out document
  (`PrintActivity` / `PageRangeUtils` / `RemotePrintDocument` in
  `packages/apps/PrintSpooler` at android-16.0.0_r4) and follow it. Never print pages the user
  did not select. Partial overlap keeps only the overlap, as AOSP does (verify and quote).
- If "ask the user again" needs the Windows dialog, keep the UI change minimal and consistent
  with the existing print dialog flow, and describe it in the reply (the project owner reviews UI
  from screenshots before the PR is updated: if you add UI, push it to a separate branch
  `feat/print-windows-reselect` instead of the PR branch and push the non-UI fix, which cancels
  the job truthfully, to the PR branch).
