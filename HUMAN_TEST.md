# HUMAN_TEST: camera frame rates through the protected camera broker (#785)

Branch `fix/camera-broker-rates` (fix at 8e35c4e0); the test-only branch is
`ci/camera-broker-rates-test-only` (20fd1dda). No UI is added, so there are no screenshots.

Machine: the owner's Windows 11 Pro (build 26300) with the face camera and the integrated
camera, MSVC 2022, and the llvm-mingw Gesher build in WSL.

## 1. Host test with MSVC (no camera needed)

In "x64 Native Tools Command Prompt for VS 2022", from the repository root on the branch:

```
cl /nologo /std:c++17 /EHsc /W4 /WX /DNOMINMAX /D_CRT_SECURE_NO_WARNINGS /D_WIN32_WINNT=0x0A00 /I tests\devices\camera_broker\standins tests\devices\camera_broker\camera_broker_rates_test.cc tests\devices\camera_broker\guest_side.cc tests\devices\camera_broker\host_side.cc /Fe:camera-broker-rates-test.exe
camera-broker-rates-test.exe
```

Expected: it compiles with no warnings, prints 28 `PASS` lines and ends with
`PASS camera broker rates: 0 failed`, exit code 0 (`echo %errorlevel%` prints 0).

Negative control: `git checkout upstream/main -- compat/devices/brokered_camera.cc`, rebuild
and run. Expected: 13 `FAIL` lines, ending `FAIL camera broker rates: 13 failed`, exit code 1.
Then `git checkout HEAD -- compat/devices/brokered_camera.cc`.

## 2. The same test cross-compiled with llvm-mingw (WSL)

```
LM=<llvm-mingw-20261006>/bin
T=tests/devices/camera_broker
$LM/x86_64-w64-mingw32-clang++ -std=c++17 -Wall -Wextra -Werror -DNOMINMAX -D_WIN32_WINNT=0x0A00 \
  -I$T/standins $T/camera_broker_rates_test.cc $T/guest_side.cc $T/host_side.cc \
  -static -o /mnt/c/Temp/camera-broker-rates-test-mingw.exe
```

Run `C:\Temp\camera-broker-rates-test-mingw.exe` from a Windows prompt. Expected: the same
28 `PASS` lines and exit code 0.

## 3. The test camera through the broker (devices track)

Build Gesher (llvm-mingw, WSL) as usual, then from PowerShell 7 on Windows:

```
pwsh tests/windows/run-tests.ps1 -Dir <build output dir> -Shard services
```

Expected, among the devices lines:

```
PASS  devices: camera (protected Gesher device): binderd runs the apps in AppContainers
PASS  devices: camera (protected Gesher device): GESHER_CAMERA_TEST's camera through Camera2: ...
PASS  devices: camera (protected Gesher device): the broker reports the configured frame duration at open
```

and the existing `devices: camera (single process)` and `(Gesher device)` lines still PASS.
If the protected camera check fails with `openCamera throws SecurityException`, the CAMERA
grant did not survive the device restart; report that (it is a track assumption, not this
fix).

## 4. Real cameras from a protected app

This shows the face camera's and the integrated camera's rates in a protected app and
compares them with the same app unprotected. `GESHER_CAMERA_TEST` must NOT be set.

1. Unprotected, for reference (from the build output dir, with the device shut down):
   ```
   Remove-Item Env:GESHER_SANDBOX, Env:GESHER_CAMERA_TEST -ErrorAction SilentlyContinue
   .\dalvikvm.exe <the same -Xbootclasspath/-Ximage options as 58-devices.ps1> com.gesher.app.Launcher launch <devices.apk> --keep-task
   ```
   Copy the lines `camera: <id> min frame durations ..., AE target FPS ranges [...]` and
   `camera <id> (<name>) capturing at WxH, frame duration N ns` (search
   `logs\com.gesher.devices.log` and `logs\system_server.log`). devices.apk reports the
   last camera in Windows' list; to compare the other camera too, use any Camera2 app
   that lists every camera's characteristics, in both runs.
2. Protected: `...Launcher shutdown`, then `$env:GESHER_SANDBOX = 'appcontainer'` and the
   same `launch` command. Check `logs\binderd.log` contains
   `GESHER_SANDBOX=appcontainer: app processes run in AppContainers`.
3. Expected: the `min frame durations` and `AE target FPS ranges` lines are identical to
   step 1 for each camera (before this fix the protected run had durations 0 and ranges not
   derived from the camera), and `capturing at ..., frame duration N ns` shows the same N
   (before: `frame duration unknown`).
4. Rate selection: any protected app that sets `CONTROL_AE_TARGET_FPS_RANGE` to a range
   whose upper bound is below the camera's fastest rate (e.g. `[15, 15]` on a 30 fps camera)
   should now see `SENSOR_FRAME_DURATION` in its results change to that rate's duration
   (66666667 ns for 15 fps; before this fix protected results always showed 33333333,
   Gesher's fallback for an unknown duration). If no rate is at or below the target,
   `system_server.log` shows `camera <id>: no rate at or below 15 fps at WxH; frame duration N ns`.
   A failed change is logged as `camera <id>: selecting 15 fps: HRESULT 0x........` with
   Windows' real HRESULT; before this fix every protected request returned E_NOTIMPL silently.

Please paste back: the output of steps 1 and 2 (last lines), the three PASS/FAIL lines of
step 3, and the two pairs of `min frame durations` / `capturing at` lines from step 4.
