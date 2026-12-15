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

**Not ready for approval.** This push is the first part of the redesign the
review asked for (RFC #713 order: tests, then structure, then behavior):

1. done: the connect decision as a pure policy, with a table test of every row;
2. done: the trusted launch policy (app class and seinfo target SDK) carried from
   the package manager into `peer::Registry::Enroll` and `ProtectedPeers::Register`,
   with no behavior change;
3. **not yet:** the shared namespace itself (broker registry, relay transport,
   last-reference release) and the removal of the per-application files. The
   round-1 per-application mechanism is still in the branch and is still the
   merge blocker the review names.

Proposed split for the rest, each its own test-then-change pair on this branch:
(a) the broker `AbstractNames` registry with bind/connect/EACCES over the existing
unprotected managed listener path and the unauthenticated class; (b) the protected
runtime through the local relay (`CreateLocalPair`, listener backlog, readiness);
(c) last-reference release through the capability collector, including SCM_RIGHTS,
fork/exec and process death; (d) removal of `abstract_unix.{h,cc}`, the TEMP/hash
files and the 8.3 fallback; (e) real-Windows CI coverage for the four cases in the
review.

## Before and after, as the application sees it

After the whole redesign (target; not in this push):

| Operation | Round 1 (per app, in the branch now) | After the redesign |
| --- | --- | --- |
| app B binds a name app A holds | binds its own copy | `EADDRINUSE`, as on Android |
| app B (target 34) connects to app A's name | `ECONNREFUSED` (empty namespace) | `EACCES` (MLS) |
| two apps both targeting 26-27, or both < 26, connect | `ECONNREFUSED` | allowed (same domain and level) |
| a 26-27 app connects to a < 26 app | `ECONNREFUSED` | `EACCES` (domains differ) |
| `system_server` and an app, either direction | `ECONNREFUSED` | `EACCES` (no TE allow) |
| a listener passed by fork/exec/SCM_RIGHTS | loses its name when the binder closes it | keeps it until the last reference |
| same app, any process | allowed | allowed |

This push: no application-visible change. The launch wires carry one more word.

## Changes in this push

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

## Validation

Host, Linux, this branch at e9a050f (real output):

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
- **49653792828, this branch at e9a050f:** final run, result below.

## Not verified

- Nothing ran on Windows from this session; MSVC `/W4 /WX` of the new test, the
  `peer_launch_policy_test` run, the protected probes and the installed launches
  (HUMAN_TEST.md section 0) are CI or manual.
- `services_natives.cc` and the Java changes were not compiled here (they need
  the full framework build); only CI's build job compiles them.
- The launch policy is carried but not used: no abstract-socket behavior changed,
  and the shared namespace, its lifetime and the protected transport are not
  implemented (see "Status").
- The cohost standalone run and the contained standalone DEX do not send a launch
  policy; they fall in the unauthenticated class described above.
- The round-1 per-application mechanism's own open items remain until it is
  removed: 8.3 short names in the protected runtime, name lifetime across
  fork/exec/SCM_RIGHTS, and Winsock's error for a vanished socket file.
