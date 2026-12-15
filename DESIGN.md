# #733 round 2: one shared abstract AF_UNIX namespace per Gesher environment

Status: design for review, written before any code. Base: `feat/posix-abstract-unix` at
`2d8e46a7f` (PR #862 head, including palmoni5's frozen-identity fix). It follows the
maintainer's decision on #862 (15:40 UTC): *"keep one shared abstract namespace per Gesher
environment, as on Android, with authorization and isolation enforced when connecting"*, and
the four-point redesign in the 15:52 comment.

**Three questions in section 7 need a maintainer decision before implementation.** The review
says to authorize connections using "authenticated launch identity (and trusted SDK/policy data
where the Android access rules require it)". The Android rule (section 2) does need the target
SDK and the app's SELinux class. Neither broker identity record carries them today (section 3).
This round therefore stops at this document, as the task allows. No code has been written yet.

## 1. What an application observes on Android

Linux (`torvalds/linux` v6.12, `net/unix/af_unix.c`) keeps abstract names per network
namespace (`struct net *net = sock_net(sk);` in `unix_bind_abstract`). Every Android app is in
the initial network namespace, so all apps share one table:

- bind of a taken name: `if (__unix_find_socket_byname(net, addr->name, addr->len, new_hash)) goto out_spin;` ... `out_spin: ... err = -EADDRINUSE;`.
  There is no security check on the name. **Collisions are global**: app B binding a name app A
  holds gets EADDRINUSE, whether or not B could connect to it.
- connect to an unbound name: `unix_find_abstract`: `if (!sk) return ERR_PTR(-ECONNREFUSED);`.
- connect to a bound name: `unix_stream_connect` calls
  `err = security_unix_stream_connect(sk, other, newsk); if (err) { ... goto out_unlock; }`.
  SELinux (`security/selinux/hooks.c`, `selinux_socket_unix_stream_connect`):
  `err = avc_has_perm(sksec_sock->sid, sksec_other->sid, SECCLASS_UNIX_STREAM_SOCKET, UNIX_STREAM_SOCKET__CONNECTTO, &ad);`.
  A denial returns **EACCES** to the caller. The name stays bound and owned by the listener.
- the name is freed when the last reference to the bound socket closes (unix(7): "Abstract
  sockets automatically disappear when all open references to the socket are closed").

Defaults: `LocalSocketAddress(String name)` is `this(name,Namespace.ABSTRACT);`
(`frameworks/base` `core/java/android/net/LocalSocketAddress.java`, `android-16.0.0_r4`).

## 2. Who may connect to whom on Android (`system/sepolicy`, `android-16.0.0_r4`)

A socket carries its creator's context, so `connectto` compares the connecting process with the
process that created the listener. Two rules must both allow it:

- **Type enforcement.** `private/domain.te`:
  `allow domain self:unix_stream_socket { create_stream_socket_perms connectto };`.
  Apps get no other general `connectto` on apps. `private/app.te` allows already connected
  sockets passed between apps, without `connectto`: "Already connected, unnamed sockets being
  passed over some other IPC hence no sock_file or connectto permission ...
  `allow appdomain appdomain:unix_stream_socket { getopt getattr read write shutdown };`".
  So the two processes must be in the **same SELinux domain**.
- **MLS.** `private/mls`: "Stream connect: Client must be equivalent to server unless one of
  them is trusted." `mlsconstrain unix_stream_socket { connectto } (l1 eq l2 or t1 == mlstrustedsubject or t2 == mlstrustedsubject);`
  So they must also have the **same level**.

The domain and level come from `private/seapp_contexts`:

```
user=_app minTargetSdkVersion=34 domain=untrusted_app type=app_data_file levelFrom=all
user=_app minTargetSdkVersion=32 domain=untrusted_app_32 type=app_data_file levelFrom=all
user=_app minTargetSdkVersion=30 domain=untrusted_app_30 type=app_data_file levelFrom=all
user=_app minTargetSdkVersion=29 domain=untrusted_app_29 type=app_data_file levelFrom=all
user=_app minTargetSdkVersion=28 domain=untrusted_app_27 type=app_data_file levelFrom=all
user=_app minTargetSdkVersion=26 domain=untrusted_app_27 type=app_data_file levelFrom=user
user=_app domain=untrusted_app_25 type=app_data_file levelFrom=user
user=_app isPrivApp=true domain=priv_app type=privapp_data_file levelFrom=user
user=_app isPrivApp=true name=com.google.android.gms domain=gmscore_app type=privapp_data_file levelFrom=user
user=_app seinfo=platform domain=platform_app type=app_data_file levelFrom=user
```

("levelFrom=all determines the level from both UID and user ID. levelFrom=user determines the
level from the user ID.")

What this means for ordinary (untrusted) apps in one Android user:

| Listener | Connector | Android result |
|---|---|---|
| any process of UID u | another process of UID u (same app, or `sharedUserId` apps with the same target-SDK domain) | allowed |
| app A, targetSdk >= 28 | app B (different UID) | EACCES (levels differ) |
| app A, targetSdk 26-27 | app B, targetSdk 26-27 | **allowed** (both `untrusted_app_27`, level per user) |
| app A, targetSdk < 26 | app B, targetSdk < 26 | **allowed** (both `untrusted_app_25`, level per user) |
| app A, targetSdk 26-27 | app B, targetSdk < 26 | EACCES (domains differ) |
| app A, targetSdk >= 28 | same UID but a different target-SDK domain | not reachable in practice: one UID has one target SDK unless `sharedUserId` packages differ |

"Authorization when connecting" therefore means: the broker records, for each bound name, the
**connect class** of the process that created the listening socket, and admits a connect only
when the connector's class equals it. Otherwise connect fails with EACCES and the binding is
untouched. A connect class is (domain bucket from the target SDK and app class, level), where
the level is the UID for `levelFrom=all` domains and the Android user for `levelFrom=user` ones.

## 3. What Gesher has today (read at `2d8e46a7f`)

- **Per-app files (the code to remove).** `compat/posix/src/abstract_unix.{h,cc}` hashes
  (package, data root, name) into a hidden `gu-<hash>` socket file in the frozen TEMP directory,
  with a `.lock` file held by the binding process, and falls back to the TEMP directory's 8.3 short
  name (`GetShortPathNameW`) when the path does not fit `sun_path`. `socket.cc` maps abstract
  bind/connect onto that file, and `ManagedBind` publishes the public abstract name for it.
  All of this is replaced, not kept beside the broker registry.
- **Broker identity.** The unprotected broker authenticates a pipe client through
  `peer::Registry::Authenticate` → `Peer{process, generation, role, uid, installation, package}`
  (`compat/binder/peer_registry.h`), enrolled only by the private launcher channel. The protected
  broker authenticates through `ProtectedPeers::FindClient` → `ProtectedPeer{pid, uid, role,
  installation, package}` (`compat/binder/protected_peers.h`), registered by the protected
  authority. `NetworkIdentity()` in `binderd.cc` gives both as one `NetworkCaller` with `uid`,
  `pid`, `installation`, `live()`. **Neither record has the target SDK or an app class
  (privileged/platform/GMS).** The target SDK exists in the protected launch request
  (`protected_runtime_wire.h` `target_sdk`, passed to the child as `--target-sdk`) and in the
  guest (`application_target_sdk.h`), but the guest value is not trusted and the authority does
  not pass it on to `ProtectedPeers::Register`. The registry is optional (`g_peer_registry` may
  be null); without it callers have no authenticated identity at all.
- **Unprotected managed listeners.** `ManagedBind` / `ManagedListen` (`binderd.cc`) bind a real
  Winsock AF_UNIX path inside the broker, keep the listener in `g_socket_listeners` /
  `g_listener_files`, and publish the public name into the shared socket view. The capability
  collector releases a bind-only socket "at the last external close". `ManagedUnixAvailable()`
  (`compat/posix/src/unix_rights.cc`) is `!ProtectedBinderEndpoint() && Doorbell() && Positions()`,
  so none of this runs in the protected runtime.
- **Protected local relay.** `CreateLocalPair` (`loopback_relay.h`, `loopback_datagram.inc`)
  joins two broker-validated placeholder sockets as a stream/datagram/seqpacket pair with
  `LocalCredentials{pid, uid, gid}` taken "only from the authenticated peer registry", and
  `LocalRightsHooks` (`enqueue/receive/discard/retire/collect`) for SCM_RIGHTS. The relay already
  defines `DatagramOperation::kListen` and `kAccept` for its loopback listener.
- **Last reference.** `SocketHandleCount()` counts real kernel handles to a socket identity,
  including fork inheritance, dup, staged rights groups and recipients;
  `CollectLocalRightsLocked()` and `socket_lifetime::Trace` treat an unknown count as reachable.
  `hooks.retire` fires when an endpoint's identity is retired.

## 4. Design

### 4.1 The registry
One `AbstractNames` table in the broker of the environment (the unprotected `binderd`, or the
protected broker; one environment runs one of them):

```
name bytes (1..107, NULs allowed) -> Binding {
  SocketIdentity witness;        // the bound endpoint's kernel identity (last-reference test)
  ConnectClass owner;            // frozen at bind from the authenticated caller, never from the guest
  Listener* listener;            // null until listen(); backlog of pending relay pairs
  Credentials creds;             // SO_PEERCRED of the creating process (pid, uid, gid)
}
```

- `bind(abstract)` sends the name and the endpoint to the broker. The broker authenticates the
  caller, checks the endpoint is an unbound AF_UNIX stream socket of that caller, then inserts
  under one lock: present → `EADDRINUSE` for every caller (global collisions); absent → bound,
  and the public name (`\0` + bytes, exact length) is published in the socket view as today.
- `connect(abstract)`: absent or not listening → `ECONNREFUSED`; `ConnectClass` differs →
  `EACCES` (section 7, Q3); otherwise the broker creates a relay stream pair (4.3), queues the
  server end on the listener's backlog, and completes the client end. Backlog full → `EAGAIN`
  for non-blocking, wait otherwise, as on Linux.
- `accept` takes the next queued server end; `getsockname` returns the listener's public name,
  `getpeername` on the accepted socket returns an unnamed peer (length 2) unless the client bound
  a name, and `SO_PEERCRED` returns the client's authenticated `LocalCredentials`.
- Guest code never sends a native path. The broker creates and names every native object.

### 4.2 Lifetime
A binding belongs to the bound socket, not the binding process. The name is released when the
broker's existing collection observes the witness unreachable: `SocketHandleCount()` equals the
broker's own internal handles, with no lane open and no in-flight rights entry holding it (the
same rule as `CollectLocalRightsLocked`), or when the relay's `retire` hook fires for that
identity. A listener carried through fork, exec or SCM_RIGHTS keeps its name. Process death
releases it only when the dead process held the last handle. An unknown handle count keeps the
name (conservative, as the collector does today). Pending, not yet accepted connections are reset
(`ECONNRESET` on the client) when the listener is retired.

### 4.3 Transport
- **Protected runtime:** extend the local relay. A listener is a relay host with a backlog;
  `connect` is `CreateLocalPair(kind=1)` between the client's placeholder and a broker-created
  placeholder that is queued on the listener and duplicated into the accepting process on
  `accept`. Readiness (`POLLIN` on the listener when the backlog is non-empty) uses the relay's
  existing status word. SCM_RIGHTS over accepted sockets uses the existing `LocalRightsHooks`.
- **Unprotected runtime:** the same registry and the same relay transport, so both runtimes have
  one implementation and one set of tests. The managed pathname listener code is not used for
  abstract names (it needs a native path, which is what the review rules out). Pathname sockets
  are unchanged.
- The QA-noted windows are kept closed by doing name lookup, class check, pair creation and
  backlog insertion under one broker lock, and by publishing the listener's readiness only after
  the queued end is complete (no accept of a half-created pair; no connect that succeeds against
  a listener being retired).

### 4.4 Removed
`abstract_unix.{h,cc}` (hash file names, `.lock` files, TEMP directory, `GetShortPathNameW`),
`ExternalStorageAbstractNamespaceIdentity()` and `AbstractNamespaceIdentity` in
`storage_policy`, the hidden-file branches in `socket.cc`, and the `actual` path for abstract
names in `ManagedBind`. palmoni5's fixes stay in substance: the authority is the broker's frozen
launch identity (stronger than frozen environment values), accepted sockets keep the public
name, and a refused connect leaves no abstract peer.

### 4.5 Tests (after the decisions)
Test commit before each behavior change (RFC #713 order).
1. Host contract fixtures (`tools/test_named_recvfrom.py`, `tools/test_socket_control_busy.py`):
   the registry as a pure table driven by the production code: global EADDRINUSE across two
   classes, same-class connect, other-class EACCES, unbound ECONNREFUSED, embedded NULs,
   107-byte names, release only at last reference (fork copy, rights in flight, exit of the
   binder while a child holds it), readiness only after a complete queued end.
2. Windows host test (`tests/native/abstract_unix_windows_test.cc`, MSVC `/W4 /WX` and
   llvm-mingw `-Werror`): the same against the real broker in the unprotected runtime with two
   enrolled UIDs.
3. Real protected runtime: the four cases from the review (two protected apps colliding,
   same-identity connect, denied connect, last-reference release; binary names; listener
   readiness) in the CI track that installs protected apps, if it can host two; otherwise in
   `HUMAN_TEST.md`.

## 5. Behavior change for applications (after)
- `new LocalServerSocket("x")` in app A, then in app B: B gets `IOException` (EADDRINUSE), as on
  Android. Before (per-app design): B silently got its own "x".
- `new LocalSocket().connect(new LocalSocketAddress("x"))` from app B to A's "x": `IOException`
  (EACCES) for targetSdk >= 28, as on Android. Before: ECONNREFUSED from an empty namespace.

## 6. Not in scope
The `gesher-app devtools PACKAGE` bridge from #733 (a trusted shell-side connector; needs its
own policy decision). Datagram/seqpacket abstract sockets keep today's behavior for AF_UNIX
datagram sockets (to be listed in the PR).

## 7. Decisions needed from the maintainer

**Q1. Which identities may connect (the connect class).** The Android rule needs the target SDK
and the app class, which the broker does not have.
- **(a) Same Android UID only.** Exact for every app targeting SDK 28 or newer, for
  `sharedUserId` groups, and for all processes of one app. Uses only `uid` already in both
  identity records. It is stricter than Android in one case: two different apps both targeting
  26-27 (or both < 26) get EACCES where Android allows the connect. This needs no authority
  change.
- **(b) The full AOSP class.** Add a trusted target SDK (and privileged/platform/GMS class, if
  Gesher grants those) to `peer::Registry::Enroll` and `ProtectedPeers::Register`, supplied by the
  launcher/authority from the installed package's parsed manifest, never from the guest. Then
  compute the domain bucket and level exactly as the `seapp_contexts` table above. This changes
  the authority's registration wire (security-sensitive) and should be its own PR first.
- **(c) (a) now, (b) as a tracked follow-up**, with the legacy cross-app case listed under "Not
  verified / known difference" in the PR.

My recommendation is (c). (a) never grants a connection Android would refuse, and the legacy
case it refuses is rare: only cross-package abstract IPC between apps targeting SDK 27 or lower.

**Q2. Callers without an authenticated application identity** (no registry, or a process the
registry does not know: standalone runs, tools, system_server).
- (a) They cannot bind or connect abstract names: `EACCES`. Safe, but standalone
  `gesher-app run` without the launcher loses abstract sockets that work on this branch today.
- (b) One shared "unauthenticated" class among themselves, still refused to and from any
  authenticated app. This keeps standalone runs working.
- (c) Per-process only.
My recommendation is (b) for the unprotected environment only. The protected runtime has no
unauthenticated callers.

**Q3. The errno for a denied connect.** Android returns `EACCES` (SELinux `connectto`). The
per-app design returned `ECONNREFUSED`, which also hides whether the name exists. My
recommendation is `EACCES`, as on Android. The name's existence is already visible to every app
through bind's global EADDRINUSE.
