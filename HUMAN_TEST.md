# Human test: refactor/gesher-jni-header

No behavior change, so the test is that nothing moved. On the Windows 11 Pro
machine (build 26300) with the full llvm-mingw Gesher build in WSL.

1. In WSL, check out `refactor/gesher-jni-header` and build as for a release
   (the same commands as for `main`). Expected: the build succeeds with no new
   warnings (`-Werror` is on for `framework_runtime`).
2. Static checks:
   `python3 tools/check_jni_registrations.py` prints `0 problems`;
   `python3 -m unittest discover -s tools/tests -p test_check_jni_registrations.py`
   prints `OK` (19 tests).
3. Start Gesher on the Windows machine and exercise each touched native table once:
   - Print: print a PDF from an app to "Microsoft Print to PDF"; the printer list
     and the dialog show the six printers, the default is "Microsoft Print to PDF".
   - Speech: open text-to-speech settings; voice list includes "Microsoft Asaf"
     (Hebrew); "Play" speaks.
   - Speech recognition: the recognizer list is non-empty and a short dictation works.
   - Windows Hello: an app that asks for a biometric prompt shows the Windows
     Hello dialog (PIN or fingerprint); cancel returns to the app.
   - Passkeys (WebAuthn): sign in at a test relying party with the platform
     authenticator.
   - Bluetooth: the adapter list and a scan for devices behave as on `main`.
   - Camera and sensors: a camera app shows the PC camera; the accelerometer
     reports gravity only.
4. Expected: every step behaves exactly as on `main`; any difference is a bug in
   this PR.

No UI was added, so no screenshots are needed.
