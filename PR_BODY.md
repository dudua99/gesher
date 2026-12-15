## camera: carry frame rates and rate selection through the protected camera broker

Fixes #785.

### Contract

Camera2 tells an application how fast each output size can run and lets it choose a rate;
#759 implemented that in process from the rates Windows' native media types state. These
keys are what a protected (AppContainer) application lost, because its camera goes
through the broker (`compat/devices/brokered_camera.cc`):

- `StreamConfigurationMap.getOutputMinFrameDuration(format, size)`
  ([AOSP android-16.0.0_r4](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/hardware/camera2/params/StreamConfigurationMap.java)):
  > This corresponds to the minimum frame duration (maximum frame rate) possible when only
  > that stream is configured in a session [...]
  > @return a minimum frame duration {@code >} 0 in nanoseconds, or
  > 0 if the minimum frame duration is not available.
- `CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES`
  ([AOSP](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/hardware/camera2/CameraCharacteristics.java)):
  > List of frame rate ranges for {@link CaptureRequest#CONTROL_AE_TARGET_FPS_RANGE android.control.aeTargetFpsRange} supported by
  > this camera device.
- `CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE`
  ([AOSP](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/hardware/camera2/CaptureRequest.java)):
  > Range over which the auto-exposure routine can
  > adjust the capture frame rate to maintain good [exposure]
- `CaptureResult.SENSOR_FRAME_DURATION`: the frame duration the device really ran at;
  Gesher reports it from the capture's `frame_duration_ns` (0 = unknown).

On Windows the rates come from `MF_MT_FRAME_RATE`
([MicrosoftDocs/win32](https://github.com/MicrosoftDocs/win32/blob/docs/desktop-src/medfound/mf-mt-frame-rate-attribute.md)):
"Frame rate of a video media type, in frames per second. [...] The frame rate is expressed
as a ratio." Nothing new is invented here: the broker now carries what the host's Media
Foundation capture already reports in process.

### Before and after, as a protected app observes it

| | Before | After |
|---|---|---|
| `getOutputMinFrameDuration` per size | the guest's `Device` had no durations | the same value as in process (the devices track requires 640x480 33333334, 320x240 33333334 for the test camera) |
| `CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES` | not derived from the device's rates | the same ranges as in process (the devices track requires `[[15, 30], [30, 30]]` for the test camera) |
| `CONTROL_AE_TARGET_FPS_RANGE` in a request | `WindowsCamera.setFrameRate` got `E_NOTIMPL`; the device rate never changed | the host's capture runs `Capture::SetRate`; the result's HRESULT, reachability and the new frame duration come back |
| frame duration at open | unknown (0); `SENSOR_FRAME_DURATION` in results fell back to `CameraService.FRAME_DURATION_NS` (33333333) whatever the device ran at | the duration the host's capture was configured at, then the one each rate change reports; unknown stays 0 (and results keep that fallback, unchanged) |

Unprotected processes and the broker host's own capture are unchanged.

### Changes (`compat/devices/brokered_camera.cc`)

Wire format, version 1 (before):

```
list  host->guest: status text, u32 devices; per device: id, name, u8 autofocus, u32 sizes, {i32 w, i32 h} x sizes
open  guest->host: {i32 w, i32 h}, id, attribution(102)
      host->guest: OpenReply{HRESULT, i32 w, i32 h}; guest->host: ACK
commands: 1 read, 3 focus, 4 close
```

Version 2 (after):

```
list  host->guest: u32 version, status text, u32 devices; per device: id, name, u8 autofocus, u32 sizes;
      per size: i32 w, i32 h, i64 min frame duration ns, u32 rates (<= 64), i64 duration x rates
open  guest->host: u32 version, {i32 w, i32 h}, id, attribution(102)
      host->guest: u32 version, OpenReply{HRESULT, i32 w, i32 h}, i64 configured frame duration ns; guest->host: ACK
commands: 1 read, 3 focus, 4 close, 5 rate: guest->host i32 max fps; host->guest HRESULT, u8 reachable, i64 frame duration ns
```

1. **List.** Each size carries its minimum frame duration and its frame durations (at most
   64 per size; a device offering more keeps its fastest). Sizes the host leaves out (not
   NV12) take their rates with them, so rates stay aligned with sizes. The guest refuses the
   whole list (fails closed, as it already does for a bad size) unless every size's rates
   are positive, fastest first and distinct, the minimum equals the fastest rate (or is 0
   with no rate stated, the in-process meaning of "unknown"), and the count is within the
   bound. These are the invariants `SetModes` in `camera_mf.cc` produces in process.
2. **Open.** The reply carries the host capture's configured `frame_duration_ns`; the guest
   refuses a negative one.
3. **Rate.** `BrokerCapture` overrides `SetRate`. The host runs `Capture::SetRate` on the
   revocable capture inside its single command loop, so it is serialized with reads the way
   `jni_read_mutex` serializes them in process (and the guest's own exchange mutex
   serializes the pipe). The same admission check as reads and focus runs before and after;
   a revoked grant ends the session without calling `SetRate`. The real HRESULT,
   `reachable` and the duration the capture then runs at come back, so a failed change
   reports its HRESULT and the rate the capture kept.
4. **Version.** The list and both directions of the open start with `0x47430002`. A
   version-1 guest reads it as a status length above `kMaxText` and a version-1 host as a
   frame width above 32768, and both already refuse those; a version-2 guest reports
   `HRESULT_FROM_WIN32(ERROR_REVISION_MISMATCH)` (1306, "Indicates two revision levels are
   incompatible", [MicrosoftDocs/win32](https://github.com/MicrosoftDocs/win32/blob/docs/desktop-src/Debug/system-error-codes--1300-1699-.md))
   when the host speaks another version, and a version-2 host answers a mismatched open with
   its own version and opens nothing.

Truthfulness: no rate is reported that Windows did not state; unknown stays 0; a failed
`SetRate` returns its real HRESULT.

### Tests

- `tools/test_camera_broker_rates.py` + `tests/devices/camera_broker/`: the unchanged guest
  and host halves of `brokered_camera.cc` (two translation units, one with
  `GESHER_CAMERA_BROKER_HOST`) over a real pipe, with Media Foundation replaced by devices
  and captures whose rates the test sets. On Linux the pipe is a socketpair behind a
  test-only `<windows.h>` stand-in (`posix_win32/windows.h`, PIPE_NOWAIT semantics as
  documented); on Windows the same sources build with `cl` over a real named pipe.
  Scripted peers write the wire by hand for malformed lists and version-1 peers.
  `--source-ref upstream/main` is the negative control.
- CI: Linux `media` group runs it with ASan/UBSan; `windows-host-contracts` builds it with
  `cl /nologo /std:c++17 /EHsc /W4 /WX` and runs it.
- `tests/windows/tracks/58-devices.ps1`: devices.apk runs once more on a device started
  with `GESHER_SANDBOX=appcontainer`, so the test camera is reached through the broker,
  and must show `CameraTestCheck`'s lines (including `0 min frame durations 640x480
  33333334, 320x240 33333334, AE target FPS ranges [[15, 30], [30, 30]]`) and the open's
  `frame duration 33333334 ns`. The app's log is cleared first so the unprotected run's
  lines cannot satisfy it.

### Validation (real output)

Before (production files from `upstream/main` 9f885314, test from this branch):

```
$ python3 tools/test_camera_broker_rates.py --sanitize --source-ref upstream/main
PASS  list: the guest receives the host's device, sizes and autofocus
FAIL  list: each size's minimum frame duration crosses the broker (0 stays unknown)
FAIL  list: each size's frame durations cross the broker, fastest first
FAIL  list: a size the host leaves out takes its rates with it
FAIL  list: a size's rates are bounded, fastest kept
FAIL  guest validation: a well-formed rate list is accepted (control)
PASS  guest validation: a zero frame duration is refused
PASS  guest validation: a negative frame duration is refused
PASS  guest validation: rates not fastest first are refused
PASS  guest validation: a repeated rate is refused
PASS  guest validation: a minimum other than the fastest rate is refused
PASS  guest validation: a minimum without rates is refused
PASS  guest validation: rates without a minimum are refused
PASS  guest validation: a negative unknown minimum is refused
PASS  guest validation: more rates than one size may carry are refused
FAIL  version: the guest refuses a version-1 host's device list: 1 devices, status "old host"
FAIL  open: the configured frame duration crosses the broker: 0x00000000, frame duration 0
PASS  open: a rate Windows does not state stays unknown (0)
FAIL  rate: SetRate(15) reaches the host capture and returns its new frame duration: 0x80004001, host saw 0 fps, duration 0
PASS  rate: frames keep coming after a rate change
FAIL  rate: an unreachable target reports reachable false and the slowest rate
FAIL  rate: a failed SetRate returns the host's HRESULT and keeps the rate it had: 0x80004001, duration 0
PASS  rate: the capture still reads after a failure
FAIL  rate: rate changes and reads from two threads are serialized on the host capture
PASS  rate: a revoked camera grant stops SetRate before it reaches the device
PASS  open: a negative frame duration in the reply is refused
FAIL  version: the guest refuses a version-1 host's open reply (ERROR_REVISION_MISMATCH): 0x80070057
FAIL  version: the host refuses a version-1 open request without opening the camera: 1 opens, first word 0x00040200
FAIL camera broker rates: 13 failed
```

After (8e35c4e0):

```
$ python3 tools/test_camera_broker_rates.py --sanitize
PASS  list: the guest receives the host's device, sizes and autofocus
PASS  list: each size's minimum frame duration crosses the broker (0 stays unknown)
PASS  list: each size's frame durations cross the broker, fastest first
PASS  list: a size the host leaves out takes its rates with it
PASS  list: a size's rates are bounded, fastest kept
PASS  guest validation: a well-formed rate list is accepted (control)
PASS  guest validation: a zero frame duration is refused
PASS  guest validation: a negative frame duration is refused
PASS  guest validation: rates not fastest first are refused
PASS  guest validation: a repeated rate is refused
PASS  guest validation: a minimum other than the fastest rate is refused
PASS  guest validation: a minimum without rates is refused
PASS  guest validation: rates without a minimum are refused
PASS  guest validation: a negative unknown minimum is refused
PASS  guest validation: more rates than one size may carry are refused
PASS  version: the guest refuses a version-1 host's device list
PASS  open: the configured frame duration crosses the broker
PASS  open: a rate Windows does not state stays unknown (0)
PASS  rate: SetRate(15) reaches the host capture and returns its new frame duration
PASS  rate: frames keep coming after a rate change
PASS  rate: an unreachable target reports reachable false and the slowest rate
PASS  rate: a failed SetRate returns the host's HRESULT and keeps the rate it had
PASS  rate: the capture still reads after a failure
PASS  rate: rate changes and reads from two threads are serialized on the host capture
PASS  rate: a revoked camera grant stops SetRate before it reaches the device
PASS  open: a negative frame duration in the reply is refused
PASS  version: the guest refuses a version-1 host's open reply (ERROR_REVISION_MISMATCH)
PASS  version: the host refuses a version-1 open request without opening the camera
PASS camera broker rates: 0 failed
```

Also run here:
- `CXX=clang++ python3 tools/test_camera_broker_rates.py`: `PASS camera broker rates: 0 failed`
- g++ `-fsanitize=thread` build of the same test: 0 ThreadSanitizer reports, `PASS camera broker rates: 0 failed`
- llvm-mingw 20261006 (`x86_64-w64-mingw32-clang++ -std=c++17 -Wall -Wextra -Werror`): the test links
- llvm-mingw `-std=c++20 -Wall -Wextra -Werror` with the project's compile definitions:
  `brokered_camera.cc` builds as guest and as host (`GESHER_CAMERA_BROKER_HOST=1`)
- `tools/ci/test_select_pr_jobs.py`: OK; `58-devices.ps1` parses with PowerShell 7.4 (0 errors)

Windows CI (fork): workflow_dispatch runs of `ci.yml`, step "Camera frame rates through the protected camera broker (#785)" in `windows-host-contracts`:
- fix branch, run 49542706807 (8e35c4e0): windows-2022 and windows-2025 both succeed (`cl /W4 /WX` build, `PASS camera broker rates: 0 failed`).
- test-only branch, run 49542710867 (20fd1dda): windows-2022 fails in that step with the same 13 FAIL lines as on Linux (`FAIL camera broker rates: 13 failed`), over a real Windows named pipe.
- @@REST@@

### Not verified

- No physical camera: neither the host test nor CI has one. The rates of a real webcam
  through the broker are in HUMAN_TEST.md.
- The protected run in `58-devices.ps1` was not run here (no Windows). It assumes the
  devices.apk CAMERA grant made earlier in the track persists across the device restart.
- The `cl /W4 /WX` build and the Windows named-pipe run depend on the fork's
  `windows-host-contracts` job (see above); they were not run locally.
- Mixed versions were exercised with scripted version-1 peers, not with an old binderd.
  A real version-1 host given a version-2 open request misreads the rest of the request
  and fails only at its 5 s exchange deadline; the guest then reports `E_ABORT`, not
  `ERROR_REVISION_MISMATCH` (it still fails closed).
- Follow-up question, not changed here: the comment above `kOpenMfDevice` says the
  private success values keep the open reply "byte-compatible with older peers", and
  `ParseOpenBackend` still accepts a legacy `S_OK`. With the version bump a version-2 host
  never sends `S_OK`; should that path go in a separate change?
