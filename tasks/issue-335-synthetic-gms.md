# Issue #335: stop reporting Google Play services, a Google account and tokens that do not exist

Branch `fix/synthetic-gms-truthful`, based on `upstream/main`. Topic for notes branch:
`issue-335`.

## Findings (issue #335, re-verify on current upstream main)
When microG is not installed, three separate success paths are fabricated:
1. Package: `GmsPackageSupport.createSyntheticPackageInfo` + `PackageManagerService`
   (`synthetic()`, package lookup/list) report an installed, system, Google-signed
   `com.google.android.gms` / `com.android.vending` with services and receivers that nothing
   serves (`ActiveServices.resolve` refuses to bind them).
2. Account/token: `AccountManagerService` adds `user@gesher.local` (type `com.google`,
   password `dummy_password`) and answers `getAuthToken` with `dummy_token_gesher_*`; the bundled
   client stubs `com.google.android.gms.auth.GoogleAuthUtil.getToken` and `GoogleSignInAccount`
   do the same.
3. Push: `com.google.firebase.messaging.FirebaseMessaging` (and
   `GmsService.createRegistrationIntent`, which has no callers) returns
   `fcm_token_gesher_<uuid>` in a successful task.
History: `69266fcf`, `8fa5e243`, `7882d8af`. Code comments say some were added so specific apps
(WhatsApp, Gmail) start.

## Reviewer guidance on the issue (treat as requirements)
- "The token and push paths need to report unavailable when there is no authenticator or push
  provider. The package path needs to reflect actual installation."
- "Cover upgrades as well as clean installs. A persisted device with no microG should expose no
  synthetic Google account or usable token after the change. With real microG installed, check
  that package discovery, a user-added account and token requests still route to the real
  services."

## Do
- For each path, find what Android answers on a device without Play services / without a Google
  account / without a push provider, from android-16.0.0_r4 and the public client-library
  behavior (`GoogleApiAvailability` -> `SERVICE_MISSING` when the package is absent;
  `AccountManager.getAccountsByType` empty; `getAuthToken` with no authenticator ->
  `AuthenticatorException`/error bundle; FCM `getToken` task failing with
  `SERVICE_NOT_AVAILABLE`), and implement exactly that. Quote sources.
- The bundled `com.google.*` client stubs in `app/java/com/google/**`: decide per class whether
  it should exist at all when microG is absent (an app ships its own GMS client library; check
  why Gesher carries these and what loads them) and make them truthful or remove them.
- Follow the full bug-fix procedure per path: reproduce in a host harness, failing regression
  test first, root-cause fix. One commit pair per path so maintainers can take them separately.
- Upgrade: a persisted `accounts` store containing the dummy account is cleaned on start;
  real user-added accounts are untouched. Test it.
- Real microG installed: nothing changes (tests must prove package discovery, accounts and tokens
  still route to microG; see existing microG tests and `tests/apps/microgprobe`).
- List which apps the code comments say depended on the synthetic answers, and what those apps
  will observe now (for the maintainers' decision). Do not add package-name special cases.
