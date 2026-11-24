# Real biometrics: Android fingerprint authentication over the Windows Biometric Framework

Branch `feat/winbio-fingerprint`, based on fork branch `feat/biometric-hello-native`.
Topic for notes branch: `winbio-fingerprint`. Write the ADR first and push it.

## Why
ADR 0091 maps Windows Hello's `UserConsentVerifier` to `DEVICE_CREDENTIAL` only, because it does
not say whether the PIN or a biometric was used. The Windows Biometric Framework (winbio.h) is
different: `WinBioVerify` performs an actual fingerprint match of the signed-in user against the
system sensor pool. That can be a truthful Android biometric authenticator. The test machine has
one fingerprint unit and one facial-features unit.

## Establish from Microsoft sources (quote them)
- `WinBioEnumBiometricUnits` (unit schema, capabilities, sensor subtype, pool type),
  `WinBioOpenSession` / `WinBioAsyncOpenSession` with `WINBIO_TYPE_FINGERPRINT`,
  `WINBIO_POOL_SYSTEM`, `WinBioGetLogonUser` / identity of the current user (SID),
  `WinBioEnumEnrollments`, `WinBioVerify` / `WinBioVerifyWithCallback`, `WinBioCancel`,
  `WinBioAcquireFocus` / `WinBioReleaseFocus` and the focus rules for desktop apps,
  reject details (`WINBIO_E_BAD_CAPTURE` + `WINBIO_REJECT_DETAIL`), `WINBIO_E_NO_MATCH`,
  `WINBIO_E_UNKNOWN_ID`, required privileges, behavior when the session is locked.
- Whether `WINBIO_TYPE_FACIAL_FEATURES` can be verified by an ordinary desktop process. If not,
  face stays unsupported and the ADR says so.
- Microsoft's published Windows Hello biometric requirements (FAR, anti-spoofing) versus the
  Android CDD 7.3.10 Class 2 / Class 3 requirements.

## Decide in the ADR (honestly)
- Strength: never `BIOMETRIC_STRONG` (no keystore binding, no TEE). Whether a WinBio match may be
  reported as `BIOMETRIC_WEAK` (Class 2): lay out the evidence. If the evidence does not
  support the claim, deliver the ADR, the native layer, the probe and the tests, and stop short
  of registering an authenticator; say so plainly. If it does, implement it as below and list the
  question for maintainers (issue #339).
- `FEATURE_FINGERPRINT` only when a unit exists; how a boot-static feature is derived.
- Lockout: Windows does not apply Android's lockout to WinBio client verifications, so the Android
  policy is Gesher's to implement as AOSP's fingerprint `LockoutTracker` does (quote the
  thresholds from android-16.0.0_r4); lockout reset by a credential confirmation.

## Implement (if the ADR allows)
- Native `compat/devices/winbio_win.{h,cc}` + JNI: units, enrollment state of the current user,
  an asynchronous verify with cancel, focus handling, result/reject mapping.
- Java: a fingerprint sensor registered in the auth stack (`AuthService` on this branch has no
  sensors): `BiometricManager.canAuthenticate`, `BiometricPrompt` biometric path,
  `FingerprintManager` (`fingerprint` service: `isHardwareDetected`, `hasEnrolledFingerprints`,
  `authenticate`), callbacks exactly as AOSP (`onAuthenticationHelp` with acquired messages,
  `onAuthenticationFailed` on no match, `onAuthenticationSucceeded`, errors, negative button ->
  `BIOMETRIC_ERROR_NEGATIVE_BUTTON`, user cancel -> `USER_CANCELED`).
- The biometric prompt UI: AOSP's dialog is drawn by SystemUI. Gesher needs a minimal prompt
  window owned by the app's window showing the app's title, subtitle, description, the negative
  button text and a status line ("touch the fingerprint sensor" / try again). Reuse the existing
  native dialog style in `compat/credentials`; no emojis or decorative glyphs; RTL in Hebrew;
  localize through the existing message files. The project owner reviews screenshots before any
  PR: describe in `HUMAN_TEST.md` how to capture them in Hebrew and English.
- Enrollment: `ACTION_BIOMETRIC_ENROLL` / `ACTION_FINGERPRINT_ENROLL` already open Windows
  sign-in settings (`SettingsIntents.java`); keep that.

## Tests
- Java host contracts with an isolated test sensor: availability matrix, callback ordering,
  lockout policy and reset, cancel, negative button, app death.
- Windows host test without UI: enumerate units; on CI runners there is no unit and no
  enrollment, so the truthful `NO_HARDWARE` / `NONE_ENROLLED` paths are asserted.
- Manual probe `tests/biometrics/winbio_probe.cc`: list units and the current user's
  enrollments; `verify` asks for a finger and prints match / no match / reject detail; `cancel`
  cancels after 5 s. `HUMAN_TEST.md` with expected output.
