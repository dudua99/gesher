# Windows bridges: the recipe

A *bridge* connects an Android contract that applications use to the Windows
facility that does the same job: Android's location APIs to Windows' geolocation,
`BiometricPrompt`'s device credential to Windows Hello, `TextToSpeech` to Windows
voices, `PrintManager` to Windows printers, `content://downloads` to a downloader
in the system server. Each one written by hand repeats the same layers. This page
covers those layers, in the order to write them, and `tools/new_bridge.py`
generates a skeleton of each one.

Read [CONTRIBUTING.md](../../CONTRIBUTING.md) first. Its scope policy decides what
a bridge may do. [catalog.md](catalog.md) lists which Android services, providers
and intents already have a bridge, which are in progress, and the next 20 to build.

```
app ──Binder──> system server (app/java/com/gesher/server)
                 ├─ FooService extends IFoo.Default    ← Android contract, permissions
                 │    └─ FooBackend (interface)         ← what the service needs from Windows
                 │         └─ WindowsFoo (JNI, create() null without natives)
                 │              └─ compat/devices/foo_jni.cc → foo_win.cc (WinRT/Win32)
                 └─ registered in Services.java + app/build.sh (StubGen)
```

## 1. Choose the Android contract

Choose the boundary the application actually calls. Gesher has four kinds:

| Kind | When | Examples in the tree | Generator |
| --- | --- | --- | --- |
| **System service** (Binder, `getSystemService`) | The manager class talks to an AIDL interface registered in `SystemServiceRegistry` | `LocationManagerService` (`ILocationManager`), `VibratorManagerService`, auth (`IAuthService`, branch `feat/biometric-windows-hello`), print (`IPrintManager`, `feat/print-windows`) | `new_bridge.py service` |
| **Content provider in the system server** | The contract is a `content://` authority that AOSP serves from a system package | `SettingsProvider`, `ContactsProvider`, `CallLogProvider`, `DocumentsStorageProvider`; downloads (`feat/download-manager`), media (`feat/media-provider`) | `new_bridge.py provider` |
| **Engine or system package** | Android finds an implementation by intent, such as a `TextToSpeechService`, a camera app for `IMAGE_CAPTURE` or a print service | `CameraApp` (`gesher-camera.apk`), TTS (`app/gesher-tts`, `feat/tts-windows-voices`) | by hand (see `CameraApp`, `TtsEngineApp`) |
| **NDK symbol** | Native code calls a `libandroid`/NDK function | `compat/bionic/native_activity.cc`, `compat/camera/mf_camera.cc`, sensors' `ASensorManager` | by hand |

Rules that apply to every kind:

- **Use AOSP's interface unchanged.** `StubGen` (run by `app/build.sh`) reads the AIDL
  interface from framework.jar and writes `com.gesher.server.stub.IFooStub`, so the
  Binder wire format is AOSP's. Gesher-only calls use `StandIn.Extension` transaction
  codes, never new AIDL methods.
- **Read AOSP's own service before you write anything.** Cite
  `android-16.0.0_r4` (GitHub mirror `msft-mirror-aosp/platform.frameworks.base`,
  because android.googlesource.com is blocked from CI). For every method an
  application can reach, write down: the permission and app-op checks, the answer
  when the capability is present, the answer on a device without it, and the errors.
- **Engine packages are installed only when Windows has the facility.** `CameraApp`
  and `TtsEngineApp` install their APK when Windows reports cameras or voices, and
  uninstall it when it reports none. A device without the facility then has no
  engine, which is the Android answer.

## 2. The truthful-capability checklist

This checklist restates CONTRIBUTING.md for bridges. Reviewers apply it before they
look at correctness.

- [ ] **Unavailable means Android's unavailable answer.** If Windows lacks the
      capability (no device, disabled by policy or privacy settings, API missing on
      this edition, a call failed), the application gets AOSP's documented answer.
      That might be `BIOMETRIC_ERROR_HW_UNAVAILABLE`, `TextToSpeech.ERROR`,
      `null` from `getDefaultAdapter()`, an empty list, `Unknown URI`, or
      `ActivityNotFoundException`. It is never a success.
- [ ] **No fabricated success.** A result is `OK`/`VERIFIED`/`COMPLETED` only when
      Windows said so. Cancellation, time-out and errors stay what they are
      (`winrt_await.h`'s `Await` never turns a cancel into `S_OK` unless the operation
      really completed first).
- [ ] **No fabricated capabilities.** Feature flags, hardware levels, sensor lists,
      supported sizes and formats come from what Windows reports for the real device.
      Selecting a device or describing its real mounting is fine. Neither one
      establishes more capabilities.
- [ ] **No fabricated consent.** Permissions and app ops are checked as AOSP checks
      them, before any Windows call. A Windows prompt supplements Android's
      permission and never replaces it. A Windows consent the user did not give is
      never assumed.
- [ ] **Real inputs only.** Synthetic inputs (a saved picture as a camera frame, a
      canned location, a fixed voice list) belong in isolated tests and never reach
      production. The same rule applies to a single application, a user opt-in, or a
      default.
- [ ] **No package-name special cases** that change semantics.
- [ ] **Lifecycle holds.** Client death, cancel, replacement and process exit release
      Windows resources and deliver the callbacks AOSP delivers (exactly once, in
      order).
- [ ] **Unclear contracts are discussed.** Open an issue or a PR thread and link it.
      Maintainer approval does not waive any item above.

## 3. The backend-interface pattern (Java)

```java
interface FooBackend {             // what FooService needs, in Windows' own values
    int AVAILABLE = 0, NOT_PRESENT = 1, DISABLED_BY_POLICY = 2;
    int FAILED = -1;               // not a Windows answer: a failure, never available
    int availability();
}

final class WindowsFoo implements FooBackend {
    static WindowsFoo create() {   // null when the natives are not in this runtime
        try { nativeAvailability(new int[1]); return new WindowsFoo(); }
        catch (UnsatisfiedLinkError unavailable) { return null; }
    }
    ...
}

// Services.java
services.put("foo", StandIn.of(IFooManager.class,
        new FooService(WindowsFoo.create())).asBinder());
```

- The service takes the backend in its constructor and treats `null` as
  "unavailable". A host JVM, an older runtime, or a Windows edition without the API
  all take that path, and each one gets AOSP's unavailable answer.
- **No production fakes.** The only production implementation is `WindowsFoo`.
  Test doubles (`TestBackend`, `FakeBackend`) live in `tests/<name>/` and are
  compiled only by the test runner.
- Values cross JNI as Windows' own enums. `WindowsFoo` maps any unexpected value
  to `FAILED`.
- Long or user-paced operations (a prompt, a print job, speech) get a handle:
  `nativeStart`, `nativeAwait` on a daemon thread, `nativeCancel` and
  `nativeRelease`, as in `WindowsHello` (branch `feat/biometric-hello-native`). Never
  call into Java from a native thread. The completion runs exactly once, and never
  before `start` returns.
- Permission checks and app-op notes go through a small `Host` interface that the
  service receives, as in `AuthService.Host`. The host contracts can then exercise
  the refusals.

## 4. Native code over the Windows Runtime ABI

Gesher calls WinRT from plain C++ (no C++/WinRT, no WRL). The device natives live
in `compat/devices` and join `libandroid_runtime` (`devices.cmake`).

- **Run-time binding.** `winrt.h` and `winrt.cc` look up combase's `Ro*` and
  `Windows*String` functions with `GetProcAddress`, so `dalvikvm` starts on editions
  without them. Link only `ole32`, `uuid` and the like. For a Win32 DLL outside the
  default set, use `LoadLibraryExW(..., LOAD_LIBRARY_SEARCH_SYSTEM32)`.
- **Interfaces by ABI.** Declare each interface you call as a struct deriving from
  `winrt::IInspectable`, with methods in `.idl` vtable order, and its IID from the
  Windows SDK's `.idl` or header. Examples: `IUserConsentVerifierStatics` in
  `hello_win.cc` and `IGeolocator` in `location_win.cc`.
- **Parameterized IIDs.** `IAsyncOperation<T>`, `IVectorView<T>` and
  `TypedEventHandler<A,B>` have IIDs derived from their signature. Compute them
  with:
  ```
  tools/new_bridge.py piid 'pinterface({9fc2b0bb-e446-44e2-aa61-9cab8f636af2};enum(Windows.Security.Credentials.UI.UserConsentVerificationResult;i4))'
  fd596ffd-2318-558f-9dbe-d21df43764a5
  {0xfd596ffd, 0x2318, 0x558f, {0x9d, 0xbe, 0xd2, 0x1d, 0xf4, 0x37, 0x64, 0xa5}}
  ```
  `tools/test_new_bridge.py` checks that output against the IID `hello_win.cc`
  declares. Signatures: `IAsyncOperation` is
  `{9fc2b0bb-e446-44e2-aa61-9cab8f636af2}`, `IVectorView` is
  `{bbe1fa4c-b0e3-4583-baef-1f1b2e483e56}`, `IReference` is
  `{61c17706-2d65-11e0-9ae8-d48564015472}`. Enums are `enum(Name;i4)` (or `u4` for
  flags), runtime classes are `rc(Name;{default-interface-iid})`, and strings are
  `string`.
- **Async: await and cancel.** Use `bridge::Await` from `compat/devices/winrt_await.h`:
  ```cpp
  bridge::CancelToken cancel;            // Cancel() from the binder thread
  HRESULT hr = bridge::Await(op.get(), bridge::kNoTimeout, &cancel);
  if (hr == S_OK) hr = op->GetResults(&result);   // Windows' own result
  // E_ABORT: canceled; ERROR_TIMEOUT: timed out; else the operation's error
  ```
  `Await` polls `IAsyncInfo` with the same 1 to 20 ms back-off as `winrt::Wait`. It
  never reports a success Windows did not report. The existing `winrt::Wait`
  callers stay as they are.
- **HSTRING.** Use `bridge::HString` (owned, movable, `Create`/`get`/`put`/`str`)
  instead of pairing `WindowsCreateString` and `WindowsDeleteString` by hand. Pass
  UTF-16 from `GetStringChars` straight through.
- **Apartment.** Call `winrt::EnsureApartment()` (multithreaded, once per thread) on
  every thread that touches WinRT, including a thread that cancels
  (`feat/tts-windows-voices` fixed exactly this). An STA thread is
  `RPC_E_CHANGED_MODE`, which is usable for agile objects.
- **UI ownership.** Prompts must be owned by the requesting app's foreground window,
  via the `I*Interop` `...ForWindowAsync` variants with the HWND of the caller's
  process, checked as `hello_win.cc`'s `ForegroundWindowOf` does. A background
  caller gets AOSP's answer for that case and no prompt.
- **Logging.** Log a failing call and its HRESULT once (`fprintf(stderr, ...)` in
  `*_win.cc`, `ALOGW` in `*_jni.cc`). Logging is never a substitute for returning
  the failure.

## 5. JNI registration and CMake

- `compat/devices/foo_jni.cc` defines `int register_gesher_foo(JNIEnv*)`, which
  calls `RegisterGesherNatives(env, "com/gesher/server/WindowsFoo", ...)` from
  `services_natives.cc`. That function skips a class the runtime doesn't have, so
  an older gesher-app.jar still starts.
- Entries use `GESHER_JNI(fn)` from `core_jni_helpers.h` (patched in by
  `patches/frameworks/base/0001-gesher-jni-helpers.patch`). It selects the ABI
  that managed-to-native calls use.
- `devices_jni.cc`: declare `register_gesher_foo` and call it from
  `register_gesher_devices`, which `android_runtime.cc` calls after the stand-ins.
- `devices.cmake`: add `foo_jni.cc` and `foo_win.cc` to `framework_runtime`'s
  sources. A subsystem with its own directory (as print's `compat/print`) gets its
  own `.cmake` included from `CMakeLists.txt`.

`new_bridge.py` prints these four edits, plus the `Services.java` registration and
the `app/build.sh` StubGen entry, as one unified diff. It never applies them.

## 6. The three test layers

| Layer | What it runs | Where | Example |
| --- | --- | --- | --- |
| **Java host contracts** | Production classes **unchanged**, compiled with `javac -Xlint:all -Werror` against stand-ins of the android.* boundary, on JDK 21 | `tools/test_foo_contracts.py`, `tests/foo/FooContracts.java.in`, `tests/foo/standins/`; ci.yml `artifact-preflight` | `test_auth_service_contracts.py`, `test_download_manager_contracts.py` (pinned AOSP `SQLiteQueryBuilder` and real SQLite) |
| **Windows host test** | The real `*_win.cc` against the real Windows API on `windows-2022` and `windows-2025`, **without UI**, built with MSVC `/W4 /WX` (and cross-checked with llvm-mingw) | `tests/foo/foo_windows_test.cc`; ci.yml `windows-host-contracts` | `hello_windows_test.cc` (availability, foreground refusal), `tests/bridges/winrt_await_windows_test.cc` |
| **Manual** | A person on real hardware: prompts, devices, printers, voices | `tests/foo/foo_probe.cc` + `tests/foo/HUMAN_TEST.md` | `hello_probe.cc`, `tts_probe.cc`, `print_probe.cc` |

- **Negative control.** Every runner takes `--source-ref REF`. Run against
  `upstream/main` (before the change), it must fail. A failure here shows that the
  contracts test the change, not the stand-ins. Paste both results into the PR.
- **Stand-ins model only the boundary,** with AOSP's constant values. Tests must not
  pass because a stand-in invented behavior. When a contract depends on AOSP logic
  (for example, query building), fetch AOSP's source pinned by SHA-256, as the
  downloads runner does.
- **Host-only is not production.** The PR states which layers ran, and that ART on
  Windows end to end was or was not exercised.
- The `.java.in` suffix keeps a harness out of every `find -name '*.java'` build
  glob.

## 7. Using the generator

```sh
tools/new_bridge.py service --name Foo --aidl android.app.IFooManager \
    --service-name foo --native winrt --winrt-class Windows.Devices.Foo.FooDevice \
    --patch-out /tmp/foo.patch
python3 tools/test_foo_contracts.py --java-home "$JAVA_HOME"          # passes
python3 tools/test_foo_contracts.py --source-ref upstream/main        # fails: negative control
git apply --check /tmp/foo.patch

tools/new_bridge.py provider --name Bar --authority bar \
    --read-permission android.permission.READ_BAR --patch-out /tmp/bar.patch
```

What it writes:

| File | Purpose |
| --- | --- |
| `app/java/com/gesher/server/FooService.java` | `extends IFooManager.Default`, takes the backend in its constructor, and has `backendAvailable()`. No method is overridden yet |
| `app/java/com/gesher/server/FooBackend.java`, `WindowsFoo.java` | the backend interface; JNI with `create()` (`--native none`: no `WindowsFoo`, backend `null`) |
| `compat/devices/foo_win.{h,cc}`, `foo_jni.cc` | `Availability()` returns `kFailed`/`E_NOTIMPL` until written; `Probe()` activates the named runtime class or loads the System32 DLL |
| `tools/test_foo_contracts.py`, `tests/foo/FooContracts.java.in`, `tests/foo/standins/` | Java host contracts with negative control |
| `tests/foo/foo_windows_test.cc`, `foo_probe.cc`, `HUMAN_TEST.md` | Windows and manual layers |
| `docs/foo.md`, `tests/foo/PR_BODY.md` | contract table to fill in; PR description (delete before committing) |

The provider kind writes `BarProvider` (Binder glue, constructed by `ContentProviders`,
storage opened lazily) and `BarStore` (logic, host-tested). The store knows no URI
yet, so every path is `IllegalArgumentException("Unknown URI ...")`, as AOSP's
providers answer.

**The skeleton is truthful but not finished.** `StandIn` answers every method you
haven't overridden with `Default`'s value (null, 0, false). That is not
automatically AOSP's answer. **Do not apply the `Services.java` hunk** until every
method an application can reach returns what AOSP's service returns, both with
the capability and without it. `--strict-services` makes unimplemented calls throw
so you can find them.

`tools/test_new_bridge.py` proves the generator's output. It generates each kind
into a temporary copy of the tree, applies the patches, and runs the generated
contracts and their negative controls on JDK 21. It also compiles the generated
C++ for `x86_64-w64-mingw32` with llvm-mingw (`--llvm-mingw DIR`), or reports
`SKIPPED` when no toolchain is found.

## 8. The PR body (CONTRIBUTING format)

`tests/foo/PR_BODY.md` is generated with these sections. Fill in each one:

```markdown
## Android contract
<interface/authority/intent>, linked at android-16.0.0_r4, and Android's documentation.

## Behavior before and after
| | Before (upstream main) | After |
| What the app observes | ... | ... |
| Without the Windows capability | ... | AOSP's unavailable answer: ... |
| Permissions / app ops | ... | ... |

## Scope
- Inputs, results and capabilities come from Windows' real answers; ...
- No package-specific behavior; test doubles only in tests/foo/.
- Unresolved scope questions: ... (or "none").

## Validation
- host contracts: <summary line>; negative control --source-ref upstream/main: fails as expected
- Windows host test (windows-2022, windows-2025): ...
- Manual (HUMAN_TEST.md): ...
Not verified: ...
```

Split large bridges the way the auth bridge was split. Phase 1 registers the
service with AOSP's answers for a device without the capability (no natives).
Phase 2 adds the Windows backend, stacked on phase 1.
