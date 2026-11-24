# Review fixes, round 2: #416, #465, #466

Fix each finding on its own PR branch in the fork (plain `git push origin <branch>`, never
force). Bug-fix procedure for each: reproduce in the host harness, a regression test that fails
(commit), the root-cause fix (commit), the branch's whole host suite, push. Notes branch:
`notes/review-replies-round2` with one `REPLY_<pr>.md` per PR (what was wrong, what changed,
commit SHAs, test counts before/after, what is not verified). Keep the replies short.

## #416, branch `feat/download-manager` (head 64f86bad)
1. [P2] `app/java/com/gesher/server/DownloadQueue.java:289`: "Arm the idle timer on the
   display-off transition at zero elapsed time. Windows can deliver the OFF event while
   JobIdleMillis still returns 0. The queue treats the same 0 as the display being active and
   schedules no check. Without another state change, a download requiring idle can wait
   indefinitely. I reproduced this in the Windows host suite with an OFF transition at elapsed
   zero. Pass display state separately, or give active and unknown states a distinct value."
   Fix it in the shared source (`DeviceConstraints` / the `Environment` interface) so
   `JobSchedulerService` gets the same correction if it has the same ambiguity: check and
   say so.
2. Merge conflict: a merge simulation against current upstream `main` conflicts in
   `app/java/com/gesher/server/ContentProviders.java`. `git fetch upstream main`, merge it
   into the branch (merge commit, no rebase), resolve preserving both sides' behavior, re-run
   the whole suite (Linux, and note that CI also runs it on a Windows JVM).

## #465, branch `feat/speech-recognition-windows` (head f7ad2b8f)
[P2] `app/gesher-stt/java/com/gesher/stt/StreamInput.java:69`: "Keep reading when a short
read supplies half a PCM sample. A valid `EXTRA_AUDIO_SOURCE` pipe can return one byte before
the second byte arrives. This branch saves that byte and returns zero samples. The listening
loop interprets zero as EOF and closes the pipe, so Windows gets none of the remaining speech.
I reproduced the truncation in the Java suite with the first read limited to one byte. Keep
reading while a partial sample remains and the stream is live. Reserve the end-of-input result
for EOF or stop." Also test reads of 1, 3 and odd sizes repeatedly, and a stream that ends on
an odd byte (what AOSP would do with a trailing half sample: quote or decide and document).

## #466, branch `feat/intent-windows-handlers` (head 62ebb1c1)
[P2] `app/java/com/gesher/server/WindowsUriHandlers.java:222`: "Keep the resolved component
and the launched URI on the same handler. The explicit-component path checks that the named
Windows handler is registered, independent of the intent's scheme. The launch path then
derives its URI from the outer intent. In the host fixture, with only the mail handler
registered, an intent targeting the mail component with a maps URI resolved successfully and
still produced a maps URI for launch. Validate the action, data scheme and registration
against one selected handler before delegation."
Also the reviewer's open point: `ACTION_DIAL` should only resolve when the Windows handler
lets the user review the number before a call starts (Android's DIAL contract). Do not decide
this alone: in the reply, state what Windows' `tel:` handlers (Phone Link, Teams, Skype) do on
launch according to their documentation, and propose either keeping DIAL with that evidence or
resolving only `ACTION_VIEW tel:` until a maintainer decides. Do not change DIAL behavior in
this round unless the documentation clearly shows a handler that dials without review.
