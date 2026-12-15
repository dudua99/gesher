# Issue #785: carry camera frame rates and rate selection through the protected camera broker

Read RULES.md first (including "Code style: modern and readable"). Branch
`fix/camera-broker-rates` from `upstream/main`. Overlap check first (open PRs and recent `main`
commits touching `compat/devices/brokered_camera.cc`, `WindowsCamera`, `SetRate`); stop and
report if someone did it. palmoni5 filed the issue (2026-12-12) and is very active in this area:
check again right before your final push.

## The issue (read it in full: `gesher-runtime/gesher#785`; quoted essentials)
Camera session capabilities (#759) report each size at the fastest rate Windows offers and let
Camera2 pick a rate for an AE target FPS range (`Capture::SetRate`, `frame_duration_ns`,
`Device::min_frame_durations_ns` / `frame_durations_ns`). The broker used by protected
(AppContainer) apps carries none of it:
- Device list (`ListBrokered` and the host's reply): only `id`, `name`, `autofocus` and sizes
  (`Geometry`); the durations are not sent, so the guest's `Device` has them empty.
- Open (`OpenBrokered` / `OpenReply`): the host's `MfCapture` knows the configured
  `frame_duration_ns`, but `BrokerCapture` leaves it 0 (unknown).
- `BrokerCapture` does not override `SetRate`, so `WindowsCamera.setFrameRate` gets `E_NOTIMPL`.

Proposed change (follow it unless the code shows a reason not to; say why if you deviate):
1. The list exchange carries each mode's minimum frame duration and its frame durations, bounded
   like `kMaxModes`. The guest validates: positive values, fastest first, a count bounded per size.
2. `OpenReply` carries the configured `frame_duration_ns`.
3. A broker request for `SetRate(max_fps)` returns the HRESULT, `reachable` and the new frame
   duration. The host runs it on the revocable capture under the same admission check as reads,
   serialized with reads the way `jni_read_mutex` does in-process.
4. Bump the broker's protocol version (or keep the old reply readable) so a mismatched host and
   guest fail closed rather than misparse.

Truthfulness: a rate Windows did not confirm is never reported; unknown stays 0/unknown; a
failed `SetRate` returns its real HRESULT and leaves the rate as opened.

## Tests (test first; it must fail on main)
- A broker host test (find how `tools/test_camera_capture_allocations.py` and the camera host
  tests are built and wired in `ci.yml`): round-trip the new fields; reject malformed counts,
  zero/negative durations, unsorted lists, oversize counts; a protocol-version mismatch fails
  closed; `SetRate` through the broker reaches the host capture and returns its duration.
- The issue names `tests/windows/tracks/58-devi...` (read the full issue text for the exact
  track): extend it as the issue asks, for the protected path.
- MSVC `cl /std:c++17 /W4 /WX` and llvm-mingw `-Werror` builds of anything you touch.

## Windows CI
You cannot run Windows binaries here. After pushing, try
`gh workflow run ci.yml -R dudua99/gesher --ref fix/camera-broker-rates` (and the test-only commit
on `ci/camera-broker-rates-test-only`) and watch with `gh run list/view`; if `gh` refuses, say so
and the owner's session will dispatch them. Never end your turn while a run you started is still
running.

## Deliverables
Branch `fix/camera-broker-rates` (test commit, then fix); `notes/camera-broker-rates-pr` with
`PR_BODY.md` (Fixes #785; the wire format before/after; before/after as a protected app observes
it: characteristics, AE target FPS range, result frame duration; validation with real output,
failing-before shown; Not verified, e.g. no physical camera on CI) and `HUMAN_TEST.md` (the
owner's PC has a face camera and an integrated camera: how to see the rates from a protected app).
Final message: SHAs, decisions, test output before/after.
