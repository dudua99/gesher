# Passkeys: Android Credential Manager over Windows Hello (webauthn.dll)

Branch `feat/passkeys-webauthn`, based on `upstream/main`. Topic for notes branch: `passkeys`.

## Goal
`CredentialManager.createCredential(CreatePublicKeyCredentialRequest)` and
`getCredential(GetPublicKeyCredentialOption)` (framework `android.credentials` and
`androidx.credentials`, which uses the framework service on API 34+) produce real WebAuthn
responses signed by the Windows platform authenticator (Windows Hello) or whatever authenticator
the user picks in Windows' own WebAuthn UI (security key, phone).

## Find out first
- What Gesher has for the `credential` service (`ICredentialManager`) on upstream main and what
  apps observe today. How AOSP dispatches: `CredentialManagerService` ->
  `CredentialProviderService` implementations (there is no built-in passkey provider in AOSP).
  Decide where the Windows bridge sits (a Gesher system credential provider is the likely
  shape) and quote the AOSP contract you implement.
- `webauthn.h` (microsoft/webauthn on GitHub): `WebAuthNGetApiVersionNumber`,
  `WebAuthNIsUserVerifyingPlatformAuthenticatorAvailable`, `WebAuthNAuthenticatorMakeCredential`,
  `WebAuthNAuthenticatorGetAssertion` (both take the owner HWND), `WebAuthNGetCancellationId`,
  `WebAuthNCancelCurrentOperation`, `WebAuthNGetPlatformCredentialList`,
  `WebAuthNDeletePlatformCredential`, the versioned option structs, `WebAuthNGetErrorName`.

## Truthfulness and security requirements
- The caller supplies `clientDataJSON` to webauthn.dll. Build it as Android providers do for
  apps: `origin` = `android:apk-key-hash:<base64url SHA-256 of the app's signing certificate>`,
  with the request's challenge and type. Never let an app choose its origin (the privileged
  `setOrigin` path needs `CREDENTIAL_MANAGER_SET_ORIGIN` plus an allowlist on Android: answer
  with the Android-defined error for now).
- RP ID binding: verify Digital Asset Links
  (`https://<rpId>/.well-known/assetlinks.json` grants `delegate_permission/common.get_login_creds`
  to this package and certificate fingerprint) before any credential operation, as Android
  credential providers do. Fetch through the network path Gesher apps use (Windows proxy and
  trust store). A failed or missing association ends with the Android-defined security error.
- The owner window is the calling app's foreground window (same rule as
  `compat/devices/hello_win.cc` on fork branch `feat/biometric-hello-native`).
- Results map exactly: success -> `registrationResponseJson` / `authenticationResponseJson`
  (W3C WebAuthn JSON serialization, base64url), user cancel (`NotAllowedError`/`NTE_USER_CANCELLED`)
  -> `CreateCredentialCancellationException` / `GetCredentialCancellationException`, no
  matching credential -> `NoCredentialException`, no authenticator ->
  `CreateCredentialNoCreateOptionException`, others -> the DOM-error mapped exceptions
  androidx defines. Nothing is reported that Windows did not return.
- No password/federated credentials in this slice; they return the Android no-provider answers.

## Deliver
- Java: the credential service/provider path, JSON request parsing and response serialization,
  asset-links verifier (injectable fetcher), error mapping.
- Native: `compat/devices/webauthn_win.{h,cc}` (load `webauthn.dll` at run time, as other device
  natives look up their DLLs; version-gate struct fields by `WebAuthNGetApiVersionNumber`) + JNI.
- Java host contracts with an isolated test authenticator backend and a local test server for
  asset links: mapping both ways, security refusals, cancellation, concurrent requests.
- Windows host test without UI: API version, platform-authenticator availability, platform
  credential list for a random RP ID is empty, cancellation id round trip.
- Manual probe `tests/credentials/webauthn_probe.cc`: make a credential for RP
  `gesher-test.example` with Windows Hello, get an assertion for it, verify the assertion
  signature with the returned COSE public key inside the probe, then delete the credential.
  `HUMAN_TEST.md` with expected output.
- `docs/passkeys.md` + ADR if a decision needs recording.
