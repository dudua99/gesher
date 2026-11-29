# Wave 0 guards: registration checks that fail loudly (architecture RFC gesher-runtime/gesher#713)

Read RULES.md first (including the new "Code style: modern and readable" section). Branch
`test/registration-guards` from `upstream/main`. Plain pushes to `origin`, never force.

## Why
Two silent-failure paths exist today (findings at upstream `5769a4e5`):
- `StandIn.of(iface, impl)` looks up the generated stub `com.gesher.server.stub.<SimpleName>Stub`
  by simple name (`app/java/com/gesher/server/StandIn.java:138`). If StubGen did not generate it
  (the list in `app/build.sh:90-125`), it silently falls back to a plain `Binder` that serves only
  its own process (`StandIn.java:105-110`). Suspected instance: `IPrintManager` is wrapped at
  `Services.java:226` but is not in the StubGen list, so printing from an app process in the
  default multi-process mode would not reach the service.
- `RegisterGesherNatives` (`compat/framework/services_natives.cc:48-61`) returns 0 when
  `FindClass` fails, and `android_runtime.cc:1308-1314` also skips missing classes. A renamed or
  misspelled class drops its natives with no failure.

## 1. Guard: every StandIn interface has a stub (commit: `test(services): ...`)
Find every `StandIn.of(<X>.class, ...)` and every other path that relies on a generated stub
(read `StandIn.java`, `Services.java`, `app/gen/StubGen.java`, `app/build.sh`). Check that each
such interface is in the StubGen list. An interface that is intentionally same-process only must
be on an explicit allowlist in the checker, with a one-line reason each (e.g. the cases at
`Services.java:147-152,246-249` - verify what they are). First look at
`tools/audit_services_jni.py` (it already checks text in `Services.java` and `SystemServer.java`,
around lines 419-525): extend it if that is the natural owner, otherwise add a focused tool and
wire it exactly the way comparable checks are wired (`ci.yml`, `tools/ci/preflight_plan.py` and
its test). The check must fail today on `IPrintManager`; say in the commit message which
interfaces it flags.

## 2. Guard: every JNI registration names a class and methods that exist (commit: `test(jni): ...`)
Collect, under `compat/`, every class name used for registration (`RegisterGesherNatives`,
`RegisterMethodsOrDie`, `jniRegisterNativeMethods`, `gRegJNI` rows, `FindClass` in builtin
libraries' `JNI_OnLoad`) together with its `JNINativeMethod` rows (name + descriptor). For every
`com/gesher/...` class, check that the Java class exists under `app/java` and declares a `native`
method with that name and a matching descriptor. Framework/AOSP classes cannot be checked here:
list them as out of scope in the tool's output, do not guess. Every mismatch you find is a
potential bug: record each in `notes/registration-guards-pr/FINDINGS.md` (file:line both sides,
what breaks at run time). Do not fix them in this branch unless the fix is a one-line obvious
typo; if the guard must pass in CI, put remaining ones on an allowlist that references FINDINGS.

## 3. The print fix, prepared but separate (commits: `test(print): ...` then `fix(print): ...`)
On the same branch, after the guards:
- A regression test through ART: an app-process call reaching the print service. Follow
  `tests/apps/*` (fixture app + `build.sh`) and `tests/windows/tracks/*.ps1` (see how
  `tests/windows/tracks/62-hello-keys.ps1` or similar tracks launch a fixture with
  `dalvikvm ... com.gesher.app.Launcher launch <apk>` and parse its log). The fixture calls
  `getSystemService(PrintManager.class)`: `getPrintJobs()` and a `print(...)` with a trivial
  `PrintDocumentAdapter`, printing one line per answer. Read `PrintManagerService`,
  `PrintSpooler`, `docs/print.md` for what a working call returns on a runner (which may have
  "Microsoft Print to PDF") and assert exactly that. Wire the track into the shard manifest
  `tests/windows/test-shards.json` the way the newest tracks are.
- The fix: add `android.print.IPrintManager` to the StubGen list in `app/build.sh` (check the
  generated stub compiles: StubGen output for this interface must not reference classes the
  framework lacks; if it does, say so and stop).
- The owner reproduces on a real Windows machine before any PR: write the exact steps in
  `HUMAN_TEST.md` (which APK, how to launch it in an installed Gesher, which log lines show the
  bug before the fix and the working call after).

## Deliverables
Branch `test/registration-guards`; branch `notes/registration-guards-pr` with `PR_BODY.md`
(two PRs described separately: guards; print fix), `HUMAN_TEST.md`, `FINDINGS.md`. Final message:
what each guard flags at upstream main, test output, file list per commit, not verified.
