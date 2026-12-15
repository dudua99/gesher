# Issue #740: arm64 guest fork inside dalvikvm, a child intermittently fails

Read RULES.md first. Branch `fix/arm64-fork-child` from upstream `main` (`2a0d9cc81` or newer).
Overlap check first (open PRs, upstream branches, recent `main` commits touching the arm64 fork
path, `compat/posix/src/process.cc` fork, atfork/fork-lock registrations, the arm64 translator's
thread state); stop and report if someone is on it.

## The issue (gesher-runtime/gesher#740, filed by palmoni5)
`tests/windows/tracks/47-arm64.ps1`, check "arm64: guest fork inside dalvikvm (ART threads
running); children compute and exit" (`gesher.Arm64Fork` + `libarm64fork.so`), fails
intermittently: one of 20 children neither reports success nor hangs. Seen in CI run 46295956082
(test-native, windows-2025, 2026-11-29); it passed on windows-2022 in the same run and on most
runs:
```
FAIL children allocate on several threads while the parent's threads churned the heap at the fork: ok=19 hung=0
arm64_fork_exec: 1 check(s) failed
Arm64Fork failures=1
```
The harness now retries a failed check once and reports a retried pass as intermittent, so the
warning stays. The issue asks that the test also report the failing child's exit status or
signal. Real apps that fork from a multithreaded process (PairIP, Spoke) would hit the race.

## The work, in order (bug-fix procedure is binding)
1. **Make the failure say what happened.** Change the probe so a failing child reports its exit
   status or terminating signal, its last completed step, and (if it crashed) the fault address and
   module if the existing crash reporting can give them. Test commit first; this is itself the
   first deliverable even if step 2 does not reproduce.
2. **Reproduce.** The CI log history first: search recent `ci.yml` runs on upstream and the fork
   (`gh run list`, `gh run view --log` for test-native jobs) for "intermittent" or this check's
   FAIL line, and count how often it happens on each image. Then a fork-only branch
   `ci/arm64-fork-repro` that runs this check many times (for example 30 runs of the 20 children)
   on both images with the new reporting. Keep the CI cost bounded: at most 4 dispatches for
   reproduction; say in the report how many children failed of how many.
3. **Root cause.** With the child's status in hand, find the race: allocator or heap locks, thread
   caches or TLS held by another parent thread at the fork, a fork-lock registration that is
   missing (`ForkLockRegistration`, `kForkOrder*`), the arm64 translator's per-thread state, or
   ntdll state the clone inherits mid-update. Read how the existing fork locks are taken
   (`compat/posix/src/process.cc`, `ofd.cc`'s capture lock as an example) and `git log -S` the
   relevant registration: say whether this ever passed reliably and what changed (regression first).
4. **Fix at the root**, not a retry or a longer timeout. A deterministic test that forces the
   window (for example a test hook that holds the suspected lock on another thread at the fork)
   must fail before the fix and pass after; keep the 20-child check too.
If step 2 cannot reproduce within the budget, stop after step 1: deliver the reporting change
as its own branch and notes, and list in the report what the failing child would need to show.

## CI
Dispatch `ci.yml` on the fix branch; keep `ci/arm64-fork-test-only` (the new tests without the
fix) to show them failing. Known flakes you may rerun once: DNS 10013, WebView2
AuthenticationException, microg-gms on one image. Never end your turn while a run you started is
running.

## Deliverables
RULES.md "Deliverables": `notes/arm64-fork-child-pr` with `PR_BODY.md` ("Fixes #740" only if
the root cause is fixed and shown; otherwise "Refs #740"), real CI output with failure counts
before and after, and "Not verified". No UI. No PR and no GitHub comments from this session.
