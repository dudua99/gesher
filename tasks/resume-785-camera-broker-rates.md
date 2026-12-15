# RESUME: #785 camera broker rates (the first session stopped mid-way)

Read RULES.md and `tasks/issue-785-camera-broker-rates.md` first; this file only adds where the
work stands. A previous session did the work and stopped (usage limit) before reacting to CI.
Continue on the same branches; do not restart, do not force-push.

## State on 2026-12-15 14:30 UTC
- `fix/camera-broker-rates` head `8e35c4e0` (tests `86f3afff`, `7871ba33`, `7a3ec719`, `20fd1dda`,
  fix `8e35c4e0`). Test-only branch `ci/camera-broker-rates-test-only` at `20fd1dda`.
- Notes: `notes/camera-broker-rates-pr` (`PR_BODY.md`, `HUMAN_TEST.md`) at `6cda3a92`.
- CI on the fix branch, run 49542706807, FAILED in two places. Both are real; neither is a flake.

### Failure 1: the pinned blob of `tests/windows/tracks/58-devices.ps1`
Job `union-services / controlled-worker` (both OSes):
`WinRT source mismatch: tests/windows/tracks/58-devices.ps1`. The track is pinned by blob
(`'tests/windows/tracks/58-devices.ps1' = '91f72a31b04001899cb147149373a98b7e98739a'`) with a
comment listing what the reviewed shared track includes, in
`.github/workflows/services-geocoder-worker-component.yml` (and any other workflow that pins it:
`git grep -n 91f72a31`). Your branch changed the track. Do what upstream does when it changes this
track (`git log -S'58-devices.ps1' -- .github/workflows/` shows the precedent): update the blob to
`git hash-object tests/windows/tracks/58-devices.ps1` of your final track and extend the comment
with one clause naming #785's addition.

### Failure 2: the new "protected Gesher device" block in 58-devices.ps1 crashes the app
Job `test-services` (both OSes). The block you added after the capture checks (GESHER_SANDBOX=
appcontainer, `launch devices.apk --keep-task`) never reaches the camera: `com.gesher.devices`
"exited before attaching (exit code -1073740791)" = 0xC0000409. Its dalvikvm log shows
`Unable to open file "/a/_temp/gesher-root/system/framework/x86_64/boot.art"` and
"Attempting to fall back to imageless running" before the crash. The SAME crash happens on the
test-only run (job 152570201545 of run 49542710867), so it is not caused by the fix: the dev-tree
layout of this track is not prepared for a full app inside an AppContainer. On `main` no CI track
launches a full app in an AppContainer: `53-sandbox.ps1` runs probes only, and
`tests/windows/sandbox/AppContainerPoc.ps1` (which first copies `framework/x86_64/*` into
`<root>/system/framework/x86_64`) is a proof of concept, not a gate.

Decide, in this order, and say which in PR_BODY:
1. Spend at most a bounded effort finding the root cause of the crash from the code (what the
   AppContainer cannot read: boot image location, dist ACLs, `ANDROID_ROOT`). If a small,
   honest preparation of the track's root makes the protected run work (the same thing
   AppContainerPoc does), keep the block with that preparation.
2. Otherwise remove the full-app protected block from 58-devices.ps1. Keep the broker coverage in
   the host test (`camera_broker_rates_test.cc`, both directions of the wire, version 2), and list
   "a full protected app run in CI" under Not verified, with the observed 0xC0000409 and the
   boot.art line, plus a HUMAN_TEST step on the installed protected runtime (the Program Files
   install the human has) that shows the rates in the devices app.
Never weaken an existing check, and never fake the protected output.

## Then
- Rebase nothing. New commits on top: a `test(camera)` / `ci` commit as fits. Keep the test-only
  branch in step: it must carry the same final tests and pins WITHOUT the fix (cherry-pick the
  test commits onto `ci/camera-broker-rates-test-only`, no force-push).
- Dispatch `ci.yml` on both branches (`gh workflow run ci.yml -R dudua99/gesher --ref <branch>`),
  watch to completion. Expected: test-only fails only at #785's new checks; fix branch fully
  green. Known flakes you may rerun once (`gh run rerun <id> --failed`): DNS error 10013 in the
  network track, a WebView2 AuthenticationException. The portable-runtime check "Wrong password was
  not refused by actual authority authentication" failed once today on an unrelated branch (exit
  86 was right, the prompt count was not); if it fails here, rerun once and report it either way.
  Anything else is real.
- Update `notes/camera-broker-rates-pr` PR_BODY "Validation" with both run ids and the real
  output lines, and its Not verified list. Never end your turn while a run you started is running.
