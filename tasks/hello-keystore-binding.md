# Windows Hello, phase 3: AndroidKeyStore user authentication really enforced

Branch `feat/hello-keystore-binding`, based on fork branch `feat/biometric-hello-native`.
Topic for notes branch: `hello-keystore-binding`. This is the hardest and most security-sensitive
part of the Windows Hello bridge: write the ADR first, push it, then implement.

## Problem
- `app/java/com/gesher/app/AndroidKeyStore.java` is a software keystore: key material is stored
  unencrypted in the app's data directory and KeyGenParameterSpec authorizations are not enforced.
  A key created with `setUserAuthenticationRequired(true)` works without any authentication.
  That is a false security claim to the app today.
- `AuthService` therefore refuses every crypto-bound prompt (`operationId != 0` ->
  `BIOMETRIC_ERROR_HW_UNAVAILABLE`), and reviewers on issue #339 require that a `CryptoObject`
  request stays unavailable until the keystore actually enforces its authentication requirement.
- Banking apps use `BiometricPrompt.authenticate(promptInfo, CryptoObject)` with such keys.

## Design to evaluate (decide in the ADR with quoted sources, then implement)
1. **A Windows Hello-protected key per app (or per Android key).** Candidates:
   `Windows.Security.Credentials.KeyCredentialManager` (`RequestCreateAsync`, `OpenAsync`,
   `KeyCredential.RequestSignAsync`: every signature requires a Windows Hello gesture; check the
   HWND interop `IKeyCredentialManagerInterop` in `KeyCredentialManagerInterop.h`, its IID and
   minimum build, in microsoft/win32metadata), or NCrypt's "Microsoft Passport Key Storage
   Provider" (`NCRYPT_WINDOW_HANDLE_PROPERTY`, `NCRYPT_USE_CONTEXT_PROPERTY`, `NCryptSignHash` /
   `NCryptDecrypt`). Establish: algorithm (RSA-2048 PKCS#1 v1.5 SHA-256?), whether a signature
   is deterministic, TPM backing, what happens after a Windows Hello reset (key gone).
2. **Binding.** Android key material is encrypted at rest (AES-GCM) under a key-encryption key
   that can only be recovered through a fresh Windows Hello-verified operation: either
   KEK = HKDF(signature over a per-key salt and context) if and only if the signature scheme is
   deterministic, or a random KEK wrapped to the Hello key's public key and unwrapped with a
   Hello-gated private-key decrypt. Pick the cryptographically sound one. State the threat model
   honestly: software process memory, no TEE; `KeyInfo.getSecurityLevel()` stays
   `SECURITY_LEVEL_SOFTWARE`; key attestation stays unavailable.
3. **Android semantics** (quote `KeyGenParameterSpec`, `KeyProtection`, keystore2
   `AndroidKeyStore*Spi`, `UserNotAuthenticatedException`, `KeyPermanentlyInvalidatedException`):
   - time-bound keys (`setUserAuthenticationParameters(timeout > 0, types)` and the legacy
     validity duration): usable for N seconds after a successful credential confirmation;
   - per-use keys (timeout 0): each operation needs its own authorization through
     `BiometricPrompt` + `CryptoObject` (operation handle -> `operationId`);
   - a key that demands `AUTH_BIOMETRIC_STRONG` only (including legacy per-use keys) cannot be
     satisfied: Windows Hello does not say whether the PIN or a biometric was used, so it counts as
     `AUTH_DEVICE_CREDENTIAL` only. Key generation must fail exactly as Android does when no
     biometric is enrolled. Never report `BIOMETRIC_STRONG`;
   - auth-required key generation when Windows Hello is unavailable fails as Android does without
     a secure lock screen;
   - `setInvalidatedByBiometricEnrollment`: Windows enrollment changes are not observable;
     decide truthfully (a Windows Hello reset, which destroys the Hello key, is observable and
     must surface as `KeyPermanentlyInvalidatedException`).
4. **`CryptoObject` plumbing.** `BiometricPrompt.CryptoObject.getOpId()` goes through
   `AndroidKeyStoreProvider.getKeyStoreOperationHandle`, which expects the Cipher/Signature/Mac
   SPI to be a `KeyStoreCryptoOperation`. Gesher's provider hands out plain keys used by other
   providers' SPIs. Work out the minimum needed so auth-bound keys get operation handles (own SPI
   wrappers for auth-bound keys only) and non-auth keys keep working unchanged.
5. **`AuthService`.** Keep changes minimal and isolated to the `operationId != 0` path: a
   crypto-bound credential prompt runs the Hello-gated key operation (the Windows Hello UI shown
   for it is the confirmation; do not prompt twice), and reports success only when the key
   operation was authorized. Phase 2b (`feat/hello-device-credential`, in parallel) owns trust,
   keyguard and the confirm-credential activity: do not duplicate it.
6. **Migration.** Keys created as auth-required before this change are stored unencrypted. Decide
   and document how they become enforced on upgrade without silently losing user data.

## Deliver
- `docs/decisions/00NN-keystore-user-authentication-via-windows-hello.md` (next free number).
- `compat/devices/hello_key_win.{h,cc}` + JNI + Java backend interface (`create()` returns null
  without natives), following `hello_win.cc` and the bridge kit's `winrt_await.h`.
- Java host contracts with an isolated test key backend: wrap/unwrap, timeouts, per-operation
  authorization, the Android exceptions, invalidation after a Hello reset, migration,
  non-auth keys unchanged.
- Windows host test without UI (`IsSupportedAsync`; opening a key that does not exist reports
  not found; creation needs UI so it is not in CI).
- Manual probe `tests/biometrics/hello_key_probe.cc`: create a key (Hello prompt), run the
  Hello-gated operation twice and print whether the outputs are identical, wrap/unwrap a test
  secret, delete the key. `HUMAN_TEST.md` with expected output.
