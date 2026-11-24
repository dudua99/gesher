# Windows Hello, phase 2b: device-credential confirmation actually reaches apps

Branch `feat/hello-device-credential`, based on fork branch `feat/biometric-hello-native`
(upstream PRs #340 phase 1 and #366 phase 2 natives; ADR
`docs/decisions/0091-biometric-and-device-credential-via-windows-hello.md`; native spec
`docs/research/windows-hello-native-spec.md`). Topic for notes branch: `hello-device-credential`.

## Where things stand
- `AuthService` (IAuthService) answers a sensor-less device; a credential prompt is confirmed only
  through `WindowsHelloBackend` (`WindowsHello` + `compat/devices/hello_win.cc`, `hello_jni.cc`).
- `DeviceServices.TrustService.isDeviceSecure()` is still always false, so production never
  reaches Windows Hello. Verified on real Windows 11: `hello_probe verify` -> Verified,
  `cancel` -> Canceled, from an MTA thread, with the probe's own window as owner.
- Reviewer guidance on issue #339 (treat as requirements):
  1. Use the same real availability decision for `isDeviceSecure()`,
     `canAuthenticate(DEVICE_CREDENTIAL)` and the confirm-credential activity.
  2. A biometric-only request stays on the sensor-less path. A `CryptoObject` request stays
     unavailable until the keystore really enforces authentication (separate phase 3 branch
     `feat/hello-keystore-binding`, written in parallel: do not implement keystore work here).
  3. Microsoft lists build 22000 as the floor for
     `IUserConsentVerifierInterop::RequestVerificationForWindowAsync`: keep the credential
     unavailable below it.
  4. Verification, cancel, the owner changing while the dialog is open, and app death must be
     exercised through the actual Binder path before the feature is enabled.

## Deliver
1. One availability source (for example `DeviceCredential`): Windows Hello availability is
   `Available` and the OS build is >= 22000 (`RtlGetVersion`). Used by `TrustService`
   (`isDeviceSecure`; `isDeviceLocked` stays false: a Gesher app runs in an unlocked session),
   `KeyguardManager.isDeviceSecure/isKeyguardSecure` (find which service each calls in
   android-16.0.0_r4 and quote), `BiometricManager.canAuthenticate(DEVICE_CREDENTIAL)` and the
   combined authenticator masks exactly as AOSP `PreAuthInfo` computes them, and
   `PackageManager.FEATURE_SECURE_LOCK_SCREEN` (decide truthfully how a boot-static feature
   relates to a state the user can change in Windows; document it in the ADR).
2. `KeyguardManager.createConfirmDeviceCredentialIntent` / `ACTION_CONFIRM_DEVICE_CREDENTIAL`
   (and `ACTION_CONFIRM_FRP_CREDENTIAL` unavailable as AOSP without FRP): handled by a Gesher
   system component that runs the Windows Hello verification owned by the calling app's window and
   returns `RESULT_OK` only on Windows' `Verified`, otherwise `RESULT_CANCELED`. Follow AOSP
   Settings' `ConfirmDeviceCredentialActivity` contract (title/description extras, caller
   identity).
3. `BiometricPrompt` with `DEVICE_CREDENTIAL` (and `BIOMETRIC_* | DEVICE_CREDENTIAL`, which
   falls to the credential when no biometric exists, as AOSP) reaches Windows Hello in
   production. The prompt is started from the system-server process with the HWND of the app
   process (cross-process owner). A human will verify this on Windows; write the fallback design
   (start the call inside the app process through a Gesher-internal binder) in the ADR in case
   Windows refuses a foreign HWND, but implement the direct path.
4. Owner leaves the foreground while the dialog is open, and app death: cancel the verification
   and report as AOSP does (`BIOMETRIC_ERROR_USER_CANCELED` / session cleanup). Windows
   `RetriesExhausted` -> `BIOMETRIC_ERROR_LOCKOUT` (already mapped).
5. End-to-end fixture: a small test app under `tests/apps/` (follow the existing fixtures and the
   `tests/windows/tracks/*.ps1` scripts that run them on ART in CI) that calls
   `BiometricManager.canAuthenticate`, `BiometricPrompt` with `DEVICE_CREDENTIAL`,
   `KeyguardManager.isDeviceSecure` and the confirm-credential intent, and logs the results. On
   CI runners there is no Windows Hello: the track asserts the truthful unavailable results. A
   manual mode in `HUMAN_TEST.md` covers a machine with Hello: verify, user cancel, app cancel,
   switching to another window while the dialog is open, killing the app while it is open.
6. Do not edit `hello_win.cc` `Await`/`Cancel`/`Release` or the `Session` class in
   `WindowsHello.java`: a review fix (bounded cancel exit path, WinRT apartment on the Java
   daemon thread) is landing there on `feat/biometric-hello-native` in parallel. Before your final
   push, `git fetch origin feat/biometric-hello-native && git merge FETCH_HEAD` (merge commit).
7. Update ADR 0091 with the phase 2b decisions, and the Java host contracts
   (`tools/test_auth_service_contracts.py`) for the new availability paths.
