## docs, tools: a foundation for Windows bridges (recipe, catalog, generator, WinRT await helper)

Branch `dudua99:feat/bridge-kit`, on `gesher-runtime/gesher` main `95fab797`.
Head: `58b934fd`. 4 commits, 7 files, all additive. No existing source or behavior
changes. The only edit to an existing file is two added steps in ci.yml.

## Android contract

This PR implements no Android contract and changes nothing an application observes.
It supports writing bridges that do, by matching the contracts at
`android-16.0.0_r4` (GitHub mirror `msft-mirror-aosp/platform.frameworks.base`):

- [`SystemServiceRegistry.java`](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/app/SystemServiceRegistry.java)
  (SHA-256 `bcac18fa…31af52`): every service it registers is in the catalog.
- [`Context.java`](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/content/Context.java)
  for service names.
- The WinRT parameterized-interface IID algorithm, checked against the IID
  `IAsyncOperation<UserConsentVerificationResult>` that #366's `hello_win.cc`
  declares. The base interface IIDs quoted in the recipe were checked against
  mingw-w64's `windows.foundation.collections.idl`.

## What it adds

| File | Purpose |
| --- | --- |
| `docs/bridges/README.md` | The recipe for a bridge, in order: choosing the contract (StandIn+StubGen service, system-server provider, engine package, NDK symbol); the truthful-capability checklist from CONTRIBUTING.md; the backend-interface pattern (`create()` null without natives, no production fakes); WinRT over its ABI (IIDs, parameterized IIDs, await and cancel, HSTRING, apartment, UI ownership); JNI registration and CMake; the three test layers with the `--source-ref` negative control; the PR body |
| `docs/bridges/catalog.md` | All 152 `SystemServiceRegistry` services, with Gesher's status on main (36 implemented, 7 stand-in, 109 missing), code references, the natural Windows API and in-flight PRs. Also module and direct-lookup services, key providers and intents, the upstream PR state on 2026-11-24, and the next 20 bridges ranked |
| `tools/new_bridge.py` | `service` / `provider` / `piid`. Writes skeletons that compile, plus host contracts with stand-ins and a negative control, a Windows host test, a probe, docs, and HUMAN_TEST/PR_BODY templates. Edits to existing files (`Services.java`, the StubGen list, `ContentProviders.java`, `devices.cmake`, `devices_jni.cc`, `ci.yml`) are printed as a unified diff against the current tree and never applied |
| `tools/test_new_bridge.py` | Generates each kind into a temporary `git archive` copy, applies the patches, and runs every generated contract and its negative control. Compiles the generated C++ for x86_64-w64-mingw32 |
| `compat/devices/winrt_await.h` | Header-only: `bridge::HString` (owned HSTRING), `bridge::Ref<T>`, `bridge::CancelToken`, `bridge::Await` (time-out and cross-thread cancel). Existing `winrt::Wait` callers are unchanged |
| `tests/bridges/winrt_await_windows_test.cc` | Windows host test of the helper against the real Windows Runtime, with no UI |

## Behavior before and after

| | Before | After |
| --- | --- | --- |
| What applications observe | — | unchanged: no service, provider, native table or registration changed |
| CI | — | `windows-host-contracts` builds and runs `winrt_await_windows_test.cc` with MSVC `/W4 /WX` on windows-2022 and windows-2025. `artifact-preflight` runs `tools/test_new_bridge.py` |

## Scope

The generated skeletons cannot report anything Windows did not report:

- The service extends the AIDL `Default` with **no backend until Windows answers**.
  `backendAvailable()` is true only for Windows' own `AVAILABLE`.
- The native `Availability()` returns `kFailed` with `E_NOTIMPL` until it is written.
  `WindowsFoo.availabilityOf` maps any unexpected native value to `FAILED`.
- `WindowsFoo.create()` returns null without natives, so production registers no
  backend.
- The provider knows no URI and answers like AOSP's providers do:
  `IllegalArgumentException("Unknown URI …")`, with `getType` null.
- Test doubles are generated only under `tests/<name>/`.
- `bridge::Await` never turns a cancel or time-out into `S_OK` unless the operation
  really completed first.
- The generator does not apply the `Services.java` hunk. The generated Javadoc, the
  docs page and the console output all warn not to register a service until every
  reachable method answers what AOSP answers, because `StandIn`'s `Default` values
  are not automatically AOSP's.

Unresolved scope question, raised and not changed here: the catalog notes that
`compat/devices/sensors.cc` lists a synthetic "Gesher Stationary Accelerometer"
when Windows has no motion sensor. docs/devices.md calls it maintainer-approved, but
CONTRIBUTING.md says such approval does not waive the synthetic-input rule. It
needs a maintainer decision in its own issue.

Third-party code: none is copied. The catalog links AOSP sources (Apache-2.0) and
quotes only service names and line numbers.

## Validation

- `python3 tools/test_new_bridge.py --llvm-mingw <llvm-mingw-20261006>` on Linux,
  JDK 21.0.13: **0 failures**. It covers:
  - `piid` reproduces `fd596ffd-2318-558f-9dbe-d21df43764a5`;
  - five bridges are generated (WinRT with a class, WinRT without one, Win32 with a
    DLL, Java only, a provider), and each one refuses to be overwritten;
  - every patch passes `git apply --check`, applies, and touches only the files it
    names; the patched `app/build.sh` passes `bash -n` and the patched `ci.yml`
    parses as YAML;
  - every generated host contract passes (`javac -Xlint:all -Werror`), and every
    negative control fails at the baseline revision;
  - `winrt_await_windows_test.cc` and each generated Windows test and probe compile
    **and link** with llvm-mingw 20261006 (`-Wall -Wextra -Werror`);
  - each generated `*_jni.cc` passes a syntax check against the JDK's `jni.h` and
    three stand-in AOSP headers.
- Without llvm-mingw, the C++ part reports `SKIPPED` and is not claimed.
- `.github/scripts/test_automerge_workflows.py` and
  `tools/ci/test_release_workflows.py` pass with the CI change.

Not verified:

- `winrt_await_windows_test.cc` was compiled and linked here but **not run**, and not
  built with MSVC. No Windows machine was available. The new `windows-host-contracts`
  step is its first run.
- Generated production Java (the service, and the provider's Binder glue) was
  compiled only against stand-ins, not against framework.jar with `app/build.sh`.
  Generated natives were not built inside `framework_runtime`.
- The fallback path in `test_new_bridge.py` (`clang++ -fsyntax-only` with a
  distribution's mingw-w64) was not exercised.
- Nothing was run on ART on Windows. The kit changes no runtime behavior.
- Catalog statuses come from reading main's code at `95fab797`. They were not
  checked by running apps.
