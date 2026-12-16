# #733 round 2: one shared abstract AF_UNIX namespace per Gesher environment

Status: design, revision 2 (2026-12-15), written before the code it describes. Base:
`feat/posix-abstract-unix` at `2d8e46a7f` (PR #862 head, with palmoni5's frozen-identity fix).

It follows the maintainer's decisions on #862:
- 15:40 UTC: *"keep one shared abstract namespace per Gesher environment, as on Android, with
  authorization and isolation enforced when connecting"*, and the four-point redesign at 15:52.
- 20:14 UTC (answer to revision 1's Q1): *"a shared namespace must not turn into a UID-only
  connection policy"*; the connection needs both the type-enforcement rule on the security
  domain and the MLS level constraint, with domains and levels from `seapp_contexts`;
  *"Broker-authenticated launch policy needs enough trusted identity information ... Guest
  environment variables cannot supply this authority."*

Revision 1's Q2 and Q3 were not answered. This revision takes the owner's direction for them
(section 6) and lists both as Gesher choices in the PR.

All Android sources are `android-16.0.0_r4`, read from the GitHub mirrors
(`msft-mirror-aosp/platform.system.sepolicy`, `platform.external.selinux`,
`platform.frameworks.base`). Line numbers refer to those files at that tag.

## 1. What an application observes on Android

Linux keeps abstract names per network namespace; every Android app is in the initial one, so
all apps share one table (`net/unix/af_unix.c`, `unix_bind_abstract` / `unix_find_abstract` /
`unix_stream_connect`, quoted in revision 1):

- bind of a taken name: EADDRINUSE for every caller. No security check applies to the name,
  so **collisions are global**.
- connect to an unbound name: ECONNREFUSED.
- connect to a bound name: `security_unix_stream_connect` → SELinux
  `avc_has_perm(sksec_sock->sid, sksec_other->sid, SECCLASS_UNIX_STREAM_SOCKET, UNIX_STREAM_SOCKET__CONNECTTO, &ad)`.
  A denial returns **EACCES**; the name stays bound.
- the name is freed when the last reference to the bound socket closes (unix(7)).

A listening socket carries the context of the process that created it, so `connectto` compares
the connecting process's context with the listener creator's context.

## 2. The Android connect rule, both layers

### 2.1 Type enforcement (`private/domain.te`, `private/app.te`)

`private/domain.te:30`:
```
allow domain self:unix_stream_socket { create_stream_socket_perms connectto };
```
Every other `connectto` allow in `private/` and `public/` (full grep of the tree, excluding
`neverallow`) names a target Gesher never produces as a peer of these sockets: `adbd`, `su`
(userdebug only), `runas_app`, `zygote`, `webview_zygote`, `app_zygote`, `lmkd`, `tombstoned`,
`mdnsd`, `aconfigd`, `prng_seeder`, `uncrypt`, `snapuserd`, `traced`, `dumpstate`. For example
`private/untrusted_app_all.te:100` `allow untrusted_app_all runas_app:unix_stream_socket connectto;`
and `private/system_server.te:292` `allow system_server app_zygote:unix_stream_socket { read write connectto setopt };`.
There is **no** allow between two different domains Gesher can produce (section 3), in either
direction, including `system_server` → app and app → `system_server`.

`private/app.te:431-435` covers only sockets already connected and passed between apps:
```
# Already connected, unnamed sockets being passed over some other IPC
# hence no sock_file or connectto permission. ...
allow appdomain appdomain:unix_stream_socket { getopt getattr read write shutdown };
```

**TE layer: connect is allowed only when both processes are in the same domain.**

### 2.2 MLS (`private/mls`)

`private/mls:35-38`:
```
# Stream connect:  Client must be equivalent to server unless one of them
# is trusted.
mlsconstrain unix_stream_socket { connectto }
	     (l1 eq l2 or t1 == mlstrustedsubject or t2 == mlstrustedsubject);
```
`mlstrustedsubject` holders among Gesher's domains: `private/system_server.te:7`
`typeattribute system_server mlstrustedsubject;` and `private/shell.te:1`
`typeattribute shell coredomain, mlstrustedsubject;`. No app domain Gesher produces holds it.
The exemption only lifts the MLS layer; the TE layer still applies.

**MLS layer: levels must be equal unless either side is `mlstrustedsubject`.**

### 2.3 Domain and level (`private/seapp_contexts`, `libselinux/src/android/android_seapp.c`)

The app entries Gesher can match (`private/seapp_contexts`):
```
182 user=_isolated domain=isolated_app levelFrom=user
189 user=_app seinfo=platform domain=platform_app type=app_data_file levelFrom=user
191 user=_app isPrivApp=true domain=priv_app type=privapp_data_file levelFrom=user
201 user=_app isPrivApp=true name=com.google.android.gms domain=gmscore_app type=privapp_data_file levelFrom=user
202 user=_app isPrivApp=true name=com.google.android.gms.* domain=gmscore_app type=privapp_data_file levelFrom=user
203 user=_app isPrivApp=true name=com.google.android.gms:* domain=gmscore_app type=privapp_data_file levelFrom=user
204 user=_app isPrivApp=true name=com.google.android.gsf domain=gmscore_app type=privapp_data_file levelFrom=user
205 user=_app minTargetSdkVersion=34 domain=untrusted_app type=app_data_file levelFrom=all
206 user=_app minTargetSdkVersion=32 domain=untrusted_app_32 type=app_data_file levelFrom=all
207 user=_app minTargetSdkVersion=30 domain=untrusted_app_30 type=app_data_file levelFrom=all
208 user=_app minTargetSdkVersion=29 domain=untrusted_app_29 type=app_data_file levelFrom=all
209 user=_app minTargetSdkVersion=28 domain=untrusted_app_27 type=app_data_file levelFrom=all
210 user=_app minTargetSdkVersion=26 domain=untrusted_app_27 type=app_data_file levelFrom=user
211 user=_app domain=untrusted_app_25 type=app_data_file levelFrom=user
```
Precedence (lines 67-82): specified `seinfo=` before unspecified, then specified `name=` before
unspecified, then specified `isPrivApp=` before unspecified, then higher `minTargetSdkVersion=`.
So a privileged app is `priv_app` (or `gmscore_app` by name) whatever its target SDK.
`name=` is matched against the process name (`selinux_android_setcontext(..., seinfo, pkgname)`
is called with the process's nice name); matching is case-insensitive (`strcasecmp`,
`android_seapp.c`), and `.*` / `:*` are prefixes.

Levels, `android_seapp.c:691-713` (`userid = uid / AID_USER_OFFSET`, `appid = uid % AID_USER_OFFSET`
minus `AID_APP_START` for `_app`, lines 838-850):
```
case LEVELFROM_NONE:  "s0"
case LEVELFROM_USER:  "s0:c%u,c%u", 512 + (userid & 0xff), 768 + (userid>>8 & 0xff)
case LEVELFROM_ALL:   "s0:c%u,c%u,c%u,c%u", appid & 0xff, 256 + (appid>>8 & 0xff),
                                            512 + (userid & 0xff), 768 + (userid>>8 & 0xff)
```

Shared UIDs (`services/core/java/com/android/server/pm/SharedUserSetting.java:262-291`,
`fixSeInfoLocked`): *"Determine the targetSdkVersion for a sharedUser and update
pkg.applicationInfo.seInfo to ensure that all apps within the sharedUser share an SELinux domain.
Use the lowest targetSdkVersion of all apps within the shared user"*, and
`final boolean isPrivileged = isPrivileged() | ps.isPrivileged();`, where the shared user's
private flags are the OR of its members' (`addPackage`: `setPrivateFlags(this.getPrivateFlags() | packageSetting.getPrivateFlags());`).

### 2.4 Trusted inputs this needs

| Input | Android source | Gesher source (never the guest) |
|---|---|---|
| UID, Android user | process UID | the enrolled/registered `uid` (Gesher enrolls apps only as 10000-19999, so user 0) |
| seinfo target SDK | package `targetSdkVersion`; minimum over a shared UID | the installed package's parsed manifest in `PackageManagerService` (Java), minimum over `PackageUids`' shared group |
| privileged | installed in `/system/priv-app`; OR over a shared UID | `ApkPackage.isSystemAddon()` (Gesher sets `PRIVATE_FLAG_PRIVILEGED` exactly for verified system addons, `ApkPackage.installed`), OR over the shared group |
| process name (GMS selectors) | process nice name | the process record the launcher starts |
| platform seinfo | signed with the platform key | never: Gesher has no platform certificate, so this class is not produced |
| isolated | UID in the isolated range | never: Gesher allocates no isolated UIDs (no `FLAG_ISOLATED_PROCESS` handling in `app/java/com/gesher/server`) |
| system roles | init / zygote labels | the broker role: `kSystemServer` → `system_server`, `kServiceManager`/`kContextManager` → `servicemanager`, `kLauncher`/`kOperator` (Android UID 2000) → `shell` |

The launcher (unprotected `binderd` launch channel) and the protected authority receive these
as a packed **launch policy** `{app class, seinfo target SDK}` with each application
registration, from the Java package manager, and store it in `peer::Peer` /
`ProtectedPeer`. Forked descendants inherit it from the enrolled parent, as they inherit the UID.

## 3. The connect matrix

Notation: `L(u)` = `s0:c512,c768` (user 0, `levelFrom=user`); `L(a)` = `s0:c<a&0xff>,c<256+(a>>8&0xff)>,c512,c768`
(`levelFrom=all`, `a` = UID - 10000). `TE` = section 2.1, `MLS` = section 2.2. The rule is
symmetric, so each row covers both directions.

| # | Listener creator | Connector | Contexts | Result | Rule |
|---|---|---|---|---|---|
| 1 | app A (target 34), process 1 | app A, process 2 | `untrusted_app` `L(a)` both | allowed | TE self; MLS equal |
| 2 | `sharedUserId` A (target 34) | `sharedUserId` B (target 34), same UID | `untrusted_app` `L(a)` both | allowed | TE self; MLS equal |
| 3 | `sharedUserId` A (target 34) | `sharedUserId` B (target 25), same UID | both `untrusted_app_25` `L(u)` (shared minimum 25) | allowed | `fixSeInfoLocked`; TE self; MLS equal |
| 4 | `sharedUserId` A (target 30) | `sharedUserId` B (target 28), same UID | both `untrusted_app_27` `L(a)` (minimum 28) | allowed | as row 3 |
| 5 | app A (target 26) | app B (target 27) | `untrusted_app_27` `L(u)` both | allowed | TE self; MLS equal |
| 6 | app A (target 23) | app B (target 25) | `untrusted_app_25` `L(u)` both | allowed | TE self; MLS equal |
| 7 | app A (target 26) | app B (target 25) | `untrusted_app_27` vs `untrusted_app_25`, `L(u)` both | **EACCES** | TE: no allow between the domains |
| 8 | app A (target 28) | app B (target 27) | `untrusted_app_27` `L(a)` vs `untrusted_app_27` `L(u)` | **EACCES** | MLS: levels differ |
| 9 | app A (target 34) | app B (target 34) | `untrusted_app` `L(a)` vs `L(b)` | **EACCES** | MLS |
| 10 | app A (target 34) | app B (target 25) | `untrusted_app` vs `untrusted_app_25` | **EACCES** | TE and MLS |
| 11 | app A (target 30) | app B (target 29) | `untrusted_app_30` vs `untrusted_app_29` | **EACCES** | TE and MLS |
| 12 | Vending (system addon) | another non-GMS system addon | `priv_app` `L(u)` both | allowed | TE self; MLS equal |
| 13 | GMS `com.google.android.gms` | GSF `com.google.android.gsf` (or `com.google.android.gms:persistent`) | `gmscore_app` `L(u)` both | allowed | TE self; MLS equal |
| 14 | Vending (`priv_app`) | GMS (`gmscore_app`) | `L(u)` both | **EACCES** | TE |
| 15 | GMS (`gmscore_app`) | app (target 26) | `gmscore_app` vs `untrusted_app_27`, `L(u)` both | **EACCES** | TE |
| 16 | Vending (`priv_app`) | app (target 23) | `priv_app` vs `untrusted_app_25`, `L(u)` both | **EACCES** | TE |
| 17 | system addon whose process name starts `com.google.android.gms.` | GMS | `gmscore_app` both | allowed | name selector line 202 |
| 18 | `system_server` | any app | `system_server` `s0` (trusted) vs app | **EACCES** | TE (MLS would pass) |
| 19 | any app | `system_server` | as row 18 | **EACCES** | TE |
| 20 | `system_server` | `system_server` | same | allowed | TE self |
| 21 | `shell` (launcher, operator) | any app or `system_server` | `shell` vs other | **EACCES** | TE (MLS would pass) |
| 22 | `shell` | `shell` | same | allowed | TE self |
| 23 | `servicemanager` | anything else | `servicemanager` vs other | **EACCES** | TE |
| 24 | isolated process | isolated process | `isolated_app` `L(u)` both | allowed on Android; **not produced by Gesher** | TE self; MLS equal |
| 25 | isolated process | its own app | `isolated_app` vs `untrusted_app*` | EACCES on Android; not produced | TE |
| 26 | `platform_app` | `platform_app` / other | `L(u)` | allowed / EACCES; **not produced by Gesher** | TE |
| 27 | unauthenticated caller | unauthenticated caller | none (section 6) | allowed (Gesher choice) | no Android equivalent |
| 28 | unauthenticated caller | any authenticated process | none | **EACCES** (Gesher choice) | no Android equivalent |

Rows 24-26 are computed by the same function and tested, but no Gesher launch produces them.

## 4. What Gesher has today (read at `2d8e46a7f`)

- **Per-app files (to remove).** `compat/posix/src/abstract_unix.{h,cc}` hashes
  (package, data root, name) into a hidden `gu-<hash>` socket file in the frozen TEMP directory,
  with a `.lock` file held by the binding process and a `GetShortPathNameW` 8.3 fallback.
  `socket.cc` maps abstract bind/connect onto that file; `ManagedBind` publishes the public name.
- **Broker identity.** `peer::Registry::Enroll` → `Peer{process, generation, role, uid,
  installation, package}` (`compat/binder/peer_registry.h`), enrolled only by the private launcher
  channel (`launch::Request`, `compat/binder/launch_channel.h`, sent by
  `compat/framework/services_zygote.cc` `EnrollProcess`). The protected broker:
  `ProtectedPeers::Register` → `ProtectedPeer{pid, uid, role, installation, package}`, from the
  authority's `bootstrap_wire::Request` (`protected_bootstrap.cc` `Registrations::Apply`).
  **Neither record carries the target SDK or the app class.** The protected spawn request carries
  the application's `target_sdk` (`protected_runtime_wire.h`), which is the compatibility target
  for `--target-sdk`, not the shared-UID seinfo minimum, and it is not passed to `Register`.
- **No registry in the unprotected developer mode.** `g_peer_registry` exists only with a launch
  authority (`binderd.cc`); without it nobody has an authenticated identity (section 6).
- **Unprotected managed listeners** (`ManagedBind` / `ManagedListen`, capability collector) and
  `ManagedUnixAvailable()` = `!ProtectedBinderEndpoint() && Doorbell() && Positions()`: none of it
  runs in the protected runtime.
- **Protected local relay.** `CreateLocalPair` (`loopback_relay.h`, `loopback_datagram.inc`)
  joins two broker-validated placeholder sockets with `LocalCredentials{pid, uid, gid}` from the
  authenticated peer registry, `LocalRightsHooks` for SCM_RIGHTS, and `kListen` / `kAccept`.
- **Last reference.** `SocketHandleCount()`, `CollectLocalRightsLocked()`,
  `socket_lifetime::Trace`, `hooks.retire`.

## 5. Design

### 5.1 The connect policy (pure, one place)
`compat/binder/android_connect_policy.h`, no Windows dependency, compiled by the broker and by
a table-driven host test:
- `LaunchPolicy{AppClass app_class; uint16_t seinfo_target_sdk;}` with
  `AppClass ∈ {kOrdinary, kPrivileged, kGmsCore}` for producible apps (plus `kPlatform`,
  `kIsolated` for rows 24-26), and a packed 32-bit form for the wires.
- `SecurityContext ForApplication(uid, LaunchPolicy)`, `ForSystemRole(role)`,
  `Unauthenticated()`: domain + level + `mls_trusted`, exactly section 2.3.
- `ConnectDecision Decide(client, server)` → `kAllowed`, `kDeniedTypeEnforcement`,
  `kDeniedMls`, `kDeniedUnauthenticated`. Callers map every denial to EACCES.

### 5.2 Trusted inputs (structural, before the namespace change)
- Java: `AndroidSecurityClass.of(pm, pkg, processName)` computes the launch policy from the
  installed package (section 2.4): shared-group minimum target SDK, OR of system-addon status,
  GMS name selectors on the process name.
- Unprotected: `Zygote.spawnProtectedApp` → `SpawnProtectedApp` → `Enrollment` →
  `launch::Request.launch_policy` (wire version 3) → `ServeLaunchAuthority` validates →
  `peer::Registry::Enroll(..., LaunchPolicy)` → `Peer::launch_policy`;
  `EnrollDescendant` copies the parent's.
- Protected: `ProtectedRuntime.spawn` → `nativeSpawnProtected` → protected spawn request →
  authority → `bootstrap_wire::Request.launch_policy` (the existing `reserved` word) →
  `ProtectedPeers::Register(..., LaunchPolicy)` → `ProtectedPeer::launch_policy()`; fork
  enrollment copies the parent's.
- A registration without a valid launch policy for an application role is refused (no guess).
  System roles carry none; their context comes from the role.

These commits change no behavior: the data is carried and validated, and nothing reads it yet.

### 5.3 The registry
One `AbstractNames` table in the environment's broker (unprotected `binderd` or the protected
broker):
```
name bytes (1..107, NULs allowed) -> Binding {
  SocketIdentity witness;   // the bound endpoint's kernel identity (last-reference test)
  SecurityContext owner;    // frozen at bind from the authenticated caller, never the guest
  Listener* listener;       // null until listen(); backlog of pending relay pairs
  Credentials creds;        // SO_PEERCRED of the creating process
}
```
- `bind`: authenticate, check the endpoint is an unbound AF_UNIX stream socket of the caller,
  insert under one lock: taken → EADDRINUSE for every caller; free → bound, public name
  (`\0` + bytes) published in the socket view.
- `connect`: absent or not listening → ECONNREFUSED; `Decide(caller, owner)` denies → EACCES,
  binding untouched; otherwise a relay stream pair, server end queued, client end completed.
  Full backlog → EAGAIN (non-blocking) or wait.
- `accept`: next queued server end; `getsockname` = listener's public name; `SO_PEERCRED` = the
  client's authenticated credentials.
- Guest code never sends a native path.

### 5.4 Lifetime
The binding belongs to the bound socket. Released when the broker's collection sees the witness
unreachable (`SocketHandleCount()` at the broker's own handles, no lane, no in-flight rights:
the `CollectLocalRightsLocked` rule) or the relay `retire` hook fires. Fork, exec and SCM_RIGHTS
keep it; process death releases it only with the last handle; an unknown count keeps it. Pending
connections are reset (ECONNRESET) when the listener retires.

### 5.5 Transport
Both runtimes use the protected local relay (`CreateLocalPair(kind=1)` between the client's
placeholder and a broker-created placeholder queued on the listener). Readiness is published
only after the queued end is complete; lookup, decision, pair creation and queue insertion run
under one broker lock (the QA-noted connect/accept publication windows). Pathname sockets are
unchanged.

### 5.6 Removed
`abstract_unix.{h,cc}`, `AbstractNamespaceIdentity` / `ExternalStorageAbstractNamespaceIdentity`
in `storage_policy`, the hidden-file branches in `socket.cc`, the `actual` path for abstract
names in `ManagedBind`. palmoni5's three fixes stay in substance.

## 6. Decisions taken for revision 1's open questions

- **Q1 (decided by the maintainer, 20:14):** both layers, section 2-3.
- **Q2, callers with no authenticated identity** (dalvikvm run directly, the unprotected
  developer mode without a launch authority, tools): **one "unauthenticated" class.** Its
  members may connect among themselves; it can never connect to or from an authenticated
  process (EACCES both ways). No Android domain is invented for them. This is a Gesher-specific
  choice for non-app callers, listed in the PR. The alternative is to deny them abstract
  sockets entirely (EACCES on bind/connect); its cost is that the CI tracks that run the
  framework without the launcher lose the round-1 LocalSocket check
  (`tests/framework/...` LocalServerSocket/LocalSocket in the abstract namespace) and
  developer-mode runs lose abstract sockets that work today. In developer mode every app is
  unauthenticated, so apps there can reach each other's names; that mode already runs apps
  without AppContainer isolation between them.
  The CI dependency: `tests/windows/run-tests.ps1` runs `gesher.FrameworkLocalSocketTest`
  with `dalvikvm.exe` directly, with no `binderd` at all. With no broker there is no shared
  registry, so such a process keeps a **process-local** table (bind, connect and accept inside
  the one process, which is what that check does); a second broker-less process cannot see its
  names. This is part of the same Gesher choice and is listed with it.
- **Q3, the errno for a denied connect:** EACCES, Android's result for a denied `connectto`.

## 7. Commit plan (RFC #713 order)

Progress (2026-12-16): steps 1-4 are on `feat/posix-abstract-unix` (f8fd4c2,
d5e90c7, 5ecaf0a, 2df615d, ff5b7f4, f53fe51), followed by main merged in (93359a1).
Step 6 is split as (a)-(e) below; (a) is done for the unprotected runtime's
managed stream sockets: fdfa67a, 830f069, 6f7166e (tests), b46d262 (registry
`compat/binder/abstract_names.h` in binderd, guest routing), 16f27f1 (real-Windows
cases in `unix_rights_process_test`). Next: (b) the protected runtime through the
local relay, (c) the lifetime cases the relay adds, (d) removal of the
per-application files, (e) real-Windows CI for two protected apps.

Implementation notes for (a), differing from 5.3-5.5 where noted:
- The registry is a portable header (`abstract_names.h`): `Bind` / `Listen` /
  `Resolve` / `Release` keyed by the bound socket's `socket_shared::Identity`,
  `Authorize` (EACCES), `ContextOf(Caller, uid, launch policy)`. binderd maps its
  peer roles to `Caller` (application, system server, service manager, shell for
  the launcher and operator; no lease: unknown).
- Unprotected transport: not the relay yet. The broker binds the socket to a
  private hidden name of its own (`NewManagedName`, `%LOCALAPPDATA%\Gesher\u`) in
  its own security context (no impersonation), and connects an authorized client
  to it without impersonation, reusing the managed listener/connection machinery
  (backlog, pending accepts, named connection slots). Guests never receive or
  send a native path for an abstract name.
- Lifetime: the existing capability collector (`ReapSocketLifetimes`) releases
  the name with the listener record and deletes the hidden file; an abstract
  bind reaps first so a close-then-bind finds the name free.
- Order: a denied caller gets EACCES before the backlog is checked; Linux checks
  a full backlog first (`unix_stream_connect` lines 1735-1738 before
  `security_unix_stream_connect` at 1768, torvalds/linux 741be8d).

Plan for (b), read at 25d903b (for the next session; not started):
- What exists: `CreateLocalPair` (`loopback_datagram.inc:963`) joins two guest
  placeholders (AF_INET handles, `socket.cc` protected `socketpair`, line ~672)
  into a `LocalPair` with `creator` credentials from the authenticated caller
  (`ServeCreateLocalPair`, `binderd.cc` ~5770). `kListen`/`kAccept`
  (`loopback_datagram.inc:560-585`) exist only for relayed TCP hosts, not for
  local pairs. `LocalRightsHooks.retire`/`collect` and `SocketHandleCount` give
  the last-reference signal.
- Missing pieces, in order: (1) a broker `LocalListener` (placeholder identity,
  backlog queue of server-side `LocalPair` ends, readiness bit in the listener's
  snapshot, owner context and credentials); (2) `kLocalBind` / `kLocalListen` /
  `kLocalConnect` / `kLocalAccept` on the protected relay wire, with the
  `g_abstract_names` registry shared with (a) (the protected broker is the same
  binderd binary, `GESHER_PROTECTED_BINDER`); `kLocalConnect` creates the pair
  under the registry lock and queues the server end before readiness is
  published (the QA-noted windows); (3) per-end peer credentials: a `LocalPair`
  carries only `creator` today, so `SO_PEERCRED` of a named connection needs
  each side's authenticated credentials (client sees the listener creator's,
  server sees the client's); (4) the guest: in the protected runtime an
  `AF_UNIX` stream socket is a native Winsock AF_UNIX socket from `socket()`
  on, so the first abstract `bind`/`connect` must swap the description's
  transport for a placeholder (as `StartLoopbackRelay` does for loopback TCP),
  or every protected AF_UNIX stream socket must start as a placeholder and
  bind/connect natively only for pathnames. The first keeps pathname sockets
  unchanged and is the proposed choice (an internal mechanism, not an
  application-visible decision).
- Tests first: the protected admission fixture (`binder_protected_admission_test`,
  Windows host) for bind/connect/accept/backlog/readiness/credentials through the
  relay; a protected two-app CI track for (e).

Progress on (b) (2026-12-16, second session):
- Done, portable and host-tested: `compat/binder/local_listener.h` `Queue<Pending>`
  (a2d5cb4 test, aca153e implementation), the listener side from piece (1):
  backlog capped at somaxconn and full when the queue is longer than it
  (`unix_recvq_full`), ECONNREFUSED and EAGAIN before the policy's EACCES
  (Linux's order in `unix_stream_connect`, so the protected path will not need
  the order caveat of (a)), accept in order and EINVAL before listen, SO_PEERCRED
  of both ends (`copy_peercred` / `init_peercred`, `update_peercred` on a second
  listen), and the queued connections returned on close for ECONNRESET
  (`unix_release_sock`, embryos).
- Done, structural: piece (3), per-end SO_PEERCRED in `LocalPair` (562ae34; a
  socketpair still reports its creator on both ends).
- Fixed in (a) on the way (a0095da): `ReadNamedEnd` told a named connection's
  ends apart by which native name is hidden, and an abstract listener's
  transport name is hidden too; it now finds the end by the connection's own
  client name. The relay design for (b) does not use hidden names at all.
- Next, in order: (b1) a broker `LocalListener` host in `loopback_datagram.inc`
  that owns a `Queue<std::shared_ptr<LocalPair>>` and the listener's readiness
  (`Ready()` into its snapshot as readable); (b2) a `LocalPair` whose server
  end has no kernel identity until accept: the client may send before accept
  (Linux connects the client at once), so the server end queues bytes with no
  identity, and `rights.enqueue` to an end without identity must be refused
  (EAGAIN would differ from Linux; the precise rule belongs to (c)); (b3)
  `kLocalBind` / `kLocalListen` / `kLocalConnect` / `kLocalAccept` as new
  `DatagramOperation` values after `kClose` (main has none of these numbers;
  grep before adding), with `g_abstract_names` shared with (a) and the
  resolve, policy, pair creation and queue insertion under one broker lock;
  (b4) the guest swap of a protected AF_UNIX stream description to a relay
  placeholder at its first abstract bind or connect. Each is a test-then-change
  pair; (b3) and (b4) need the protected admission fixture
  (`binder_protected_admission_test`) extended first.

1. `test(binder)`: table-driven host test of the connect policy, rows 1-28 (fails: no policy).
2. `feat(binder)`: `android_connect_policy.h` (pure, unused).
3. `test` + `refactor(launch)`: unprotected launch policy through `Enroll` (no behavior change).
4. `test` + `refactor(protected)`: protected launch policy through `Register` (no behavior change).
5. `test(posix)`: shared-namespace host fixtures and Windows host test (fail on the per-app design).
6. `feat(posix)`: broker registry + relay transport; remove the per-app files.
7. CI tracks and `HUMAN_TEST.md` for the four real-Windows cases.
