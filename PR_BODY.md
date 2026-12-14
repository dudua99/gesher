# refactor(jni): one header for RegisterGesherNatives and the shared JNI helpers

Refs #713 (wave 2). Structural change only: no behavior change.

## Contract

No Android API or system contract changes. This is the first foundation step of
the architecture RFC (#713): the JNI registration function and the helpers that
every native table needs live in one header, as ADR 0013 ("one ordered table,
`GESHER_JNI`") and ADR 0006 (System V JNI ABI) already assume.

## Before / after as an application observes it

Identical. The same natives are registered with the same signatures in the same
order; `RegisterGesherNatives` is unchanged (a class the VM does not have, or
that lacks the natives, is still skipped; changing that is an open RFC
question, not part of this PR). No capability, permission or workflow changes.

Before, 14 files declared `RegisterGesherNatives` themselves (a comment pointed
at `services_natives.cc`) and five files carried their own copy of the same few
helpers. After, there is one declaration and one copy of each helper.

## Changes

1. `compat/framework/include/gesher_jni.h` (new): declares
   `android::RegisterGesherNatives` exactly as `services_natives.cc` defines it
   and adds, in `gesher::jni`:
   - `SetIntElement(env, array, index, value)`
   - `WideStringOf(env, jstring)`
   - `NewJavaString(env, const std::wstring&)`

   They are plain C++ helpers called by natives, never registered, so they need
   neither `JNICALL` nor `GESHER_JNI` (the devsvc crash documented in
   `devsvc_natives.cc` came from a wrongly wrapped registered native).
2. Adoption by module, in separate commits:
   - devices: `bluetooth_jni`, `camera_frames`, `camera_metadata_jni`,
     `caption_jni`, `devices_jni`, `hello_jni`, `sensors_jni`, `speech_jni`,
     `speech_recognition_jni`, `webauthn_jni`
   - framework / devsvc / shell: `services_natives` (defines it, includes the
     header so the definition is checked against the declaration),
     `services_natives_pic`, `devsvc_natives`, `shell_natives`
   - print: `print_jni`
3. Guard: `tools/check_jni_registrations.py` now fails when a `compat/` file
   other than the header and `services_natives.cc` declares or defines
   `RegisterGesherNatives`. The test commit comes before the check.

### Per-helper notes: where the copies differed

| Helper | Copies replaced | Differences kept or checked |
| --- | --- | --- |
| `SetInt` -> `SetIntElement` | bluetooth, hello, speech, speech_recognition, webauthn | Bodies identical. webauthn took a `jsize` index, the others an `int`; the comparison with `GetArrayLength` is the same for any index in range, so the helper takes `jsize`. |
| `StringOf` / `WideString` / `Str` -> `WideStringOf` | speech, speech_recognition, webauthn, print | Bodies identical (null gives an empty string; `GetStringChars` failure gives an empty string; no exception is cleared). |
| `NewString` / `JStr` -> `NewJavaString` | speech, speech_recognition, print; webauthn's inline `NewString` in `SetErrorName` | Bodies identical. |
| bluetooth `NewString(std::string)` | kept | It converts UTF-8 to UTF-16 first (`bt::Wide`), so it is not a copy; it now calls `NewJavaString`. |

### Copies deliberately not replaced

These are not byte-for-byte copies, or live in targets that do not see
`compat/framework/include`, or are read as source text by host tests. Merging
them would change behavior or the build graph, so each is a follow-up.

- `compat/devsvc/devsvc_natives.cc` `Str`/`JStr`: `std::u16string`, not `std::wstring`.
- `compat/webview/webview_jni.cc` `Str`/`JStr`, `compat/accessibility/uia_bridge.cc`
  and `uia_client.cc` `Str`, `compat/net/windows_proxy.cc` `Wide`: use
  `GetStringRegion` (no `GetStringChars`), belong to the `gesher_webview` and
  `gesher_web3` targets, and `tools/test_webview_paths.py`,
  `tools/test_webview_geometry.py` and `tools/test_uia_snapshot_contracts.py`
  extract and compile their source text.
- `compat/net/windows_wifi.cc` `Wide`: different contract (length limit, embedded
  NUL check, returns `bool`).

## Validation

Host (Linux, run for this PR):

- `python3 tools/check_jni_registrations.py`: `0 problems`.
- `python3 -m unittest discover -s tools/tests -p test_check_jni_registrations.py`:
  19 tests OK (4 new). The 2 new tests that reject declarations failed before the
  guard commit.
- Negative control: the guard run on the pre-refactor `compat/` tree reports 14
  problems (one per local declaration); on this branch, 0.
- Host tests that cover touched files: `tools/test_camera_capture_allocations.py`
  (63 checks, 0 failures), `tools/test_camera_conversion_allocations.py`
  (0 failures), `tools/test_codec_reader_delivery.py` (175634 checks, 0 failures),
  `tools/test_sensor_flush_contracts.py` (923 checks, 0 failures),
  `tools/ci/test_preflight_plan.py` (7 tests OK).

Cross-compile with the pinned llvm-mingw (`llvm-mingw-20261006-ucrt-ubuntu-22.04-x86_64`,
clang 23.1.3, `x86_64-w64-mingw32-clang++`), flags
`-std=gnu++23 -fno-exceptions -fsized-deallocation -mno-ms-bitfields -Wall -Wextra
-Werror -Wno-unused-parameter` and the defines from `CMakeLists.txt`
(`GESHER USE_MINGW WIN32_LEAN_AND_MEAN NOMINMAX NOGDI _WIN32_WINNT=0x0A00 ...`),
real `libnativehelper` headers (`jni.h`, `JNIHelp.h`, `scoped_local_ref.h`) from
the `android-16.0.0_r4` mirror, and small stand-ins for `log/log.h`,
`android/log.h` and `core_jni_helpers.h` (the AOSP tree cannot be fetched from
the cloud sandbox). Compiled with no warnings or errors:
`hello_jni.cc`, `speech_jni.cc`, `speech_recognition_jni.cc`, `webauthn_jni.cc`,
`bluetooth_jni.cc`, `caption_jni.cc`, `devices_jni.cc`, `print_jni.cc`,
`shell_natives.cc`. The header's declaration was also compiled against a copy of
the definition in `services_natives.cc`.

## Not verified

- The full Windows build and a runtime run: they happen only in CI; not run here.
- `camera_frames.cc`, `camera_metadata_jni.cc`, `sensors_jni.cc`,
  `devsvc_natives.cc`, `services_natives.cc` and `services_natives_pic.cc` were
  not compiled: they need frameworks/base, binder, utils or ANGLE headers that
  are not available in the sandbox. Their change is only the removal of the
  local declaration and an `#include "gesher_jni.h"`.
- MSVC `cl /std:c++17 /W4 /WX`: none of the touched files is built that way in
  `windows-host-contracts`; the header was not compiled with MSVC.
- No Windows binary was run.
