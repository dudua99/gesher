# AndroidKeyStore behind a service boundary (phase A of the Windows Hello keystore redesign)

## Why
The maintainer (palmoni5) closed #471 (`feat/hello-keystore-binding`). Read the whole review first:
`gh api repos/gesher-runtime/gesher/pulls/471/reviews` (last review, 2026-11-24T17:27:58Z) or ask
nothing and use this summary of the four P1 blockers:
1. Protected key material is exported to the application (`KeystoreAuthorizationService.RELEASE` /
   `FINISH` serialize raw key material; the app rebuilds `SecretKeySpec` / PKCS#8). Android's
   Keystore contract (https://developer.android.com/privacy-and-security/keystore#ExtractionPrevention)
   keeps key material and use enforcement outside the app process. "Move key generation/storage and
   cryptographic operations behind the service boundary, return opaque handles and operation
   results, and bind the stored authorizations to the caller."
2. Cancellation does not revoke authorization locally (a success arriving after cancel still
   unlocks).
3. The shipped credential path cannot authorize the keys it creates (fixed on `feat/hello-combined`).
4. AES-GCM can reuse an IV: a second `doFinal()` without re-init must fail, as AOSP's
   `AndroidKeyStoreAuthenticatedAESCipherSpi` (`mIvHasBeenUsed`) does.
Also: `engineDoFinal(..., output, ...)` must not consume the operation before a ShortBufferException;
`KeyBoundHello.Chain` cancellation-handle race; `hello_key_probe.cc` data race.
The maintainer: "The first blocker requires a substantial service/provider redesign."

Upstream today: `app/java/com/gesher/app/AndroidKeyStore.java` (commit 32e38def) is an in-app JCA
provider with plain software keys in the app's data dir (`.gesher-keystore`), no enforcement.

## This task: phase A only (no user authentication yet)
Build the service boundary that phase B (Windows Hello authorization) will sit on. One PR.
1. **Overlap first** (RULES.md): upstream PRs/issues/branches touching keystore, AndroidKeyStore,
   keystore2, KeyMint. Stop and report if a maintainer is on it.
2. **Design from AOSP** (android-16.0.0_r4 via msft-mirror-aosp): keystore2's
   `IKeystoreService` / `IKeystoreSecurityLevel` / `IKeystoreOperation` and the framework's
   `android.security.keystore2.AndroidKeyStore*Spi` classes. Decide and record in a new ADR
   (next free number: check every fork branch's docs/decisions, 0091–0093 are taken) whether Gesher
   serves the real keystore2 AIDL to AOSP's own provider, or a Gesher service behind the existing
   `com.gesher.app.AndroidKeyStore` provider. Prefer the one that keeps AOSP's provider-side
   semantics with the least Gesher code; quote the AOSP files you rely on.
3. **Behavior:** key generation, import, storage, listing, deletion, certificates and every
   cryptographic operation (Cipher AES GCM/CBC/CTR/ECB, RSA; Signature RSA/EC; Mac HMAC) happen in
   the system server. The app holds only opaque key objects (`getEncoded()` null) and operation
   handles. Keys are namespaced per caller uid (Binder caller identity, never a parameter).
   Enforce what KeyMint enforces without user auth: purposes, block modes, paddings, digests,
   randomized encryption (caller IV refused unless allowed), GCM IV single use, min MAC length,
   validity dates; error codes as keystore2 maps them to the exceptions apps see.
   Operation lifecycle: update/finish/abort, ShortBufferException without consuming state, operation
   abort on client death, a bound on concurrent operations per uid as keystore2 has (quote it).
4. **Storage:** in the system server's data dir, per uid; wrap at rest with Windows DPAPI
   (`CryptProtectData`, user scope) if a native helper exists or is small; otherwise document it as
   phase C. **Migration:** an app's existing `.gesher-keystore` keys are imported into the service
   on first use and the file is removed only after the import is durable; test it.
5. **Tests:** Java host contracts through real Binder-shaped stand-ins (follow the existing
   `tools/test_*_contracts.py` pattern): extraction impossible (no IPC returns key material; a
   hostile client calling the service directly gets no material), uid isolation, every enforced
   authorization, GCM IV reuse refused, ShortBuffer retry, client death aborts, migration, negative
   control against upstream main, and hand mutations that the suite catches. If an ART fixture is
   feasible (`tests/apps/*`, a `tests/windows/tracks/*.ps1`), add one; Windows/ART runs are done by
   the owner, so give exact steps in HUMAN_TEST.md.
6. Reuse from `feat/hello-keystore-binding` / `feat/hello-combined` only what fits the new
   boundary; phase B will add Windows Hello authorization inside the service.

Deliverables: branch `feat/keystore-service` from upstream main, test commits before
implementation, docs (`docs/keystore.md` or the existing doc) and the ADR;
`notes/keystore-service-pr` with `PR_BODY.md` (state that it answers blocker 1 of the #471 review
and is phase A) and `HUMAN_TEST.md`. Push early and often.

> **Superseded (2026-11-25):** maintainers took over the Windows Hello integration on #475 (`codex/windows-hello-credential-integration`). Do not run this task.
