# Windows Hello, round 4: #470 busy semantics as the reviewer asked, #471 on the combined head

Upstream PRs: #470 (`feat/hello-device-credential`, head `cd1aa93e`) and #471
(`feat/hello-keystore-binding`, head `b6703830`). Combined head: `feat/hello-combined` (`471ccf5e`).
Read `notes/hello-combined-pr` (REPLY_339.md, HUMAN_TEST.md) first: it says what is done.

## 1. #470: busy never changes what is known (fix on `feat/hello-device-credential`)
Reviewer's P2 on `DeviceCredential.java:107`, verbatim:
> Separate verified enrollment from temporary prompt readiness. If Windows reports DeviceBusy during
> startup, this capability decision stays false until Gesher restarts, even after Windows returns
> Available. Once enabled, a later busy response can also make an enrolled device report
> `isDeviceSecure() == false` and make credential authentication look unenrolled. Treat transient
> busy as temporary prompt unavailability, and test recovery both at boot and after an available
> response.

`cd1aa93e` still contradicts this in two places. Decisions (made by the owner, do not reopen):
- **No time bound.** Remove `BUSY_TRUST_MS` (10 minutes). `DeviceBusy` or a failed query never
  changes the remembered enrollment; only a definite Windows answer does. A busy or failed reading
  only means "a prompt cannot start now" (`HW_UNAVAILABLE` for a prompt, as `cd1aa93e` already does).
- **Recovery at boot.** If Windows is busy (or the query fails) at system-server start, enrollment is
  unknown, not "no credential". `FEATURE_SECURE_LOCK_SCREEN`, `isDeviceSecure`, `isKeyguardSecure`
  and `canAuthenticate(DEVICE_CREDENTIAL)` must follow the first definite answer that arrives later,
  without a restart. Find how Gesher answers `hasSystemFeature` / `getSystemAvailableFeatures` for
  this feature and make it reflect the current definite state (if the feature list is computed once,
  re-query on the next call while the state is unknown). While unknown, answer what Android answers
  when it cannot tell (check AOSP: `LockSettingsService` / `KeyguardManager.isDeviceSecure` read the
  stored credential type; state and quote what you chose).
- Update ADR 0091 decisions 7 and 8 to match (remove the 10-minute bound and the 3x250 ms boot
  retry if it is no longer needed).
Regression tests first (they must fail on `cd1aa93e`): busy at boot then Available -> secure and the
feature present without restart; Available then busy for longer than 10 minutes (fake clock) ->
still secure; NotConfiguredForUser then busy -> still not secure; failed query treated like busy.
Then the fix. Run the whole auth suite. Push.

## 2. Combined head and #471
Merge the new `feat/hello-device-credential` into `feat/hello-combined` (merge commit), resolve,
run `test_auth_service_contracts.py` and `test_keystore_auth_contracts.py`, push.
Then bring #471 onto the combined head: `feat/hello-keystore-binding` is an ancestor of
`feat/hello-combined`, so `git checkout feat/hello-keystore-binding && git merge --ff-only
feat/hello-combined && git push origin feat/hello-keystore-binding` (fast-forward, never force).
If `--ff-only` refuses, stop and say why; do not rewrite anything.
This answers #471's merge blocker ("keep creation unavailable until credential confirmation is
integrated"): on this head auth-bound key creation requires `DeviceCredential.available()`.

## 3. Replies (`notes/hello-combined-pr`, update in place, new commit)
- `REPLY_470.md`: short reply to the P2 above: what was wrong in the first fix, what changed now,
  SHAs, test counts before/after, not verified.
- `REPLY_471.md`: short reply to the merge blocker on `Services.java:320`: #471's head is now the
  combined head (stacked on #470), what gates creation and CryptoObject prompts, the ART track
  (`tests/windows/tracks/62-hello-keys.ps1`), SHAs, counts, not verified.
- `PR_BODY_471_STACK.md`: the paragraph to put at the top of #471's body: "Stacked on #470 (which
  is stacked on #366); review only the commits after <sha>."
- Update `REPLY_339.md` for the new busy semantics (no 10-minute bound).

> **Superseded (2026-11-25):** maintainers took over the Windows Hello integration on #475 (`codex/windows-hello-credential-integration`). Do not run this task.
