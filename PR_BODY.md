# posix: abstract AF_UNIX names, kept per application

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

## Before and after, as the application sees it

| Operation | Before | After |
| --- | --- | --- |
| `new LocalServerSocket("x")` | `IOException` (EOPNOTSUPP): Gesher's `LocalSocketImpl` natives (`compat/framework/local_socket.cc`) refused `Namespace.ABSTRACT` | binds and listens |
| `LocalSocket.connect(new LocalSocketAddress("x"))` to a bound name | `IOException` (EOPNOTSUPP) | connects, also from another process of the same app |
| native `bind`/`connect` with `sun_path[0] == '\0'` | the name reached Winsock unchanged (`MapUnixPath`) and Winsock refused it | works |
| bind of a name already bound (any process) | n/a | `EADDRINUSE` |
| connect to an unbound name, or to another app's name | n/a | `ECONNREFUSED` |
| `getsockname`/`getpeername`/`accept` address | n/a | the abstract form with its exact length, embedded NULs kept |
| name after the bound socket closes | n/a | free again, nothing left on disk |
| `Namespace.RESERVED` (init's `/dev/socket`) | EOPNOTSUPP | EOPNOTSUPP, unchanged |

`git log -S MapUnixPath` shows abstract names never worked: they have passed
through unchanged since the oldest commit in history (059f120f8), so this is
not a regression.

## Scope decision: per application, through the file system

On Android all apps share one network namespace, but SELinux/MLS stops an app
from connecting to another app's sockets. Gesher keeps that isolation and needs no broker:

- **Location.** Each name is a hidden AF_UNIX socket file `gu-<16 hex>` in the
  process's `TEMP` directory, named by SHA-256 of the application's identity
  (`GESHER_APP_PACKAGE`, `ANDROID_DATA`) and the name's bytes. The protected
  runtime already sets `TEMP` per application
  (`protected_runtime_session.cc`, `Temporary(entry)` = `tmp\<package>.<installation>`,
  granted only to the app's AppContainer SID, and the same path for every
  process of the app, children included). So an app's processes share its names,
  and another app looks only in its own `TEMP`: it gets `ECONNREFUSED` and never
  gets access. On the developer device and in standalone runs, where all apps
  already run as one Windows user, the identity in the hash keeps applications
  apart. No Windows ACL changes, and isolation is unchanged.
- **Binding.** `bind` opens `gu-<hash>.lock` with no sharing and
  `FILE_FLAG_DELETE_ON_CLOSE`. A second binder in any process gets
  `ERROR_SHARING_VIOLATION`, which becomes `EADDRINUSE`. Windows closes the handle
  when the owner dies, so a crashed owner's name is free: the next `bind` removes
  the leftover socket file under the lock. Closing the bound socket deletes the
  socket file before it releases the lock.
- **Connecting.** No socket file means `ECONNREFUSED`. A dead owner's file is
  refused by Winsock itself.
- **Names.** The description keeps the abstract name it bound and the one it
  connected to, so `getsockname`/`getpeername` report those instead of the hidden
  file. In the managed (broker) path, binderd publishes and returns abstract
  names whole (`ManagedBind`, `BoundNameSnapshot`, the accept reply).
- **Why not a broker:** the file system already reaches across the app's
  processes with the right ACLs, and the name dies with its owner without any
  new IPC. A broker would add a new trusted service for no isolation gain.
- **sun_path length:** the protected runtime's `TEMP`
  (`%ProgramData%\Gesher Protected Android\<SID>\tmp\<package>.<installation>`) can
  exceed 108 bytes. The directory's 8.3 short name is used then. If the volume
  has no short names, `bind`/`connect` return `ENAMETOOLONG` (an honest failure,
  never truncation). See "Not verified".
- **Autobind:** not provided (unchanged). No Gesher code and none of the AOSP
  code Gesher builds uses it; say so if an app needs it.
- **Socket types:** Windows AF_UNIX has only `SOCK_STREAM`;
  `socket(AF_UNIX, SOCK_DGRAM|SOCK_SEQPACKET)` already fails natively (only
  socketpairs exist), and abstract names stay stream-only too.

## Changes

- `compat/posix/src/abstract_unix.{h,cc}` (new, Win32 only): scope, hashed
  location with the 8.3 fallback, the `Binding` reservation (its owner pid
  guards against fork copies), and `FindListener`.
- `compat/posix/src/socket.cc`: `bind` goes to `BindAbstract`, and `connect`/`sendto`
  map through `MapAbstractTarget`. `getsockname`/`getpeername` report the abstract
  name. A structural commit first splits `ManagesUnixBind`/`BindNative` out of
  `bind` with no behavior change.
- `compat/posix/src/socket_internal.h`: `abstract_binding`, `abstract_local`,
  `abstract_peer` on `SocketDescription`.
- `compat/posix/src/unix_rights.cc`, `compat/binder/binderd.cc`,
  `compat/binder/socket_bound_connect_broker.inc`: the broker carries abstract
  names whole (bind publication, bound-client snapshot, accept reply).
  `ManagedSocketBind` allocates nothing new, because the cancellation harness checks it.
- `compat/framework/local_socket.cc`: `Namespace.ABSTRACT` is built as libcutils
  builds it, with no `unlink`; RESERVED stays EOPNOTSUPP.
- `docs/network.md`: "Abstract AF_UNIX names (#733)".
- CI: `windows-host-contracts` builds and runs `tests/native/abstract_unix_windows_test.cc`.

Commits: three test commits come before the implementation, then the
structural split, then the fix:
19ad3c966, dfee9560f, 028647bfb (tests), 36eabfbc3 (refactor), 2a45ec0bc (test),
c45055067, 6cc788a44 (implementation).

## Validation

Host (Linux, this branch, real output):

```
$ python3 tools/test_named_recvfrom.py --sanitize
...
getsockname reports the bound abstract name, not its hidden socket file: ok
getpeername reports the abstract name connected to, not its hidden socket file: ok
an abstract target never makes an unconnected socket report a peer: ok
a pathname socket keeps the name Winsock reports: ok
the broker's published abstract local name keeps its length: ok
the broker's published abstract peer name keeps its length: ok
RecvBuffers source contracts: 58 checks, 0 failures

$ python3 tools/test_named_recvfrom.py --source-ref upstream/main
RecvBuffers source contracts: 58 checks, 2 failures

$ python3 tools/test_socket_control_busy.py --sanitize
socket bind/listen/shutdown admission: 481 checks, 0 failures
```

Failing before (at 2a45ec0bc, the test commit before the fix):

```
FAIL socket control: managed bind sends one request for the public name
FAIL socket control: an abstract name is published whole, without a NUL added
FAIL socket control: managed bind sends one request for the public name
FAIL socket control: the empty abstract name is the NUL alone
socket bind/listen/shutdown admission: 481 checks, 4 failures
```

The refactor commit alone: `test_socket_control_busy.py --sanitize` 471 checks, 0 failures.
Unchanged sibling suites on the final tree: socket_io_broker 1202/0,
socket_bound_connect 163/0, socket_shared_lifecycle 93/0,
unix_rights_delivery 438/0, socket_partial_acquisition 479/0,
socket_pending_lifetime 40/0, socket_control_contract PASS, socket_timeout
PASS, binder_output_ownership 1784, binder_reply_allocations 149 PASS,
named_sweep_snapshot 0 failures, rights_process_quota 15/0.

Compilation: llvm-mingw 20261006 with `-Wall -Wextra -Werror` and the project's
definitions: `abstract_unix.cc`, `socket.cc`, `unix_rights.cc`, `winsock.cc`, `fd.cc`,
`socket_state.cc`, `binderd.cc`, `local_socket.cc` (against stand-in JNI headers),
and the Windows test as C++17.

Windows CI (`windows-host-contracts`, MSVC `cl /std:c++17 /W4 /WX`, both
images): see "CI" below.

## CI

Pending: ci.yml runs 49545176762 (this branch, 6cc788a44) and 49545199063 (ci/abstract-unix-test-only, 2a45ec0bc, the tests without the fix) were dispatched; results to be filled in.

## Not verified

- Nothing ran on Windows from this session. The Windows host test runs only in CI
  (above) and in HUMAN_TEST.md.
- `LocalServerSocket`/`LocalSocket` on ART: `FrameworkLocalSocketTest`
  (tests/dex-framework) has the abstract round trip, but it runs only in the
  Windows test tracks. Not run here.
- The protected runtime: AppContainer access to the hidden files in the app's
  `TEMP`, a second app getting `ECONNREFUSED`, and whether the 8.3 short path exists on
  the data volume (otherwise `ENAMETOOLONG`). HUMAN_TEST.md covers these.
- The managed (developer-device broker) path with an abstract name end to end:
  binderd binding the hidden file under caller impersonation, and a client bound
  to an abstract name connecting (bound connect). Only host fixtures and compilation cover it.
- A listening socket that outlives the binding process (fork, exec, SCM_RIGHTS)
  keeps its connections but loses its name when that process closes it.
- A race where the owner closes while a client connects can surface Winsock's own
  error for a vanished socket file rather than `ECONNREFUSED`.
- Binding the same socket twice to the same abstract name gives `EADDRINUSE` (Linux: `EINVAL`).
