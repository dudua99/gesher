# posix: one shared abstract AF_UNIX namespace per Gesher environment

Fixes the namespace part of #733. The `gesher-app devtools PACKAGE` bridge from
the issue's second bullet is a follow-up and is not in this PR.

## Contract

**Linux abstract names.** [unix(7)](https://man7.org/linux/man-pages/man7/unix.7.html):

> an abstract socket address is distinguished (from a pathname socket) by the
> fact that `sun_path[0]` is a null byte ('\0'). The socket's address in this
> namespace is given by the additional bytes in `sun_path` that are covered by the
> specified length of the address structure. (Null bytes in the name have no
> special significance.)

> Abstract sockets automatically disappear when all open references to the
> socket are closed.

Kernel, [`net/unix/af_unix.c`](https://github.com/torvalds/linux/blob/741be8d29b7ed4f9410ff8e70589e93b816f150a/net/unix/af_unix.c):

- `unix_find_abstract`: `if (!sk) return ERR_PTR(-ECONNREFUSED);`, so connecting to an unbound name gives ECONNREFUSED.
- `unix_bind_abstract`: `out_spin: ... err = -EADDRINUSE;`, so binding a name that is already bound gives EADDRINUSE.
- `unix_bind`: `if (addr_len == offsetof(struct sockaddr_un, sun_path) && sunaddr->sun_family == AF_UNIX) return unix_autobind(sk);`, and `unix_autobind` uses `sprintf(addr->name->sun_path + 1, "%05x", ordernum);`.

**Android uses this namespace by default.** frameworks/base
[`LocalSocketAddress.java`](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/net/LocalSocketAddress.java)
(`ABSTRACT(0)`):

```java
public LocalSocketAddress(String name) {
    this(name,Namespace.ABSTRACT);
}
```

[`LocalServerSocket.java`](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/net/LocalServerSocket.java):
`localAddress = new LocalSocketAddress(name); impl.bind(localAddress);`.
libcutils builds the address in
[`socket_local_client_unix.cpp`](https://github.com/msft-mirror-aosp/platform.system.core/blob/android-16.0.0_r4/libcutils/socket_local_client_unix.cpp)
(`socket_make_sockaddr_un`):

```c
case ANDROID_SOCKET_NAMESPACE_ABSTRACT:
    namelen  = strlen(name);
    ...
    p_addr->sun_path[0] = 0;
    memcpy(p_addr->sun_path + 1, name, namelen);
...
*alen = namelen + offsetof(struct sockaddr_un, sun_path) + 1;
```

[`socket_local_server_unix.cpp`](https://github.com/msft-mirror-aosp/platform.system.core/blob/android-16.0.0_r4/libcutils/socket_local_server_unix.cpp)
unlinks only for `ANDROID_SOCKET_NAMESPACE_RESERVED` and `..._FILESYSTEM` on Linux.
Native SDKs also bind abstract names directly, for single-instance locks and
local IPC.

**Who may connect: both SELinux layers** (maintainer decision on this PR, 15:40 and
20:14 UTC). [`private/domain.te:30`](https://github.com/msft-mirror-aosp/platform.system.sepolicy/blob/android-16.0.0_r4/private/domain.te#L30):

```
allow domain self:unix_stream_socket { create_stream_socket_perms connectto };
```

No other `connectto` allow in `private/` or `public/` joins two domains Gesher
produces, so the type-enforcement layer is "same domain".
[`private/mls:37-38`](https://github.com/msft-mirror-aosp/platform.system.sepolicy/blob/android-16.0.0_r4/private/mls#L35):

```
mlsconstrain unix_stream_socket { connectto }
	     (l1 eq l2 or t1 == mlstrustedsubject or t2 == mlstrustedsubject);
```

Domains and levels come from
[`private/seapp_contexts`](https://github.com/msft-mirror-aosp/platform.system.sepolicy/blob/android-16.0.0_r4/private/seapp_contexts#L182)
(lines 182-211: `untrusted_app*` by target SDK, `levelFrom=all` for 28+ and
`levelFrom=user` below; `priv_app`, `gmscore_app` by `isPrivApp=`/`name=`) and
libselinux's `set_range_from_level`
([`android_seapp.c:691-713`](https://github.com/msft-mirror-aosp/platform.external.selinux/blob/android-16.0.0_r4/libselinux/src/android/android_seapp.c#L691)).
A shared UID's members share one domain: the lowest target SDK and the OR of
their privileged flags
([`SharedUserSetting.fixSeInfoLocked`](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/services/core/java/com/android/server/pm/SharedUserSetting.java#L262)).
A denied `connectto` returns EACCES. The full matrix with the rule for each row
is in `DESIGN.md` section 3 (notes branch), and the host test checks each row.

## Status of this push

**Not ready for approval.** The redesign the review asked for is in progress
(RFC #713 order: tests, then structure, then behavior). Main is merged in
(93359a1, `ci.yml` conflict resolved; the merge commit lists the collision checks).

1. done: the connect decision as a pure policy, with a table test of every row;
2. done: the trusted launch policy (app class and seinfo target SDK) carried from
   the package manager into `peer::Registry::Enroll` and `ProtectedPeers::Register`,
   with no behavior change (CI 49653792828 at e9a050f, green);
3. (a) done for the **unprotected runtime's managed stream sockets**: the broker
   `AbstractNames` registry (`compat/binder/abstract_names.h` in binderd): global
   bind collisions, ECONNREFUSED, the connect policy's EACCES, the unauthenticated
   class, release through the capability collector. Tests fdfa67a, 830f069,
   6f7166e; implementation b46d262; real-Windows cases 16f27f1; 25d903b keeps
   the new broker code out of the binderd spans that host fixtures compile (CI
   49739818441 caught it) and adds collector checks; df82c05 corrects who can
   reach the hidden transport file (comments and docs). palmoni5's 2a625c0
   (shared-UID launch policy retained and retired safely) and acb5115 (an app
   with a missing or invalid policy or UID can connect to nothing) follow.
   **A real-Windows failure in (a), fixed in a0095da:** CI 49743675065 at
   25d903b failed three cases of `unix_rights_process_test` (a connection from
   another process, its peer name, a connect to a listener a child holds).
   `ReadNamedEnd` told the client end from the accepted end by which native
   name is a hidden broker name; an abstract listener's transport name is a
   hidden name too, so both ends were refused and send/receive failed. The
   callers now pass the connection's client name (39a994a makes the test print
   which step fails). palmoni5's 2a625c0 also left three Java fixtures that
   build `PackageManagerService` without its constructor with a null
   `mLaunchPolicy` (framework track NullPointerException); 0002dc5 and b6f8cef
   give them the session (test-only). **CI 49808107545 at b6f8cef: green**,
   including the real-Windows abstract cases on windows-2022 and windows-2025.
4. (b) **started**, the protected runtime through the local relay:
   `compat/binder/local_listener.h` (a2d5cb4 test, aca153e implementation), the
   broker's queue for an abstract listener, host-tested against Linux (backlog,
   order of ECONNREFUSED / EAGAIN / EACCES, accept order, SO_PEERCRED of both
   ends, ECONNRESET on close); 562ae34 keeps SO_PEERCRED per end of a protected
   `LocalPair` (no behavior change). Not wired yet: the relay listener host, the
   server end that exists before accept, the `kLocal*` relay operations and the
   guest's switch to a relay placeholder (DESIGN.md section 7, "Progress on (b)").
5. **not yet:** (c) the lifetime cases the relay adds (SCM_RIGHTS, fork/exec,
   process death there); (d) removal of `abstract_unix.{h,cc}`, the TEMP/hash
   files and the 8.3 fallback, which the protected runtime and broker-less
   processes still use; (e) real-Windows CI for two protected apps. The
   per-application mechanism is still the merge blocker the review names for
   the protected runtime.

## Before and after, as the application sees it

| Operation | Round 1 (per app) | Unprotected runtime now (b46d262) | Protected runtime after (b)-(d) |
| --- | --- | --- | --- |
| app B binds a name app A holds | binds its own copy | `EADDRINUSE` | `EADDRINUSE` |
| app B (target 34) connects to app A's name | `ECONNREFUSED` (empty namespace) | `EACCES` (MLS) | `EACCES` |
| two apps both targeting 26-27, or both < 26, connect | `ECONNREFUSED` | allowed | allowed |
| a 26-27 app connects to a < 26 app | `ECONNREFUSED` | `EACCES` (domains differ) | `EACCES` |
| `system_server` and an app, either direction | `ECONNREFUSED` | `EACCES` (no TE allow) | `EACCES` |
| a listener passed by fork/exec/SCM_RIGHTS | loses its name when the binder closes it | keeps it until the last reference | same |
| same app, any process | allowed | allowed | allowed |

Today the protected runtime (the default install) still has the round-1 column.

## Changes in this push

### Step (b) started, and the fix for (a) on real Windows

- `compat/binder/local_listener.h` (new, portable, not wired yet):
  `Queue<Pending>`: `Listen(backlog, caller)` (capped at somaxconn 4096; again
  on a listener: new backlog and caller credentials), `Admit(pending, client,
  policy, &credentials)` (ECONNREFUSED, then EAGAIN for a queue longer than the
  backlog, then the policy's result; the client sees the listener's
  credentials, the accepted end the client's), `Accept` (oldest first, EINVAL
  before listen, EAGAIN when empty), `Ready` (POLLIN), `Close` (the queued
  connections, to reset with ECONNRESET). Test: `tests/native/local_listener_test.cc`
  + `tools/test_local_listener.py` (Linux `native` preflight) and a
  `cl /std:c++17 /W4 /WX` step in `windows-host-contracts`.
- `loopback_datagram.inc`: each end of a `LocalPair` has its own SO_PEERCRED;
  `CreateLocalPair` gives both ends the creator, so socketpair is unchanged.
- `binderd.cc` / `socket_io_broker.inc`: `ReadNamedEnd` takes the connection's
  client name and finds the end by it (`CheckNamedEnd`, the dead-queue sweep
  and socket I/O authentication pass it), instead of guessing from which name
  is hidden, which failed on abstract connections.
- `unix_rights_process_test`: prints the accept and recv results and the
  connecting child's exit status (`ABSTRACT_CONNECT`, `ABSTRACT_HELD_CONNECT`).

### The shared namespace, unprotected runtime (b46d262)

- `compat/binder/abstract_names.h` (new, portable): `Registry<Endpoint>`
  (`Bind`: EINVAL for a second name or more than 107 bytes, EADDRINUSE for a
  taken name whoever asks; `Listen`; `Resolve`: ECONNREFUSED for no name or no
  listener; `Release`), `Authorize` (EACCES for any denial) and
  `ContextOf(Caller, uid, launch policy)`.
- `binderd.cc`: `kSocketBind` with no native path and an abstract public name:
  the caller's context from `AuthenticateBroker` (role, UID, launch policy), a
  reap of dead sockets, `Bind`, then a native bind to a private hidden name of
  the broker's own (`NewManagedName`), without impersonating the caller.
  `kSocketListen` marks the name. `kSocketConnect` carries the abstract name
  whole (up to 108 bytes); `ResolveAbstractTarget` resolves and authorizes it,
  then the managed connect reaches the listener's hidden name without
  impersonation and never falls back to a native connect. The capability
  collector frees the name with the listener record and deletes the hidden file.
- Guest: `bind()` sends an abstract name on a managed stream socket to the
  broker (`ManagesUnixBind` now accepts it), `connect()` leaves it unmapped,
  `ManagedSocketBind` / `ManagedSocketConnect` carry it whole.
- `docs/network.md`: the shared namespace, and that the protected runtime and
  broker-less processes still keep per-application names.
- Tests: `tests/native/abstract_names_test.cc` + `tools/test_abstract_names.py`
  (Linux `native` preflight; MSVC `/W4 /WX` step in `windows-host-contracts`);
  the socket control fixture (`tools/test_socket_control_busy.py`) for the
  guest wire; `unix_rights_process_test` (Windows `native-libs` track, real
  binderd, real child processes) for collisions, ECONNREFUSED, a connection
  with its names, and release at the last reference across a transferred
  listener and a killed holder.

### The launch policy (earlier in this PR)

- `compat/binder/android_connect_policy.h` (new, portable): `LaunchPolicy`
  (packed for the wires), `ForApplication(uid, policy)`, `ForSystemRole`,
  `Unauthenticated`, `Decide(client, server)`.
- `app/java/com/gesher/server/AndroidLaunchPolicy.java` (new): the policy from
  the installed packages (shared-group minimum target SDK, verified system addon
  as privileged, GMS process-name selectors), never from the guest.
- Unprotected launch: `SystemServer` → `AppSandbox.spawn` → `Zygote.spawnProtectedApp`
  → `SpawnProtectedApp` → `launch::Request.launch_policy` (launch wire version 3)
  → `ServeLaunchAuthority` (malformed or system-role policies refused) →
  `peer::Registry::Enroll` → `Peer::launch_policy`; `EnrollDescendant` copies it.
- Protected launch: `ProtectedRuntime.spawn` → `nativeSpawnProtected` → runtime
  spawn wire `launch_policy` (version 7; non-zero only for `kSpawn`) → authority
  `Entry` (forks and app-UID commands inherit it) →
  `BinderAuthorityControl::Register` → bootstrap wire `launch_policy` (version 5,
  the former reserved word) → `ProtectedPeers::Register` →
  `ProtectedPeer::launch_policy()`; binderd's private adapter copies it into `Peer`.
- Tests and CI: `tools/test_android_connect_policy.py` (Linux, `native` group)
  and `tests/native/android_connect_policy_test.cc` with `cl /std:c++17 /W4 /WX`
  (`windows-host-contracts`); `tools/test_android_launch_policy_contracts.py`
  (`java` group); `tests/native/peer_launch_policy_test.cc` (new CMake target,
  run after the installer build); `binder_protected_peers_test` and
  `binder_protected_bootstrap_test` extended.

Commits: f8fd4c2 (test), d5e90c7 (policy), 5ecaf0a (test), 2df615d (refactor,
unprotected), ff5b7f4 (test), f53fe51 (refactor, protected), 854e3a8 (CI step
classification), 3921012 (runtime wire version pin), then palmoni5's cd39cdf
(target SDK 0, the manifest default of old apps, is a valid `untrusted_app_25`
policy; the storage publication contract checks the policy reaching native
admission) and e9a050f (omitted policy and wrong runtime launch fields rejected).

## Gesher-specific choices (for the maintainer)

- **Callers with no authenticated application identity** (dalvikvm run directly
  as in the `FrameworkLocalSocketTest` CI check, the developer mode without a
  launch authority, a contained standalone DEX, and for now the cohost standalone
  run, which does not send a launch policy yet): one "unauthenticated" class.
  Its members may connect among themselves; it can never connect to or from an
  authenticated process (EACCES). No Android domain is invented for them. A
  process with no broker at all keeps a process-local table. The alternative is
  to deny them abstract sockets (EACCES on bind and connect); its cost is the
  `FrameworkLocalSocketTest` abstract round trip in the Windows test tracks and
  abstract sockets in developer-mode and standalone runs that work today.
- **Denied connect errno:** EACCES, as for a denied `connectto` on Android.
- **Classes Gesher does not produce:** `platform_app` (no platform key) and
  `isolated_app` (no isolated UIDs). The policy computes them and the table tests
  them, but no launch sends them.
- System roles: `kSystemServer` → `system_server`, `kServiceManager` /
  `kContextManager` → `servicemanager`, `kLauncher` / `kOperator` (UID 2000) → `shell`.
- **The unprotected runtime's transport for an abstract name** is a Winsock
  AF_UNIX socket bound by the broker to a hidden name of its own under
  `%LOCALAPPDATA%\Gesher\u`, in its own security context; the broker connects
  an authorized client to it without impersonating the client. The guest library
  never sends or receives a native path for an abstract name, and the hidden
  file is deleted with the name. The directory grants AppContainer processes
  nothing, so sandboxed apps cannot reach the file directly; without the
  AppContainer sandbox, processes of the same Windows user could (they could
  also read the path with a raw Winsock `getsockname` on their own socket).
- **Check order:** a denied caller gets EACCES before the listener's backlog is
  looked at. Linux checks a full backlog first (`unix_stream_connect`: EAGAIN or
  a wait at lines 1735-1738, `security_unix_stream_connect` at 1768), so there a
  denied caller may see EAGAIN, or wait, before its EACCES.

## Validation

### This push: the listener queue, per-end credentials, the (a) fix (at a0095da, real output)

```
$ python3 tools/test_local_listener.py --sanitize
local listener: 37 checks, 0 failures
```

Failing before (at a2d5cb4, the test without aca153e):

```
tests/native/local_listener_test.cc:24:10: fatal error: ../../compat/binder/local_listener.h: No such file or directory
FAIL  local listener: build failed
```

Sensitivity (each mutation of `local_listener.h` separately):

| Mutation | Failures |
| --- | --- |
| full at `size() >= backlog` instead of `>` | 9 |
| the policy checked before a full queue | 1 |
| the two ends' credentials swapped | 3 |
| close returns no queued connection | 1 |
| a negative backlog not capped at somaxconn | 1 |
| a closed listener may listen again | 1 |
| a second listen keeps the first caller's credentials | build fails (`caller` unused, `-Werror`) |

Unchanged and passing at a0095da, all with `--sanitize` where they take it:
`test_socket_io_broker.py` (1202, its `ReadNamedEnd` stand-in takes the client
name now), `test_socket_bound_connect.py` (163), `test_socket_pending_lifetime.py`
(45), `test_named_stream_slots.py` (33), `test_named_stream_io.py` (20),
`test_named_recvfrom.py` (74), `test_socket_control_busy.py` (495),
`test_socket_lifetime_graph.py` (24), `test_socket_shared_lifecycle.py` (93),
`test_unix_rights_delivery.py` (438), `test_abstract_names.py` (110),
`test_android_connect_policy.py` (114), `test_binder_output_ownership.py`
(1784), `test_binder_reply_allocations.py` (149), `test_binder_startup.py`,
`test_named_sweep_snapshot.py`, `test_rights_process_quota.py` (15); the
`tools/ci` unit tests.

Compilation with llvm-mingw 20261006 (`-std=gnu++20 -Wall -Wextra -Werror`, the
project's definitions, bionic `android-16.0.0_r4` uapi headers, syntax only):
`binderd.cc` (with the fix), `loopback_relay.cc` (with `loopback_datagram.inc`
after 562ae34), `unix_rights_process_test.cc`; `local_listener_test.cc` as C++17
with `-Wpedantic -Wconversion`. The (a) fix runs only on Windows: CI below.

### The shared namespace, unprotected runtime (at 16f27f1, real output)

```
$ python3 tools/test_abstract_names.py --sanitize
abstract names: 53 checks, 0 failures

$ python3 tools/test_socket_control_busy.py --sanitize | tail -1
socket bind/listen/shutdown admission: 495 checks, 0 failures
```

Unchanged and passing at 16f27f1: `test_android_connect_policy.py` (114),
`test_named_recvfrom.py` (74), `test_socket_control_contract.py`,
`test_named_stream_slots.py` (33), `test_named_stream_io.py` (20),
`test_socket_shared_lifecycle.py` (93), `test_socket_io_broker.py` (1202),
`test_socket_lifetime_graph.py` (24), `test_unix_rights_delivery.py` (438),
`test_socket_partial_acquisition.py` (479), all with `--sanitize`; the
`tools/ci` unit tests (328).

Failing before (at 6f7166e, the three test commits without b46d262):

```
$ python3 tools/test_abstract_names.py --sanitize
tests/native/abstract_names_test.cc:19:10: fatal error: ../../compat/binder/abstract_names.h: No such file or directory
FAIL  abstract names: build failed

$ python3 tools/test_socket_control_busy.py --sanitize
FAIL socket control: abstract bind: a managed stream socket binds through the broker
FAIL socket control: abstract bind: no per-application name file is reserved
FAIL socket control: abstract bind: one broker request
FAIL socket control: abstract bind: kSocketBind with no native path and the whole public name
FAIL socket control: abstract bind: the broker's EADDRINUSE reaches the application
FAIL socket control: abstract connect: the broker's EACCES is the answer, with no native fallback
FAIL socket control: abstract connect: kSocketConnect carries the whole abstract name
FAIL socket control: abstract connect: a 107-byte name goes whole (108 bytes with its NUL)
FAIL socket control: abstract connect: the empty abstract name is the NUL alone
socket bind/listen/shutdown admission: 495 checks, 9 failures
```

Sensitivity of the registry test (each mutation of `abstract_names.h` separately):

| Mutation | Failures |
| --- | --- |
| `Authorize` allows everything | 7 |
| a bound name that does not listen resolves | 1 |
| `Release` keeps the name | 4 |
| a socket may bind a second name | 2 |
| an app without a launch policy is guessed as target 34 | 1 |

Compilation with llvm-mingw 20261006 (`-std=c++20 -Wall -Wextra -Werror`, the
project's definitions, bionic uapi headers, syntax only): `binderd.cc`,
`socket.cc`, `unix_rights.cc`, `unix_rights_process_test.cc`. The new
`unix_rights_process_test` cases were not run here (Windows only; CI).

### The launch policy (at e9a050f, real output)

```
$ python3 tools/test_android_connect_policy.py --sanitize
android connect policy: 114 checks, 0 failures

$ python3 tools/test_android_launch_policy_contracts.py
AndroidLaunchPolicy contracts: 24 checks, 0 failures

$ python3 tools/test_protected_storage_publication.py --java-home "$JAVA_HOME"
Protected storage publication: 38 checks; host filesystem, explicit APK/resource-index/native boundaries
mutation control (constant ordinary policy): expecting the host to fail
mutation control (zero policy): expecting the host to fail
mutation control (omitted policy argument): expecting the host to fail
mutation control (zero runtime SDK): expecting the host to fail
mutation control (zero sequence): expecting the host to fail

$ python3 tools/check_jni_registrations.py
0 problems

$ python3 -m unittest discover -s tools/ci -p 'test_*.py'
Ran 328 tests ... OK
```

Failing before (each test commit without its implementation):

```
$ python3 tools/test_android_connect_policy.py        # at f8fd4c2
FAIL  android connect policy: build failed            # no android_connect_policy.h

$ python3 tools/test_android_launch_policy_contracts.py --source-ref f8fd4c2
fatal: path 'app/java/com/gesher/server/AndroidLaunchPolicy.java' exists on disk, but not in 'f8fd4c2'
```

`peer_launch_policy_test.cc` and `binder_protected_peers_test.cc` do not compile
before their refactor (no `launch_policy` parameter);
`binder_protected_bootstrap_test` sends a non-zero word the old frame check rejects.

Sensitivity of the policy table (each mutation run separately against the test):

| Mutation | Failures |
| --- | --- |
| target 26-27 uses `levelFrom=all` | 4 |
| no type-enforcement check | 30 |
| unauthenticated may reach authenticated | 6 |
| `shell` mapped to `system_server` | 3 |
| `mlstrustedsubject` ignored | 0: no row Gesher can produce depends on it, because the trusted domains (`system_server`, `shell`) never share a domain with a process at another level |

Compilation with llvm-mingw 20261006 (`-std=c++20 -Wall -Wextra -Werror`, the
project's definitions, bionic uapi headers): `binderd.cc`, `protected_bootstrap.cc`,
`protected_peers.cc`, `services_zygote.cc`, `protected_runtime_session.cc`,
`binder_authority_control.cc`, `protected_runtime_client.cc`,
`usb_authority_service.cc`, `record-lock-probe.cc`, `binder_protected_peers_test.cc`,
`binder_protected_bootstrap_test.cc`, `binder_protected_admission_test.cc`,
`package_resources_broker_test.cc`, `binder_legacy_name_resolution_test.cc`,
`protected_runtime_wire_test.cc`; `peer_launch_policy_test.cc` built and linked;
`android_connect_policy_test.cc` as C++17 and C++20.

## CI

- **49642561057, this branch at f53fe51:** `build` passed (the full Windows build,
  including `services_natives.cc` and the Java changes). `windows-host-contracts`
  on both images ran the new MSVC step: `cl /std:c++17 /W4 /WX` compiled the table
  with no warning and it printed `android connect policy: 110 checks, 0 failures`.
  Three failures, each fixed after: `automerge-script` (the new `java` step was not
  classified in `tools/ci/preflight_plan.py`: 854e3a8), `windows-host-contracts`
  "Protected installation owner ..." (`protected_owner_wire_test` pinned runtime
  wire version 6: 3921012) and `framework` "Protected storage publication before
  native application admission" (its stand-ins did not know `AndroidLaunchPolicy`:
  palmoni5's cd39cdf). Steps after those failures were skipped, so the later
  framework and test tracks are only covered by the final run.
- **49642702967, `ci/abstract-unix-r2-test-only`** (the three test commits on
  2d8e46a without the implementations): fails as intended in every layer:
  `artifact-preflight (native)` `fatal error: ../../compat/binder/android_connect_policy.h: No such file or directory` /
  `FAIL  android connect policy: build failed`; `artifact-preflight (java)`
  `FileNotFoundError: ... AndroidLaunchPolicy.java`; `windows-host-contracts`
  `fatal error C1083: Cannot open include file: '../../compat/binder/android_connect_policy.h'`
  and "Protected Binder bootstrap and data-pipe identity" (the registration frame
  with a policy is rejected); `build`
  `peer_launch_policy_test.cc:20:28: error: expected namespace name`.
- **49653792828, this branch at e9a050f:** green (the launch-policy commits and
  palmoni5's fixes).
- **49739818441, this branch at 16f27f1:** failed in three host fixtures that
  compile spans of `binderd.cc` (`artifact-preflight (native)`:
  `ValueError: Ambiguous production span: accept` in `test_socket_bound_connect`;
  `artifact-preflight (media)` and `build`: `broker-output.cc:158:36: error:
  'abstract_names' is not a namespace-name` in `test_binder_output_ownership`;
  `test_socket_pending_lifetime` would also have failed). Fixed in 25d903b;
  the run was cancelled by the next dispatch.
- **49743675065, this branch at 25d903b:** failed only in `test-native`
  (windows-2022 and windows-2025; `test` and `ci-required` follow from it), the
  real-Windows abstract cases of `unix_rights_process_test`:

  ```
    abstract: another process connects, and its byte arrives                 FAIL
    abstract: the client saw the listener's name as its peer                 FAIL
    abstract: the accepted socket's own name is the listener's               ok
    abstract: after this process closes it, the name is still bound (the child holds it) ok
    abstract: and still accepts connections                                  FAIL
  unix rights processes: 750 checks, 3 failures
  ```

  Every other case of the suite passed. Cause and fix: a0095da (see "Status").
- **49795908435, this branch at 39a994a** (the diagnostic print): cancelled by
  the next dispatch before its Windows tests ran.
- **49800441560, this branch at a0095da:** failed in `framework / framework`
  (`tools/test_package_enabled_state.py`): `NullPointerException: Cannot invoke
  "com.gesher.server.AndroidLaunchPolicy$Session.admitted(...)" because
  "this.mLaunchPolicy" is null` at `PackageManagerService.publishPrepared`. The
  fixture builds the service with `Unsafe.allocateInstance` (no constructor);
  the field came with 2a625c0, which had no CI run of its own. Every Windows
  test shard was skipped behind it. Fixed in the fixtures: 0002dc5, b6f8cef.
- **49807915231, this branch at 0002dc5:** cancelled by the next dispatch.
- **49808107545, this branch at b6f8cef: green** (all jobs). `test-native`
  on windows-2022 and windows-2025:
  `PASS  native libs: SCM_RIGHTS between processes: receiver close, per-sender quota, authenticated stream queues`,
  the step that failed at 25d903b (`unix_rights_process_test`, which holds the
  abstract cases; a passing step prints only its PASS line);
  `windows-host-contracts` ran the new `local_listener_test` step with
  `cl /std:c++17 /W4 /WX`; `artifact-preflight (native)` ran
  `test_local_listener.py --sanitize`; `framework` passed with the fixture fixes.
- **49739829464, `ci/abstract-unix-r2-test-only` at e8276b4** (5b75951 has the
  tree of 6f7166e: the new tests without b46d262; e8276b4 adds 16f27f1's test):
  fails where intended. `artifact-preflight (native)`:
  `tests/native/abstract_names_test.cc:19:10: fatal error: ../../compat/binder/abstract_names.h: No such file or directory`,
  `FAIL  abstract names: build failed`. `windows-host-contracts` (both images):
  `tests\native\abstract_names_test.cc(19): fatal error C1083: Cannot open include file: '../../compat/binder/abstract_names.h'`.
  `test-native` (windows-2022), the only failing check of the shard, on real
  Windows with a real binderd and real child processes:

  ```
    abstract: a child holds the transferred listener                         ok
    abstract: after this process closes it, the name is still bound (the child holds it) FAIL
    abstract: and still accepts connections                                  FAIL
  ABSTRACT_LAST_REFERENCE bind_attempts=1
  unix rights processes: 750 checks, 2 failures
  ```

  The other abstract cases already pass on the per-application design there,
  because every process of that test shares one identity (no launch policy, no
  `GESHER_APP_PACKAGE`). The run's `package` job also failed, in
  `PortableRuntimeChecks.ps1:433` "Wrong password was not refused by actual
  authority authentication" (the exit code was the expected 86; the prompt count
  differed), which does not touch sockets; see the feat run below for comparison.

## Not verified

- `local_listener.h` is not used by any production path yet: no protected app
  can bind or connect an abstract name through the broker. Its behavior on
  Windows is only the MSVC host test.
- The (a) fix was diagnosed from the code and the failing CI output, not from a
  run here; CI 49808107545 is its evidence. The `ABSTRACT_CONNECT` diagnostic
  lines are printed only into the step's own output, which CI shows for
  failing steps only.
- The three Java fixture fixes (0002dc5, b6f8cef) were not compiled here (they
  need the framework build); the CI `framework` job compiled and ran them.
- Nothing ran on Windows from this session; MSVC `/W4 /WX` of the new test, the
  `peer_launch_policy_test` run, the protected probes and the installed launches
  (HUMAN_TEST.md section 0) are CI or manual.
- `services_natives.cc` and the Java changes were not compiled here (they need
  the full framework build); only CI's build job compiles them.
- The shared namespace covers only the unprotected runtime's managed stream
  sockets. The protected runtime (the default install) and broker-less processes
  still have per-application names; steps (b)-(e) in "Status".
- No run here or in CI enrolls two apps with launch policies in one unprotected
  broker, so EACCES between real apps is covered by the registry test and the
  policy table only; HUMAN_TEST.md section 5 gives the manual run.
- SO_PEERCRED on an abstract connection reports what the managed path reports
  for pathnames today; authenticated peer credentials through the relay are part
  of (b).
- The cohost standalone run and the contained standalone DEX do not send a launch
  policy; they fall in the unauthenticated class described above.
- The round-1 per-application mechanism's own open items remain until it is
  removed: 8.3 short names in the protected runtime, name lifetime across
  fork/exec/SCM_RIGHTS, and Winsock's error for a vanished socket file.
