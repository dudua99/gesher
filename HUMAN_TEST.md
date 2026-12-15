# HUMAN_TEST: camera frame rates through the protected camera broker (#785)

Branch `fix/camera-broker-rates` (head 08377f63, fix in 8e35c4e0); the test-only branch is
`ci/camera-broker-rates-test-only` (caef58fc). No UI is added, so there are no screenshots.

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

## 3. Real cameras from a protected app (installed runtime)

CI cannot start a full app in an AppContainer (see PR_BODY, "Protected full-app run in
CI"), so this is the only end-to-end check of the protected path. It uses the installed
protected runtime (the installed Gesher), built from this branch, and compares it with
the same app in the dev tree without isolation. `GESHER_CAMERA_TEST` must NOT be set.

1. Unprotected reference, from the WSL build output dir on Windows, device shut down:
   ```
   Remove-Item Env:GESHER_SANDBOX, Env:GESHER_CAMERA_TEST -ErrorAction SilentlyContinue
   .\dalvikvm.exe <the same -Xbootclasspath/-Ximage options as 58-devices.ps1> com.gesher.app.Launcher launch <devices.apk> --keep-task
   ```
   Copy the lines `camera: <id> min frame durations ..., AE target FPS ranges [...]` and
   `camera <id> (<name>) capturing at WxH, frame duration N ns` (search
   `logs\com.gesher.devices.log` and `logs\system_server.log`).
2. Install the Setup built from `fix/camera-broker-rates` (replacing the installed
   Gesher, wherever it is installed). From a PowerShell prompt, using the installed
   `gesher-app` command (docs/sandbox.md, "Installed device commands"), with the output redirected so that the launcher
   streams the app's log (docs/installer.md):
   ```
   gesher-app <devices.apk> *>&1 | Tee-Object C:\Temp\devices-protected.txt
   ```
   Allow the camera when asked. The app runs in its own AppContainer (docs/sandbox.md:
   the installed launcher uses the machine protected runtime), so its camera goes through
   the broker.
3. Expected: in `C:\Temp\devices-protected.txt` the `min frame durations` and
   `AE target FPS ranges` line is identical to step 1 for the same camera (before this
   fix: no durations, ranges not derived from the camera), and the open reports the same
   `frame duration N ns` (before: unknown).
4. Rate selection: any protected app that sets `CONTROL_AE_TARGET_FPS_RANGE` to a range
   whose upper bound is below the camera's fastest rate (e.g. `[15, 15]` on a 30 fps camera)
   should now see `SENSOR_FRAME_DURATION` in its results change to that rate's duration
   (66666667 ns for 15 fps; before this fix protected results always showed 33333333,
   Gesher's fallback for an unknown duration). A failed change is logged as
   `camera <id>: selecting 15 fps: HRESULT 0x........` with Windows' real HRESULT; before
   this fix every protected request returned E_NOTIMPL.
5. devices.apk reports the last camera in Windows' list; to compare the face camera and
   the integrated camera both, use any Camera2 app that lists every camera's
   characteristics, in both runs.

## 4. Devices track still green (regression)

```
pwsh tests/windows/run-tests.ps1 -Dir <build output dir> -Shard services
```

Expected: the existing `devices: camera (single process)` and `(Gesher device)` lines PASS
(the track is unchanged from main).

Please paste back: the step 1 and step 2 lines of section 3 for each camera, and any FAIL
line from section 4.
