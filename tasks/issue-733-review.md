# Review on gesher-runtime/gesher#862 (copied verbatim, 2026-12-15T19:11Z)

Cloud sessions cannot read the upstream API (a repository named gesher is already attached).
This is the full text of the review and the comments that follow it.

## Review by palmoni5, CHANGES_REQUESTED, 2026-12-15T15:40:55Z

Reviewed commit: `ae1e5ce4165820802513fca1c5d7cbf72a71c8d9` (full diff and affected bind/connect/accept, broker and lifetime paths, following CONTRIBUTING.md).

**Not ready for approval.** The maintainer has now decided: keep one shared abstract namespace per Gesher environment, as on Android, with authorization and isolation enforced when connecting. A separate namespace per app is not the approved behavior; applications competing for the same name must observe the same binding.

The independent QA also found:

- **Security blocker:** `AbstractScope` in `compat/posix/src/socket.cc` lazily reads mutable package/TEMP values. Guest code can change those before first use. Authorization must use frozen launch identity.
- Accepted non-managed sockets lose their public `abstract_local` name and expose the backing Windows path through `getsockname`.
- A failed abstract connect can leave `abstract_peer` set across a later pathname connection.
- The protected runtime's long TEMP path depends on optional 8.3 names; the installed AppContainer path has no demonstrated successful production test.
- The reservation ends with the binding process, rather than the last open socket reference. A listener surviving through fork/exec/SCM_RIGHTS can therefore lose its name while still alive.

I am preparing fixes for the first three concrete bugs. Those alone do not satisfy the shared-namespace decision or resolve lifetime/path constraints. The broker and authorization design needs actual Windows protected-runtime coverage before merging.

Validation: independent host regressions passed (named receive 58 checks; socket control 481 checks), and strict Windows cross-compilation of the helper/test passed. Existing fork CI is green on this SHA, but does not establish protected cross-process/cross-app behavior or transfer lifetime. No automerge label until the implementation and independent QA satisfy these requirements.


## Comment by palmoni5, 2026-12-15T15:50:57Z

Pushed `2d8e46a7f6e3b9c8e0946777a85652c152ae7dc1` after independent strict QA approved these three focused fixes for partial publication:

- Freeze launch package/data/TEMP before guest code instead of reading mutable namespace authority lazily.
- Preserve the listener's complete public abstract name on non-managed accepted sockets.
- Avoid retaining the attempted abstract peer after a refused connection and a later pathname connection.

Independent host validation: named receive **74/0**, socket control **481/0**, four sensitivity mutations detected, strict Windows cross-compilation of the production files and new Windows test passed. The added production Windows `storage_policy_host_test` coverage has **not yet run**; it must pass in CI. Host fixtures are not AppContainer execution.

**This is partial progress, not approval of the PR.** The maintainer chose one shared namespace per Gesher environment with enforced permissions/isolation. The current per-app namespace, dependence on 8.3 paths, and reservation/name lifetime across process transfer still need redesign. The review remains request-changes and there is no automerge label. Also retain the QA-noted concurrent publication windows for connect/accept in that redesign. Refs #733; the DevTools bridge and full issue are not fixed here.


## Comment by palmoni5, 2026-12-15T15:52:35Z

The architecture follow-up confirms this cannot safely be reduced to changing the hash key or making the TEMP directory shared. That would not enforce cross-app authorization and would retain the wrong process-owned lifetime.

A concrete redesign should:

1. Keep the logical name registry in the trusted per-environment broker, using authenticated launch identity (and trusted SDK/policy data where the Android access rules require it). Bind collisions must remain global; denied connects must remain denied rather than silently selecting a different namespace.
2. Release a name through the broker's existing last-external-capability collection/retirement machinery, including transferred/in-flight descriptors and process death.
3. For the protected runtime, extend the existing local relay/listener transport. `ManagedUnixAvailable()` currently excludes protected endpoints, so the unprotected managed pathname path alone is insufficient. Avoid raw guest-supplied native paths and optional 8.3 names.
4. Return canonical public names and authenticated peer credentials after accept/fork/exec/SCM_RIGHTS. Verify collisions between two protected apps, allowed same-identity connections, denied connections, last-reference release, binary names and listener readiness on real Windows.

The existing protected `LocalPair`, authenticated peer registry and unprotected managed-listener collector provide useful infrastructure, but joining these safely is substantial feature work, not a narrow correction. The current PR remains blocked; the three published bug fixes are partial progress only. Please redesign the central namespace/lifetime mechanism before requesting approval again. No merge/runner settings have been changed.



## Comment by palmoni5, 2026-12-15T20:14:42Z (answer to our design questions; copied verbatim)

Contract follow-up against the repository's pinned `android-16.0.0_r4`: a shared namespace must not turn into a UID-only connection policy.

- [The MLS stream constraint](https://android.googlesource.com/platform/system/sepolicy/+/refs/tags/android-16.0.0_r4/private/mls#35) requires matching security levels unless a trusted subject exemption applies.
- [seapp_contexts](https://android.googlesource.com/platform/system/sepolicy/+/refs/tags/android-16.0.0_r4/private/seapp_contexts#215) derives ordinary app levels from both app and user for target SDK 28+, while older targets use user levels. It also distinguishes security domains; matching levels alone do not grant a connection.
- [The domain self-connect rule](https://android.googlesource.com/platform/system/sepolicy/+/refs/tags/android-16.0.0_r4/private/domain.te#28) operates on a security domain, not a Linux UID. Likewise, the system server's MLS exemption is not itself a blanket type-enforcement permission to connect to every app.

Consequently, the earlier design sketch's “same UID or system; optionally all legacy apps” must not be treated as a verified Android permission matrix. Broker-authenticated launch policy needs enough trusted identity information, and the connection matrix needs verification of both rule layers, including cross-domain legacy and system cases. Guest environment variables cannot supply this authority.

The current per-app namespace remains a merge blocker under the maintainer's explicit shared-namespace decision. CI success does not resolve it; this note adds contract evidence, not an approval or a claim that the redesign is implemented.



## Review on #862, palmoni5, COMMENTED, 2026-12-16 08:27 UTC (verbatim)

Reviewed commit: acb511560a80e74c84b52b5ad195867bf5d14370. Scope: partially compliant, full PR remains blocked. Two independently reviewed follow-ups were integrated over contributor head df82c05 without replacing its new shared-registry implementation. Shared UID seinfo SDK is retained for the environment session, retired after the complete group is removed, and raw SDK values are checked at the wire boundary. Authenticated applications with missing/invalid policy or invalid UID now have an explicit invalid identity that denies all connects; genuine unauthenticated tool behavior remains intact. Independent strict QA verified final focused file hashes, Java40/publication41+7 controls, sanitized registry110/policy114/collector45 and x64/ARM64 builds; semantic mutations catch both unsafe downgrades and removed denial. Approved for partial CI publication only. The protected runtime still lacks the required shared broker namespace/relay, so this is not merge approval. Actual Windows integration remains required.


Commits palmoni5 pushed to the branch over df82c05df before this review:
- 2a625c0ad fix(runtime): retain and retire shared UID launch policy safely
- acb511560 fix(binder): deny abstract connections with invalid app identity
