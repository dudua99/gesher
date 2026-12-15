# Issue #733: abstract AF_UNIX socket names (part 1: the namespace)

Read RULES.md first (including "Code style: modern and readable"). Branch
`feat/posix-abstract-unix` from `upstream/main`. Overlap check first (open PRs and recent
`main` commits touching `compat/posix/src/socket.cc`, `LocalSocket`, "abstract"); stop and
report if someone did it.

## The problem (gesher-runtime/gesher#733, filed by palmoni5)
`compat/posix/src/socket.cc` passes a Linux abstract name (`sun_path[0] == '\0'`) to Winsock
unchanged (`MapUnixPath`, called from connect, bind and sendto), and Winsock rejects it. Any
guest code that binds or connects to an abstract name fails. Note that this is wider than
WebView DevTools: `android.net.LocalServerSocket(String)` and `LocalSocket` with the default
`LocalSocketAddress.Namespace.ABSTRACT` use the abstract namespace (verify in
`frameworks/base/core/java/android/net/LocalSocketAddress.java` and the libcore/JNI side, quote
lines), and native SDKs use it for single-instance locks and local IPC.

## Contract (quote your sources)
Linux `unix(7)` "Abstract sockets" and the kernel's `net/unix/af_unix.c` (GitHub mirror
`torvalds/linux`), bionic where it matters:
- The name is the `addrlen - offsetof(sun_path)` bytes after the leading NUL, not
  NUL-terminated; embedded NULs are part of the name.
- `bind` of a name already bound gives `EADDRINUSE`; `connect` to a name nobody listens on gives
  `ECONNREFUSED`; the name disappears when the bound socket closes, with nothing left on disk.
- `getsockname` / `getpeername` / `accept`'s address return the abstract form with the exact
  length.
- Autobind: `bind` with `addrlen == sizeof(sa_family_t)` assigns a unique abstract name
  (5 hex digits on Linux); decide whether Gesher needs it (who calls it?) and say why.
- Socket types: check what Gesher does for AF_UNIX `SOCK_DGRAM` / `SOCK_SEQPACKET` today (Windows
  AF_UNIX is stream-only) and keep the abstract form consistent with that.

## Scope and isolation (decide, then document the decision in the PR)
Guest processes are separate Windows processes, so the namespace must work across the processes
of one Gesher environment (one Windows user's profile; also the protected runtime, where apps run
in AppContainers). On Android all apps share one network namespace, but SELinux/MLS stops an app
from connecting to another app's sockets. Prefer the scope that keeps Gesher's isolation: an
app's processes share its names; another app gets `ECONNREFUSED`, never access. Look at how the
protected runtime already scopes per-app files and brokered handles (`compat/posix/src/binder.cc`
`IsInstalledApplication`, the storage policy) before choosing a location. Candidate design: map
each name to a hidden AF_UNIX file path under the scope's private directory (hash of the name),
serialize bind per name across processes (a lock file or named mutex), treat a leftover file
with no listener as free (a crashed owner), delete the file when the bound socket closes. A
broker is the alternative; justify the choice either way. No change to Windows ACLs or to
isolation.

## Out of scope (say so in PR_BODY as a follow-up)
The `gesher-app devtools PACKAGE` bridge from the issue's second bullet. Mention it, do not
build it here.

## Tests (bug-fix procedure is binding: test first)
1. A Windows host test without UI driving the production socket code (the existing native socket
   tests show how; find them under `tests/native` and how `ci.yml` builds them): bind/listen/
   connect/accept on an abstract name, `getsockname`/`getpeername` forms and lengths, a name with
   an embedded NUL, `EADDRINUSE`, `ECONNREFUSED`, rebind after close, no file left behind, a stale
   leftover from a killed owner, and connect from a second process. Commit it first; it must fail
   on main.
2. If a dex-level harness exists for `LocalServerSocket`/`LocalSocket` (search `tests/`), add a
   round trip there too.
3. `git log -S` on `MapUnixPath`: say whether abstract names ever worked (no regression expected).

## Windows CI
You cannot run Windows binaries here. After pushing, try
`gh workflow run ci.yml -R dudua99/gesher --ref feat/posix-abstract-unix` (and the test-only commit
on a branch `ci/abstract-unix-test-only`) and watch the runs with `gh run list/view`; if `gh`
refuses, say so in your final message and the owner's session will dispatch them. Never end your
turn while a run you started is still running.

## Deliverables
Branch `feat/posix-abstract-unix` (test commit, then implementation); `notes/abstract-unix-pr`
with `PR_BODY.md` (Fixes the namespace part of #733; contract with links; before/after as the app
observes it, e.g. `LocalServerSocket("x")` throwing vs working; the scope decision; validation with
real output, failing-before shown; Not verified) and `HUMAN_TEST.md` (a tiny APK or `gesher-app`
probe with expected output). Final message: SHAs, decisions, test output before/after.
