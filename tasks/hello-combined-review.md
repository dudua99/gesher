# Windows Hello: review follow-ups on #470 and #471, and the combined head

Upstream PRs: #470 (`feat/hello-device-credential`, phase 2b) and #471
(`feat/hello-keystore-binding`, phase 3), both stacked on #366. Reviewer comment on issue #339:

> #470 wires credential state and confirmation into the Android-facing services. Its temporary
> Windows Hello busy state still needs to preserve the distinction between an enrolled
> credential and a prompt that cannot start right now. #471 adds key authorization, but its
> current head still uses the unsecured trust implementation from #366. Before enabling
> auth-bound keys, review the combined head and run key creation, credential verification and
> subsequent key use through ART on Windows.

## 1. #470: busy is not "no credential" (fix on `feat/hello-device-credential`)
Windows' `UserConsentVerifierAvailability.DeviceBusy` (and a transient FAILED query) means a
credential exists but a prompt cannot start now. Make sure it never flips `isDeviceSecure`,
`isKeyguardSecure`, `canAuthenticate(DEVICE_CREDENTIAL)` or `FEATURE_SECURE_LOCK_SCREEN` to
"no credential" (`BIOMETRIC_ERROR_NONE_ENROLLED` / `NO_DEVICE_CREDENTIAL`); a prompt attempted
while busy ends with the AOSP error for a temporarily unavailable authenticator
(`BIOMETRIC_ERROR_HW_UNAVAILABLE`, check and quote AOSP for credential prompts). Keep the last
known enrolled state across a busy reading; decide (and document in ADR 0091) how long it is
trusted. Regression test first, then fix. Push.

## 2. Combined head (new branch `feat/hello-combined`)
Create `feat/hello-combined` from `feat/hello-keystore-binding` and merge
`feat/hello-device-credential` into it (merge commits only). Resolve conflicts so that
auth-bound key generation and use consult the real `DeviceCredential` availability from 2b, not
the unsecured `TrustService` of #366. Run all host suites of both branches on the combined
head. This branch is for validation and for the maintainers to review the combination; it is
not a PR by itself.

## 3. End to end on ART (what CI and a human can run)
Add a test app fixture (follow `tests/apps/*` and the `tests/windows/tracks/61-hello-credential.ps1`
track added in #470) that: generates an AndroidKeyStore AES key with
`setUserAuthenticationParameters(0, AUTH_DEVICE_CREDENTIAL)`, tries to use it without
authentication (expects `UserNotAuthenticatedException`), runs `BiometricPrompt` with
`DEVICE_CREDENTIAL` + `CryptoObject(cipher)`, uses the cipher after success, and also a
time-bound key (timeout 30 s) used after a confirm-credential. On CI runners (no Hello) the
track asserts the truthful unavailable results (key generation refused as Android does without
a secure lock screen). Add `HUMAN_TEST.md` steps for a machine with Hello: the human enters the
PIN when prompted; give the exact commands for the WSL llvm-mingw build of the combined branch
(`gesher-env/wsl-build.sh` style: cmake with `-DGESHER_VERIFY_STANDALONE_LOCAL=ON`) and for
running the fixture app through `gesher-app` on Windows.

Replies: `notes/hello-combined-pr` with `REPLY_339.md` (short: what changed for busy, the
combined branch head, what the ART track checks, what is still not verified) and
`HUMAN_TEST.md`.
