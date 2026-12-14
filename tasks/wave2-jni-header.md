# Wave 2a: one JNI registration header and shared JNI helpers (RFC gesher-runtime/gesher#713)

Read RULES.md first ("Code style: modern and readable"). The maintainer accepted the RFC direction
("Each PR will be reviewed individually"). Wave 0 (guards #762, docs #755) is merged. This is the
first foundation PR. **No behavior change.** Branch `refactor/gesher-jni-header` from `upstream/main`.
Overlap check first (RULES.md); stop and report if someone already did this.

## Facts at upstream main (re-verify, line numbers move)
- `RegisterGesherNatives` is defined in `compat/framework/services_natives.cc` (around 48-61) with
  no header: about 15 files declare it themselves (`compat/devices/hello_jni.cc`, `print_jni.cc`,
  `compat/shell/shell_natives.cc`, ...). `git grep -n "int RegisterGesherNatives(JNIEnv"`.
- Duplicated JNI helpers: `SetInt` in `bluetooth_jni.cc`, `hello_jni.cc`, `speech_jni.cc`,
  `speech_recognition_jni.cc`, `webauthn_jni.cc`; identical `NewString`/`StringOf` in `speech_jni.cc`
  and `speech_recognition_jni.cc`; Java-string-to-wide conversions `WideString`
  (`webauthn_jni.cc`), `Str` (`print_jni.cc`), `Wide` (`compat/net/windows_proxy.cc`). Find every
  other copy with grep before deciding the set.
- ADR 0006 (System V JNI ABI) and ADR 0013 (one ordered table, `GESHER_JNI`) bind this work.
  `compat/devsvc/devsvc_natives.cc` (around 521-526) documents a crash caused by a wrongly wrapped
  function: read it so the helpers do not repeat it.

## Do
1. `compat/framework/include/gesher_jni.h` (or the location the cmake include paths make natural:
   check how `framework_runtime`, `devices`, `print`, `shell`, `net` targets see headers): declares
   `RegisterGesherNatives` exactly as defined today (same signature, same behavior: a missing class
   stays skipped - changing that is an open RFC question, not this PR), and the shared helpers,
   `inline` in the header or defined once in an existing source of `framework_runtime`. Names say what
   they do (e.g. `SetIntElement(env, array, index, value)`, `WideStringOf(env, jstring)`,
   `NewJavaString(env, const wchar_t*)`), each with one short comment.
2. Replace every local declaration and every duplicated helper with the header. Keep each call's
   behavior byte-for-byte: compare the old bodies first; where two "copies" differ (null handling,
   length limits, exception clearing), keep the difference explicit (a parameter or two helpers) and
   say so in the commit message. Do not touch table entry forms (`GESHER_JNI` vs others) in this PR.
3. Compile: llvm-mingw (pinned in ci.yml, `LLVM_MINGW_NAME`) cross-compile every touched `.cc` with
   the flags the cmake target uses (`-std=c++23 -fno-exceptions -Werror ...`, read them from
   `compat/*/*.cmake` and `CMakeLists.txt`), against the AOSP/nativehelper headers the build uses (use
   the same stubs approach earlier agents used if the AOSP tree is not available, and say so).
   Run `tools/check_jni_registrations.py` (must stay 0 problems) and its tests, plus every host test
   that covers a touched file (`grep -l <file> tools/test_*.py`).
4. A guard so it cannot regress: extend `tools/check_jni_registrations.py` (or its test) to fail when
   a `compat/` source declares `RegisterGesherNatives` itself instead of including the header.

## Deliverables
Branch `refactor/gesher-jni-header` (separate commits: header; adoption per module; guard);
`notes/gesher-jni-header-pr` with `PR_BODY.md` (Refs #713 wave 2; before/after: no behavior change;
per-helper notes on differences kept; compile and test output; Not verified: the full Windows build
and runtime run only in CI - the owner starts it) and nothing else. Final message: head SHA, files
changed per commit, what was compiled with which flags.
