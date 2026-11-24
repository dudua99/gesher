#!/usr/bin/env python3
# Copyright (C) 2026 The Gesher Authors
# SPDX-License-Identifier: Apache-2.0
"""Scaffold a new Windows<->Android bridge (docs/bridges/README.md).

  tools/new_bridge.py service --name Foo --aidl android.app.IFooManager \\
      --service-name foo [--native winrt|win32|none] [--winrt-class NAME | --win32-dll NAME]
  tools/new_bridge.py provider --name Bar --authority bar \\
      [--read-permission PERM] [--write-permission PERM]
  tools/new_bridge.py piid 'pinterface({9fc2b0bb-e446-44e2-aa61-9cab8f636af2};i4)'

`service` and `provider` write NEW files only (they refuse to overwrite) and print
the edits to existing files (Services.java, app/build.sh's StubGen list,
ContentProviders.java, devices.cmake, devices_jni.cc, ci.yml) as a unified diff
against the current tree, which they never apply. Save it with --patch-out and
check it with `git apply --check`.

What the skeleton promises (CONTRIBUTING.md, AGENTS.md):
  - nothing reports success or a capability: the service has no backend until
    Windows answers, the native availability is "failed: E_NOTIMPL" until it is
    written, and the provider knows no URI ("Unknown URI", as AOSP's providers);
  - WindowsFoo.create() is null without the natives (host JVM, older runtime);
  - test doubles live only in tests/<name>/, never in app/java.
Do not apply the registration patch of a service before every method an
application can reach answers what AOSP answers (see the generated docs page).

`piid` prints the IID of a parameterized WinRT interface from its signature
(the algorithm of the Windows Runtime type system: SHA-1 over a fixed namespace
GUID and the UTF-8 signature, as an RFC 4122 version 5 UUID).
"""
from __future__ import annotations

import argparse
import difflib
import hashlib
import re
import sys
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LICENSE_JAVA = "/*\n * Copyright (C) 2026 The Gesher Authors\n * SPDX-License-Identifier: Apache-2.0\n */\n"
LICENSE_CC = "// Copyright (C) 2026 The Gesher Authors\n// SPDX-License-Identifier: Apache-2.0\n"
LICENSE_PY = "# Copyright (C) 2026 The Gesher Authors\n# SPDX-License-Identifier: Apache-2.0\n"
AOSP_TAG = "android-16.0.0_r4"
AOSP_MIRROR = "https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/" + AOSP_TAG

# --- parameterized IIDs ------------------------------------------------------------------

# The Windows Runtime's namespace GUID for parameterized interface IIDs.
PIID_NAMESPACE = bytes.fromhex("11f47ad57b7342c0abae878b1e16adee")


def piid(signature: str) -> uuid.UUID:
    digest = hashlib.sha1(PIID_NAMESPACE + signature.encode("utf-8")).digest()
    data = bytearray(digest[:16])
    data[6] = (data[6] & 0x0F) | 0x50  # version 5
    data[8] = (data[8] & 0x3F) | 0x80  # RFC 4122 variant
    return uuid.UUID(bytes=bytes(data))


def iid_initializer(u: uuid.UUID) -> str:
    b = u.bytes
    tail = ", ".join(f"0x{x:02x}" for x in b[8:])
    return (f"{{0x{b[0:4].hex()}, 0x{b[4:6].hex()}, 0x{b[6:8].hex()}, {{{tail}}}}}")


# --- naming ------------------------------------------------------------------------------

def snake(name: str) -> str:
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])", "_", name).lower()


def check_name(name: str) -> None:
    if not re.fullmatch(r"[A-Z][A-Za-z0-9]*", name):
        raise SystemExit(f"--name {name!r}: use a Java class-style name such as Foo or NetworkStats")


def fill(template: str, values: dict[str, str]) -> str:
    out = template
    for key, value in values.items():
        out = out.replace("@" + key + "@", value)
    left = re.findall(r"@[A-Z_]+@", out)
    if left:
        raise AssertionError(f"unfilled placeholders {sorted(set(left))}")
    return out


# --- patches against the current tree -----------------------------------------------------

class Patch:
    """Edits to existing files, computed from their current text and printed as a diff."""

    def __init__(self, root: Path):
        self.root = root
        self.texts: dict[str, tuple[str, str]] = {}
        self.missing: list[str] = []

    def _text(self, relative: str) -> str | None:
        if relative in self.texts:
            return self.texts[relative][1]
        path = self.root / relative
        if not path.is_file():
            return None
        text = path.read_text(encoding="utf-8")
        self.texts[relative] = (text, text)
        return text

    def insert(self, relative: str, anchor: str, addition: str, *, before: bool,
               what: str) -> None:
        text = self._text(relative)
        if text is None or text.count(anchor) != 1:
            self.missing.append(f"{what}: anchor not found once in {relative}; add by hand:\n"
                                + addition)
            return
        index = text.index(anchor)
        if not before:
            index += len(anchor)
        self.texts[relative] = (self.texts[relative][0], text[:index] + addition + text[index:])

    def insert_sorted_line(self, relative: str, block_start: str, line: str,
                           pattern: str, what: str) -> None:
        """Inserts `line` among the lines after block_start that match pattern, in order."""
        text = self._text(relative)
        if text is None or text.count(block_start) != 1:
            self.missing.append(f"{what}: {block_start!r} not found once in {relative}; add:\n"
                                + line)
            return
        lines = text.splitlines(keepends=True)
        start = next(i for i, l in enumerate(lines) if block_start in l)
        members = []
        for i in range(start + 1, len(lines)):
            if not re.search(pattern, lines[i]):
                break
            members.append(i)
        if not members:
            self.missing.append(f"{what}: no entries after {block_start!r}; add:\n" + line)
            return
        key = line.strip()
        position = members[-1]  # never after the last entry, which may close the list
        for i in members:
            if lines[i].strip().rstrip(")") > key:
                position = i
                break
        lines.insert(position, line + "\n")
        self.texts[relative] = (self.texts[relative][0], "".join(lines))

    def diff(self) -> str:
        chunks = []
        for relative, (old, new) in sorted(self.texts.items()):
            if old == new:
                continue
            chunks.append("".join(difflib.unified_diff(
                old.splitlines(keepends=True), new.splitlines(keepends=True),
                fromfile="a/" + relative, tofile="b/" + relative)))
        return "".join(chunks)


# --- the service templates -----------------------------------------------------------------

SERVICE_JAVA = LICENSE_JAVA + """package com.gesher.server;

/**
 * {@code @AIDL@}, the binder service {@code "@SERVICE_NAME@"}, over Windows
 * (docs/@SNAKE@.md). Generated by tools/new_bridge.py.
 *
 * <p>Until a method is overridden here, {@link StandIn} logs the call and returns
 * {@code Default}'s answer (null, 0, false, an empty list). That is not automatically
 * what AOSP answers. Before registering this service, override every method an
 * application can reach so that it returns:
 * <ul>
 *   <li>Windows' real result when {@link #backendAvailable()} says Windows can do it;
 *   <li>otherwise AOSP's own answer on a device without the capability (cite the AOSP
 *       source line in a comment): an unsupported or unavailable code, an empty list, a
 *       {@code SecurityException} for a missing permission, never a success.
 * </ul>
 * Check the caller's permissions and app ops as AOSP's service does, before anything else.
 */
final class @NAME@Service extends @AIDL@.Default {
    /** Windows' side, or null: no natives in this runtime, so nothing is available. */
    private final @NAME@Backend mBackend;

    @NAME@Service(@NAME@Backend backend) {
        mBackend = backend;
    }

    /** Whether Windows reports the capability now. Never assumed: no backend is unavailable. */
    boolean backendAvailable() {
        @NAME@Backend backend = mBackend;
        return backend != null && backend.availability() == @NAME@Backend.AVAILABLE;
    }
}
"""

BACKEND_JAVA = LICENSE_JAVA + """package com.gesher.server;

/**
 * What {@link @NAME@Service} asks of Windows (docs/@SNAKE@.md). Production uses
 * {@code @IMPL@}; host tests use their own isolated implementations in tests/@SNAKE@/.
 * No production implementation may invent an answer Windows did not give.
 */
interface @NAME@Backend {
    /** Windows reports the capability for this user and device now. */
    int AVAILABLE = 0;
    /** Windows reports no such device or feature. */
    int NOT_PRESENT = 1;
    /** Windows reports the feature off by policy or by the user's privacy settings. */
    int DISABLED_BY_POLICY = 2;
    /** Not a Windows answer: the query failed or is not implemented yet (HRESULT logged). */
    int FAILED = -1;

    /** One of the values above. */
    int availability();
}
"""

WINDOWS_JAVA = LICENSE_JAVA + """package com.gesher.server;

/**
 * {@link @NAME@Backend} over Windows: the natives of compat/devices/@SNAKE@_jni.cc
 * (registered by register_gesher_devices) and @SNAKE@_win.cc (docs/@SNAKE@.md).
 * Every answer is Windows' own; an unexpected native value is {@link #FAILED}.
 */
final class Windows@NAME@ implements @NAME@Backend {
    private Windows@NAME@() {
    }

    /** The backend, or null when the natives are not in this runtime (host tests, old builds). */
    static Windows@NAME@ create() {
        try {
            nativeAvailability(new int[1]);
            return new Windows@NAME@();
        } catch (UnsatisfiedLinkError unavailable) {
            return null;
        }
    }

    @Override
    public int availability() {
        return availabilityOf(nativeAvailability(new int[1]));
    }

    /** A native answer outside the defined values is a failure, never an availability. */
    static int availabilityOf(int value) {
        return value == AVAILABLE || value == NOT_PRESENT || value == DISABLED_BY_POLICY
                ? value : FAILED;
    }

    /** out hr[0]: the HRESULT of the query. */
    private static native int nativeAvailability(int[] hr);
}
"""

STANDIN_IINTERFACE = """package android.os;

/** Host stand-in (tests/@SNAKE@/standins): the shape of android.os.IInterface. */
public interface IInterface {
    IBinder asBinder();
}
"""

STANDIN_IBINDER = """package android.os;

/** Host stand-in (tests/@SNAKE@/standins): only the type. */
public interface IBinder {
}
"""

STANDIN_AIDL = """package @AIDL_PACKAGE@;

/**
 * Host stand-in for {@code @AIDL@} ({@value #SOURCE}). Add each method
 * @NAME@Service overrides with the AIDL signature, and Default's answer, as the AIDL
 * compiler writes it; the host contracts then call the production overrides.
 */
public interface @AIDL_SIMPLE@ extends android.os.IInterface {
    String SOURCE = "@AIDL_SOURCE@";

    class Default implements @AIDL_SIMPLE@ {
        @Override
        public android.os.IBinder asBinder() {
            return null;
        }
    }
}
"""

SERVICE_CONTRACTS = LICENSE_JAVA + """package com.gesher.server;

/**
 * Host contracts for {@link @NAME@Service} (docs/@SNAKE@.md), run by
 * tools/test_@SNAKE@_contracts.py. The production classes are compiled unchanged; the
 * android.* types are stand-ins in tests/@SNAKE@/standins. TestBackend is an isolated
 * test double: production uses @IMPL@.
 *
 * <p>Add one check per Android contract you implement: the result with Windows
 * available, AOSP's unavailable answer without it, permission refusals, and errors.
 */
public final class @NAME@Contracts {
    private static int checks, failures;

    static void check(boolean condition, String description) {
        checks++;
        if (!condition) failures++;
        System.out.println((condition ? "PASS " : "FAIL ") + description);
    }

    /** Isolated test double: reports exactly what the test sets. */
    static final class TestBackend implements @NAME@Backend {
        final int value;

        TestBackend(int value) {
            this.value = value;
        }

        @Override
        public int availability() {
            return value;
        }
    }

    public static void main(String[] args) {
        Object service = new @NAME@Service(null);
        check(service instanceof @AIDL@,
                "@NAME@Service serves @AIDL_SIMPLE@ (extends its Default)");
        check(!new @NAME@Service(null).backendAvailable(),
                "without a backend nothing is available");
        for (int value : new int[] {@NAME@Backend.NOT_PRESENT, @NAME@Backend.DISABLED_BY_POLICY,
                @NAME@Backend.FAILED}) {
            check(!new @NAME@Service(new TestBackend(value)).backendAvailable(),
                    "backend answer " + value + " is not available");
        }
        check(new @NAME@Service(new TestBackend(@NAME@Backend.AVAILABLE)).backendAvailable(),
                "only Windows' AVAILABLE is available");
@WINDOWS_CHECKS@
        System.out.println(checks + " checks, " + failures + " failures");
        if (failures != 0) System.exit(1);
    }
}
"""

WINDOWS_CHECKS = """        check(Windows@NAME@.create() == null,
                "without natives Windows@NAME@.create() is null: production registers no backend");
        check(Windows@NAME@.availabilityOf(7) == @NAME@Backend.FAILED
                        && Windows@NAME@.availabilityOf(-9) == @NAME@Backend.FAILED,
                "an unexpected native value is FAILED, never available");
        check(Windows@NAME@.availabilityOf(@NAME@Backend.AVAILABLE) == @NAME@Backend.AVAILABLE
                        && Windows@NAME@.availabilityOf(@NAME@Backend.NOT_PRESENT)
                                == @NAME@Backend.NOT_PRESENT,
                "Windows' own values pass through unchanged");
"""

RUNNER_PY = """#!/usr/bin/env python3
""" + LICENSE_PY + '''"""Run the @NAME@ bridge's host contracts (docs/@SNAKE@.md) on a JDK 21.

The production classes (@PRODUCTION_LIST@) are compiled unchanged against the
stand-ins in tests/@SNAKE@/standins; tests/@SNAKE@/@NAME@Contracts.java.in is the
harness (.in keeps build globs from compiling it as production code).

Use --source-ref REF to run the same contracts against another revision: before
this bridge existed the production classes are missing and the run fails, which
shows the contracts test the change.
"""
from __future__ import annotations

import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PRODUCTION = (@PRODUCTION_TUPLE@)
TESTS = ROOT / "tests/@SNAKE@"


def production_source(ref: str | None, relative: str) -> str | None:
    if not ref:
        return (ROOT / relative).read_text(encoding="utf-8")
    shown = subprocess.run(["git", "show", f"{ref}:{relative}"], cwd=ROOT,
                           capture_output=True, text=True)
    return shown.stdout if shown.returncode == 0 else None


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--java-home", default=os.environ.get("JAVA_HOME"))
    parser.add_argument("--source-ref", help="compile the production classes from this revision")
    args = parser.parse_args()
    tool = lambda name: str(Path(args.java_home) / "bin" / name) if args.java_home else name

    sources = {}
    for relative in PRODUCTION:
        source = production_source(args.source_ref, relative)
        if source is None:
            print(f"FAIL {relative} does not exist at {args.source_ref}: @MISSING@", flush=True)
            sys.exit(1)
        print(Path(relative).name, "SHA256", hashlib.sha256(source.encode()).hexdigest(), flush=True)
        sources[Path(relative).name] = source

    with tempfile.TemporaryDirectory(prefix="gesher-@SNAKE@-") as temporary:
        work = Path(temporary)
        package = work / "src/com/gesher/server"
        package.mkdir(parents=True)
        for name, source in sources.items():
            (package / name).write_text(source, encoding="utf-8")
        harness = (TESTS / "@NAME@Contracts.java.in").read_text(encoding="utf-8")
        (package / "@NAME@Contracts.java").write_text(harness, encoding="utf-8")
        files = [str(p) for p in sorted((work / "src").rglob("*.java"))]
        files += [str(p) for p in sorted((TESTS / "standins").rglob("*.java"))]
        classes = work / "classes"
        subprocess.run([tool("javac"), "-Xlint:all", "-Werror", "-encoding", "UTF-8",
                        "-proc:none", "-d", str(classes), *files], check=True, timeout=180)
        subprocess.run([tool("java"), "-cp", str(classes), "com.gesher.server.@NAME@Contracts"],
                       check=True, timeout=120)


if __name__ == "__main__":
    main()
'''

WIN_H = LICENSE_CC + """// Gesher (devices track): @NAME@ over Windows (@API_DESCRIPTION@), for
// com.gesher.server.Windows@NAME@ (docs/@SNAKE@.md). Nothing here reports a
// capability or a success Windows did not report.
#pragma once

#include <windows.h>

namespace gesher::devices::@SNAKE@ {

// Windows@NAME@.java's values (@NAME@Backend).
constexpr int kAvailable = 0;
constexpr int kNotPresent = 1;
constexpr int kDisabledByPolicy = 2;
constexpr int kFailed = -1;

// Windows' availability for this user and device now; kFailed with *hr on a
// failure (E_NOTIMPL until written).
int Availability(HRESULT* hr);

// Whether the Windows API this bridge uses is present on this edition: S_OK, or
// the failure (E_NOTIMPL until the bridge names its API). Shows no UI.
HRESULT Probe();

}  // namespace gesher::devices::@SNAKE@
"""

WIN_CC_HEAD = LICENSE_CC + """// Gesher (devices track): @NAME@ over Windows (docs/@SNAKE@.md).

#include "@SNAKE@_win.h"

"""

WIN_CC_AVAILABILITY = """int Availability(HRESULT* hr) {
  // TODO(@SNAKE@): ask Windows and map its own answer to the values in
  // @SNAKE@_win.h. Until then nothing is available.
  *hr = E_NOTIMPL;
  return kFailed;
}

}  // namespace gesher::devices::@SNAKE@
"""

WIN_CC_WINRT_CLASS = """#include <stdio.h>

#include "winrt.h"
#include "winrt_await.h"

namespace gesher::devices::@SNAKE@ {

namespace {

constexpr wchar_t kRuntimeClass[] = L"@WINRT_CLASS@";

// IActivationFactory {00000035-0000-0000-C000-000000000046}: every activatable
// class's factory implements it. Use the class's own statics/factory IID (from
// its .idl in the Windows SDK) for real calls; tools/new_bridge.py piid computes
// parameterized IIDs such as IAsyncOperation<T>'s.
const IID IID_IActivationFactory = {
    0x00000035, 0x0000, 0x0000, {0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}};

void Log(const char* call, HRESULT hr) {
  fprintf(stderr, "gesher @SNAKE@: %s failed: 0x%08lx\\n", call, static_cast<unsigned long>(hr));
}

}  // namespace

HRESULT Probe() {
  bridge::Ref<winrt::IInspectable> factory;
  HRESULT hr =
      winrt::GetActivationFactory(kRuntimeClass, IID_IActivationFactory, factory.put_void());
  if (FAILED(hr)) Log("GetActivationFactory", hr);
  return hr;
}

"""

WIN_CC_WINRT_NOCLASS = """#include "winrt.h"
#include "winrt_await.h"

namespace gesher::devices::@SNAKE@ {

HRESULT Probe() {
  // TODO(@SNAKE@): activate the runtime class this bridge uses
  // (tools/new_bridge.py --winrt-class writes this probe).
  return E_NOTIMPL;
}

"""

WIN_CC_WIN32_DLL = """namespace gesher::devices::@SNAKE@ {

HRESULT Probe() {
  // Only System32's copy: never a DLL from the application's or current directory.
  HMODULE module = LoadLibraryExW(L"@WIN32_DLL@", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (module == nullptr) return HRESULT_FROM_WIN32(GetLastError());
  FreeLibrary(module);
  return S_OK;
}

"""

WIN_CC_WIN32_NODLL = """namespace gesher::devices::@SNAKE@ {

HRESULT Probe() {
  // TODO(@SNAKE@): load the System32 DLL this bridge uses
  // (tools/new_bridge.py --win32-dll writes this probe).
  return E_NOTIMPL;
}

"""

JNI_CC = LICENSE_CC + """// Gesher (devices track): com.gesher.server.Windows@NAME@'s natives over
// @SNAKE@_win.h (docs/@SNAKE@.md). Registered by register_gesher_devices
// (devices_jni.cc). No callbacks into Java and no attached native threads.

#include <jni.h>
#include <log/log.h>
#include <nativehelper/JNIHelp.h>

#include "core_jni_helpers.h"
#include "@SNAKE@_win.h"

namespace android {

int RegisterGesherNatives(JNIEnv* env, const char* className, const JNINativeMethod* methods,
                          int count);  // services_natives.cc

namespace {

namespace bridge_native = gesher::devices::@SNAKE@;

jint Windows@NAME@_availability(JNIEnv* env, jclass, jintArray hrOut) {
  HRESULT hr = S_OK;
  int value = bridge_native::Availability(&hr);
  if (hrOut != nullptr && env->GetArrayLength(hrOut) > 0) {
    jint code = static_cast<jint>(hr);
    env->SetIntArrayRegion(hrOut, 0, 1, &code);
  }
  if (value < 0) {
    ALOGW("@SNAKE@: availability query failed: HRESULT 0x%08lX", static_cast<unsigned long>(hr));
  }
  return value;
}

const JNINativeMethod gMethods[] = {
    {"nativeAvailability", "([I)I", GESHER_JNI(Windows@NAME@_availability)},
};

}  // namespace

int register_gesher_@SNAKE@(JNIEnv* env) {
  return RegisterGesherNatives(env, "com/gesher/server/Windows@NAME@", gMethods, NELEM(gMethods));
}

}  // namespace android
"""

WINDOWS_TEST_CC = LICENSE_CC + """// Windows host contracts for compat/devices/@SNAKE@_win.cc (docs/@SNAKE@.md), run on
// the CI's Windows runners without UI (ci.yml, windows-host-contracts):
//  - the availability is one of the defined values, and a failure carries its HRESULT;
//  - it is stable across queries;
//  - @PROBE_DESCRIPTION@.
// tests/@SNAKE@/@SNAKE@_probe.cc and HUMAN_TEST.md cover what needs a person.

#include <windows.h>
#include <stdio.h>

#include "@SNAKE@_win.h"

namespace native = gesher::devices::@SNAKE@;

static int checks, failures;

static void Check(bool ok, const char* what) {
  checks++;
  if (!ok) failures++;
  printf("%s %s\\n", ok ? "PASS" : "FAIL", what);
}

int main() {
  HRESULT hr = S_OK;
  int availability = native::Availability(&hr);
  printf("availability=%d hr=0x%08lx\\n", availability, static_cast<unsigned long>(hr));
  Check(availability == native::kAvailable || availability == native::kNotPresent ||
            availability == native::kDisabledByPolicy ||
            (availability == native::kFailed && FAILED(hr)),
        "availability is a defined value; a failure carries its HRESULT");
  HRESULT again = S_OK;
  Check(native::Availability(&again) == availability, "availability is stable across queries");

  HRESULT probe = native::Probe();
  printf("probe hr=0x%08lx\\n", static_cast<unsigned long>(probe));
  Check(@PROBE_CHECK@, "@PROBE_DESCRIPTION@");

  printf("%d checks, %d failures\\n", checks, failures);
  return failures == 0 ? 0 : 1;
}
"""

PROBE_CC = LICENSE_CC + """// Manual probe for compat/devices/@SNAKE@_win.cc (tests/@SNAKE@/HUMAN_TEST.md): prints
// what Windows reports on this machine. Build as the CI step does, adding this file
// instead of @SNAKE@_windows_test.cc, and run it on real hardware.

#include <windows.h>
#include <stdio.h>

#include "@SNAKE@_win.h"

int main() {
  namespace native = gesher::devices::@SNAKE@;
  HRESULT probe = native::Probe();
  printf("probe: 0x%08lx\\n", static_cast<unsigned long>(probe));
  HRESULT hr = S_OK;
  int availability = native::Availability(&hr);
  printf("availability: %d (hr 0x%08lx)\\n", availability, static_cast<unsigned long>(hr));
  return 0;
}
"""

# --- the provider templates ---------------------------------------------------------------

PROVIDER_JAVA = LICENSE_JAVA + """package com.gesher.server;

import android.app.ContentProviderHolder;
import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.pm.ApplicationInfo;
import android.content.pm.ProviderInfo;
import android.database.Cursor;
import android.net.Uri;
import android.os.Process;

/**
 * {@code content://@AUTHORITY@}, hosted in the system server (docs/@SNAKE@.md).
 * Generated by tools/new_bridge.py. The Binder transport, path permissions and URI
 * grants are the platform's {@code ContentProvider.Transport}; {@link @NAME@Store} holds
 * the logic the host contracts test. Construction does no I/O: ContentProviders builds
 * it with the system server, and storage opens with the first {@link #holder()}.
 */
final class @NAME@Provider extends ContentProvider {
    static final String AUTHORITY = "@AUTHORITY@";

    final ContentProviders.RegisteredProvider registration;
    private final @NAME@Store mStore = new @NAME@Store(AUTHORITY);

    @NAME@Provider(ContentProviders providers) {
        registration = new ContentProviders.RegisteredProvider(providerInfo(getClass().getName()),
                getIContentProvider());
        providers.registerProvider(registration);
    }

    /** The provider's declaration: the permissions AOSP's provider declares for it. */
    static ProviderInfo providerInfo(String className) {
        ApplicationInfo app = new ApplicationInfo();
        app.packageName = "android";
        app.processName = "system";
        app.uid = Process.SYSTEM_UID;
        app.flags = ApplicationInfo.FLAG_SYSTEM | ApplicationInfo.FLAG_PERSISTENT;
        app.enabled = true;
        ProviderInfo info = new ProviderInfo();
        info.applicationInfo = app;
        info.packageName = app.packageName;
        info.processName = app.processName;
        info.name = className;
        info.authority = AUTHORITY;
        info.readPermission = @READ_PERMISSION@;
        info.writePermission = @WRITE_PERMISSION@;
        info.grantUriPermissions = false;
        info.exported = true;
        info.enabled = true;
        info.multiprocess = false;
        info.flags = ProviderInfo.FLAG_SINGLE_USER;
        return info;
    }

    synchronized ContentProviderHolder holder() {
        if (getContext() == null) {
            attachInfo(android.app.GesherSettingsContext.get(), providerInfo(getClass().getName()));
        }
        ContentProviderHolder result = new ContentProviderHolder(providerInfo(getClass().getName()));
        result.provider = getIContentProvider();
        result.noReleaseNeeded = true;
        return result;
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection, String[] selectionArgs,
            String sortOrder) {
        return mStore.query(uri, projection, selection, selectionArgs, sortOrder);
    }

    @Override
    public String getType(Uri uri) {
        return mStore.getType(uri);
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        return mStore.insert(uri, values);
    }

    @Override
    public int delete(Uri uri, String selection, String[] selectionArgs) {
        return mStore.delete(uri, selection, selectionArgs);
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] selectionArgs) {
        return mStore.update(uri, values, selection, selectionArgs);
    }
}
"""

STORE_JAVA = LICENSE_JAVA + """package com.gesher.server;

import android.content.ContentValues;
import android.database.Cursor;
import android.net.Uri;

import java.util.List;

/**
 * The logic of {@code content://@AUTHORITY@} (docs/@SNAKE@.md), free of the Binder glue in
 * {@link @NAME@Provider} so the host contracts run it unchanged. Generated by
 * tools/new_bridge.py: it knows no URI yet, and answers an unknown one as AOSP's providers
 * do ({@code IllegalArgumentException "Unknown URI"}, a null type). Add each table or item
 * path to {@link #match} with its contract (columns, permissions, notifications), backed by
 * real Windows data or by the provider's own SQLite database, never by invented rows.
 */
final class @NAME@Store {
    static final int NO_MATCH = -1;

    private final String mAuthority;

    @NAME@Store(String authority) {
        mAuthority = authority;
    }

    /** Which path {@code uri} names, or {@link #NO_MATCH}. */
    int match(Uri uri) {
        if (uri == null || !"content".equals(uri.getScheme())
                || !mAuthority.equals(uri.getAuthority())) {
            return NO_MATCH;
        }
        List<String> path = uri.getPathSegments();
        // e.g. if (path.size() == 1 && "items".equals(path.get(0))) return ITEMS;
        return NO_MATCH;
    }

    Cursor query(Uri uri, String[] projection, String selection, String[] selectionArgs,
            String sortOrder) {
        switch (match(uri)) {
            default:
                throw unknown(uri);
        }
    }

    String getType(Uri uri) {
        switch (match(uri)) {
            default:
                return null;
        }
    }

    Uri insert(Uri uri, ContentValues values) {
        switch (match(uri)) {
            default:
                throw unknown(uri);
        }
    }

    int delete(Uri uri, String selection, String[] selectionArgs) {
        switch (match(uri)) {
            default:
                throw unknown(uri);
        }
    }

    int update(Uri uri, ContentValues values, String selection, String[] selectionArgs) {
        switch (match(uri)) {
            default:
                throw unknown(uri);
        }
    }

    private static IllegalArgumentException unknown(Uri uri) {
        return new IllegalArgumentException("Unknown URI " + uri);
    }
}
"""

STANDIN_URI = """package android.net;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** Host stand-in (tests/@SNAKE@/standins): the parts of android.net.Uri the store reads. */
public final class Uri {
    private final java.net.URI mUri;

    private Uri(java.net.URI uri) {
        mUri = uri;
    }

    public static Uri parse(String s) {
        return new Uri(java.net.URI.create(s));
    }

    public String getScheme() {
        return mUri.getScheme();
    }

    public String getAuthority() {
        return mUri.getRawAuthority();
    }

    public List<String> getPathSegments() {
        List<String> segments = new ArrayList<>();
        String path = mUri.getPath();
        if (path != null) {
            for (String segment : path.split("/")) {
                if (!segment.isEmpty()) segments.add(segment);
            }
        }
        return Collections.unmodifiableList(segments);
    }

    @Override
    public String toString() {
        return mUri.toString();
    }
}
"""

STANDIN_VALUES = """package android.content;

import java.util.LinkedHashMap;
import java.util.Map;

/** Host stand-in (tests/@SNAKE@/standins): a key-value map as ContentValues. */
public final class ContentValues {
    private final Map<String, Object> mValues = new LinkedHashMap<>();

    public void put(String key, String value) {
        mValues.put(key, value);
    }

    public void put(String key, Long value) {
        mValues.put(key, value);
    }

    public Object get(String key) {
        return mValues.get(key);
    }

    public int size() {
        return mValues.size();
    }
}
"""

STANDIN_CURSOR = """package android.database;

/** Host stand-in (tests/@SNAKE@/standins): extend as the store returns rows. */
public interface Cursor extends java.io.Closeable {
    int getCount();
}
"""

PROVIDER_CONTRACTS = LICENSE_JAVA + """package com.gesher.server;

import android.content.ContentValues;
import android.net.Uri;

/**
 * Host contracts for content://@AUTHORITY@'s {@link @NAME@Store} (docs/@SNAKE@.md), run by
 * tools/test_@SNAKE@_contracts.py against the unchanged production class. Add checks for
 * each path you implement (columns, selection, permissions as the provider enforces them,
 * notifications); keep the unknown-URI checks.
 */
public final class @NAME@Contracts {
    private static int checks, failures;

    static void check(boolean condition, String description) {
        checks++;
        if (!condition) failures++;
        System.out.println((condition ? "PASS " : "FAIL ") + description);
    }

    static boolean unknownUri(Runnable call) {
        try {
            call.run();
            return false;
        } catch (IllegalArgumentException expected) {
            return String.valueOf(expected.getMessage()).startsWith("Unknown URI");
        }
    }

    public static void main(String[] args) {
        @NAME@Store store = new @NAME@Store("@AUTHORITY@");
        Uri root = Uri.parse("content://@AUTHORITY@/");
        Uri unknown = Uri.parse("content://@AUTHORITY@/no_such_table");
        Uri other = Uri.parse("content://not.@AUTHORITY@/no_such_table");
        Uri file = Uri.parse("file:///no_such_table");
        for (Uri uri : new Uri[] {root, unknown, other, file}) {
            check(store.match(uri) == @NAME@Store.NO_MATCH, uri + " matches nothing");
            check(unknownUri(() -> store.query(uri, null, null, null, null)),
                    "query " + uri + " is Unknown URI");
            check(unknownUri(() -> store.insert(uri, new ContentValues())),
                    "insert " + uri + " is Unknown URI, nothing stored");
            check(unknownUri(() -> store.update(uri, new ContentValues(), null, null)),
                    "update " + uri + " is Unknown URI");
            check(unknownUri(() -> store.delete(uri, null, null)),
                    "delete " + uri + " is Unknown URI");
            check(store.getType(uri) == null, "getType " + uri + " is null");
        }
        System.out.println(checks + " checks, " + failures + " failures");
        if (failures != 0) System.exit(1);
    }
}
"""

# --- docs and PR templates -----------------------------------------------------------------

DOC_SERVICE = """# @NAME@ (`@SERVICE_NAME@`, `@AIDL@`)

Generated by `tools/new_bridge.py`; replace every TODO before review. Recipe:
[docs/bridges/README.md](bridges/README.md).

## Android contract

- Interface: [`@AIDL@`](@AIDL_SOURCE@) at `@AOSP_TAG@`; manager registered by
  `SystemServiceRegistry` under `"@SERVICE_NAME@"`.
- AOSP's service: TODO (link the system-server implementation and what it answers on a
  device without the capability).

| Method an app reaches | Windows available | Unavailable (AOSP's answer, cited) | Permission / app op |
| --- | --- | --- | --- |
| TODO | TODO: Windows' real result | TODO | TODO |

Every method not in this table keeps `Default`'s answer and is logged by `StandIn`
(`--strict-services` throws). Do not register the service while a reachable method's
`Default` answer differs from AOSP's.

## Windows backend

- API: @API_DESCRIPTION@.
- `@NAME@Backend.availability()` maps Windows' own availability; a failure is `FAILED`
  with the HRESULT logged, never available.
- Natives: `compat/devices/@SNAKE@_win.{h,cc}`, `@SNAKE@_jni.cc` (`register_gesher_@SNAKE@`).

## Tests and their limits

| Layer | Command | Covers |
| --- | --- | --- |
| Java host contracts | `python3 tools/test_@SNAKE@_contracts.py --java-home "$JAVA_HOME"` | production Java against stand-ins; isolated test backend |
| Negative control | `... --source-ref upstream/main` | fails without this change |
| Windows host test | ci.yml `windows-host-contracts` | real Windows API, no UI |
| Manual | `tests/@SNAKE@/HUMAN_TEST.md` | real hardware and UI |

Not verified by these: TODO (ART on Windows end to end, specific hardware...).
"""

DOC_PROVIDER = """# content://@AUTHORITY@ (@NAME@)

Generated by `tools/new_bridge.py`; replace every TODO before review. Recipe:
[docs/bridges/README.md](bridges/README.md).

## Android contract

- Contract class: TODO (e.g. `android.provider.*`, link at `@AOSP_TAG@`).
- AOSP's provider: TODO (package, `AndroidManifest.xml` declaration: read/write
  permissions `@READ_PERMISSION_DOC@` / `@WRITE_PERMISSION_DOC@`, path permissions,
  `grantUriPermissions`).

| Path | Operations | Columns | Permission | Notes |
| --- | --- | --- | --- | --- |
| TODO | TODO | TODO | TODO | TODO |

Unknown paths: `IllegalArgumentException("Unknown URI ...")`, `getType` null, as AOSP's
providers answer.

## Data source

TODO: the Windows data (WinRT/Win32 API) or the provider's own SQLite database. Never
rows that do not exist on this device.

## Registration

`ContentProviders` constructs the provider with the system server and returns its holder
for `@AUTHORITY@` (patch printed by the generator). Also TODO: `PackageManagerService`
resolution (`resolveContentProvider`, `queryContentProviders`) as for the contacts
provider (`ContactsProviderSupport.providerForAuthority`).

## Tests and their limits

| Layer | Command | Covers |
| --- | --- | --- |
| Java host contracts | `python3 tools/test_@SNAKE@_contracts.py --java-home "$JAVA_HOME"` | `@NAME@Store` unchanged against stand-ins |
| Negative control | `... --source-ref upstream/main` | fails without this change |
| Manual | `tests/@SNAKE@/HUMAN_TEST.md` | an app on ART on Windows |

The Binder glue (`@NAME@Provider`) compiles only in `app/build.sh` against framework.jar.
"""

HUMAN_TEST = """# Manual test: @TITLE@

Run on a real Windows machine with the bridge built in (`gesher-app`), and record the
Windows edition, build and hardware in the PR.

1. Baseline: on `upstream/main`, run the test app below and note what it observes
   (expected: @BASELINE@).
2. With this branch: run the same steps and note what it observes.
3. Unavailable path: @UNAVAILABLE@ and confirm the app sees AOSP's
   unavailable/unsupported answer, never a success.
4. Permission path: revoke the permission the contract requires (Control Center or
   `gesher-app pm revoke`) and confirm the AOSP error.
@PROBE_STEP@
Test app: TODO (a minimal APK or a named public app; note its version). Record
logs from `%LOCALAPPDATA%\\Gesher\\logs\\<package>.log`.
"""

PR_BODY = """<!-- tools/new_bridge.py template: paste into the PR description, fill every TODO,
     and delete this file before committing. Format: CONTRIBUTING.md. -->
## Android contract

TODO: @CONTRACT@ (link the AOSP source at @AOSP_TAG@ and the Android documentation).

## Behavior before and after

| | Before (upstream main) | After |
| --- | --- | --- |
| What the app observes | TODO | TODO |
| Without the Windows capability | TODO | AOSP's unavailable answer: TODO |
| Permissions / app ops | TODO | TODO |

## Scope

- Inputs, results and capabilities come from Windows' real answers; nothing reports a
  success, a capability or a consent Windows did not report.
- No package-specific behavior; test doubles live only in `tests/@SNAKE@/`.
- Unresolved scope questions: TODO (or "none").

## Validation

- `python3 tools/test_@SNAKE@_contracts.py --java-home "$JAVA_HOME"`: TODO (paste the summary line).
- Negative control `--source-ref upstream/main`: fails as expected (TODO: paste).
@WINDOWS_VALIDATION@- Manual (`tests/@SNAKE@/HUMAN_TEST.md`): TODO.

Not verified: TODO (state what was not run: ART end to end, specific hardware...).
"""


# --- generation --------------------------------------------------------------------------

def write_files(root: Path, files: dict[str, str], force: bool) -> list[str]:
    existing = [r for r in files if (root / r).exists()]
    if existing and not force:
        raise SystemExit("refusing to overwrite: " + ", ".join(existing))
    for relative, text in files.items():
        path = root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8", newline="\n")
        if relative.startswith("tools/") and relative.endswith(".py"):
            path.chmod(0o755)
    return sorted(files)


def ci_windows_step(values: dict[str, str]) -> str:
    return fill("""      - name: Build @NAME@ bridge Windows contracts (docs/@SNAKE@.md)
        if: ${{ !cancelled() }}
        shell: cmd
        run: cl /nologo /std:c++17 /EHsc /W4 /WX /D_WIN32_WINNT=0x0A00 /Icompat\\devices tests\\@SNAKE@\\@SNAKE@_windows_test.cc compat\\devices\\@SNAKE@_win.cc compat\\devices\\winrt.cc /Fe:@SNAKE@-windows.exe ole32.lib
      - name: @NAME@ bridge against the real Windows API without UI
        if: ${{ !cancelled() }}
        shell: pwsh
        run: |
          & .\\@SNAKE@-windows.exe
          if ($LASTEXITCODE -ne 0) { throw '@NAME@ bridge Windows contracts failed' }
""", values)


def ci_java_step(values: dict[str, str]) -> str:
    return fill("""      - name: @NAME@ bridge host contracts (docs/@SNAKE@.md)
        run: python3 tools/test_@SNAKE@_contracts.py --java-home "$JAVA_HOME"

""", values)


def service(args: argparse.Namespace) -> tuple[dict[str, str], Patch]:
    check_name(args.name)
    if not re.fullmatch(r"[a-z][\w]*(\.[a-z][\w]*)*\.I[A-Z]\w*", args.aidl):
        raise SystemExit(f"--aidl {args.aidl!r}: a fully qualified AIDL interface (android.app.IFoo)")
    if not re.fullmatch(r"[a-z][a-z0-9_.]*", args.service_name):
        raise SystemExit(f"--service-name {args.service_name!r}: the binder service name")
    if args.native != "winrt" and args.winrt_class:
        raise SystemExit("--winrt-class needs --native winrt")
    if args.native != "win32" and args.win32_dll:
        raise SystemExit("--win32-dll needs --native win32")
    name, s = args.name, snake(args.name)
    package, simple = args.aidl.rsplit(".", 1)
    aidl_source = (f"{AOSP_MIRROR}/{args.aidl_path}" if args.aidl_path else
                   f"{AOSP_MIRROR}/core/java/{args.aidl.replace('.', '/')}.aidl")
    native = args.native != "none"
    if args.native == "winrt":
        api = (f"Windows Runtime class `{args.winrt_class}`" if args.winrt_class
               else "TODO: the Windows Runtime class (`--winrt-class`)")
    elif args.native == "win32":
        api = (f"Win32 `{args.win32_dll}`" if args.win32_dll
               else "TODO: the Win32 DLL and functions (`--win32-dll`)")
    else:
        api = "TODO: none yet (`--native none`)"
    values = {
        "NAME": name, "SNAKE": s, "AIDL": args.aidl, "AIDL_PACKAGE": package,
        "AIDL_SIMPLE": simple, "AIDL_SOURCE": aidl_source, "SERVICE_NAME": args.service_name,
        "AOSP_TAG": AOSP_TAG, "API_DESCRIPTION": api.replace("`", ""),
        "IMPL": f"Windows{name}" if native else "no backend yet (--native none)",
        "WINRT_CLASS": args.winrt_class or "", "WIN32_DLL": args.win32_dll or "",
    }
    production = [f"app/java/com/gesher/server/{name}Backend.java",
                  f"app/java/com/gesher/server/{name}Service.java"]
    files = {
        production[0]: fill(BACKEND_JAVA, values),
        production[1]: fill(SERVICE_JAVA, values),
        f"tests/{s}/standins/android/os/IInterface.java": fill(STANDIN_IINTERFACE, values),
        f"tests/{s}/standins/android/os/IBinder.java": fill(STANDIN_IBINDER, values),
        f"tests/{s}/standins/{package.replace('.', '/')}/{simple}.java": fill(STANDIN_AIDL, values),
    }
    if native:
        production.append(f"app/java/com/gesher/server/Windows{name}.java")
        files[production[2]] = fill(WINDOWS_JAVA, values)
    values["WINDOWS_CHECKS"] = fill(WINDOWS_CHECKS, values).rstrip("\n") if native else ""
    files[f"tests/{s}/{name}Contracts.java.in"] = fill(SERVICE_CONTRACTS, values)
    values["PRODUCTION_LIST"] = ", ".join(Path(p).stem for p in production)
    values["PRODUCTION_TUPLE"] = "".join(f'"{p}", ' for p in production).rstrip(" ")
    values["MISSING"] = (f"no {args.service_name} bridge at that revision, so the contracts "
                         "cannot run (expected for the negative control)")
    files[f"tools/test_{s}_contracts.py"] = fill(RUNNER_PY, values)

    has_probe = bool(args.winrt_class or args.win32_dll)
    values["PROBE_CHECK"] = "SUCCEEDED(probe)" if has_probe else "probe == E_NOTIMPL"
    values["PROBE_DESCRIPTION"] = (
        "the Windows API this bridge uses is present on the runner" if has_probe else
        "no Windows API is named yet, so the probe is E_NOTIMPL")
    if native:
        if args.native == "winrt":
            body = WIN_CC_WINRT_CLASS if args.winrt_class else WIN_CC_WINRT_NOCLASS
        else:
            body = WIN_CC_WIN32_DLL if args.win32_dll else WIN_CC_WIN32_NODLL
        files[f"compat/devices/{s}_win.h"] = fill(WIN_H, values)
        files[f"compat/devices/{s}_win.cc"] = fill(WIN_CC_HEAD + body + WIN_CC_AVAILABILITY, values)
        files[f"compat/devices/{s}_jni.cc"] = fill(JNI_CC, values)
        files[f"tests/{s}/{s}_windows_test.cc"] = fill(WINDOWS_TEST_CC, values)
        files[f"tests/{s}/{s}_probe.cc"] = fill(PROBE_CC, values)
    files[f"docs/{s}.md"] = fill(DOC_SERVICE, values)
    files[f"tests/{s}/HUMAN_TEST.md"] = fill(HUMAN_TEST, {
        **values, "TITLE": f"{name} (`{args.service_name}`)",
        "BASELINE": "TODO, e.g. getSystemService returns null or Default's answers",
        "UNAVAILABLE": "on a machine without the capability (or with it disabled in Windows "
                       "Settings), run the app",
        "PROBE_STEP": (f"5. Run `{s}-probe.exe` (tests/{s}/{s}_probe.cc) and attach its output.\n"
                       if native else ""),
    })
    files[f"tests/{s}/PR_BODY.md"] = fill(PR_BODY, {
        **values, "CONTRACT": f"`{args.aidl}` served as `\"{args.service_name}\"`",
        "WINDOWS_VALIDATION": ("- Windows host test (`windows-host-contracts`, windows-2022 and "
                               "windows-2025): TODO.\n" if native else ""),
    })

    patch = Patch(args.root)
    backend = f"Windows{name}.create()" if native else "null"
    patch.insert("app/java/com/gesher/server/Services.java", "        return created;\n",
                 fill(f"""        // @SERVICE_NAME@: @AIDL_SIMPLE@ over Windows (docs/@SNAKE@.md). Without the
        // natives the backend is null and every method gives AOSP's unavailable answer.
        services.put("@SERVICE_NAME@", StandIn.of(@AIDL@.class,
                new @NAME@Service({backend})).asBinder());
""", values), before=True, what="registration (Services.java)")
    patch.insert("app/build.sh", "  android.app.trust.ITrustManager \\\n",
                 f"  {args.aidl} \\\n", before=False, what="StubGen list (app/build.sh)")
    if native:
        patch.insert_sorted_line("compat/devices/devices.cmake",
                                 "target_sources(framework_runtime PRIVATE",
                                 f"  ${{CMAKE_SOURCE_DIR}}/compat/devices/{s}_jni.cc",
                                 r"^\s+\$\{CMAKE_SOURCE_DIR\}/compat/devices/\S+\.cc\)?\s*$",
                                 "sources (devices.cmake)")
        patch.insert_sorted_line("compat/devices/devices.cmake",
                                 "target_sources(framework_runtime PRIVATE",
                                 f"  ${{CMAKE_SOURCE_DIR}}/compat/devices/{s}_win.cc",
                                 r"^\s+\$\{CMAKE_SOURCE_DIR\}/compat/devices/\S+\.cc\)?\s*$",
                                 "sources (devices.cmake)")
        patch.insert("compat/devices/devices_jni.cc",
                     "int register_gesher_bluetooth(JNIEnv* env);  // bluetooth_jni.cc\n",
                     f"int register_gesher_{s}(JNIEnv* env);  // {s}_jni.cc\n",
                     before=False, what="declaration (devices_jni.cc)")
        patch.insert("compat/devices/devices_jni.cc", "  register_gesher_bluetooth(env);\n",
                     f"  register_gesher_{s}(env);\n", before=False,
                     what="registration (devices_jni.cc)")
        patch.insert(".github/workflows/ci.yml",
                     "      - name: Exact native reader ownership and handle reuse controls\n",
                     ci_windows_step(values), before=True, what="Windows step (ci.yml)")
    patch.insert(".github/workflows/ci.yml",
                 "      - name: MediaDataSource adapter contracts with checked JNI and UBSan\n",
                 ci_java_step(values), before=True, what="Java step (ci.yml)")
    return files, patch


def provider(args: argparse.Namespace) -> tuple[dict[str, str], Patch]:
    check_name(args.name)
    if not re.fullmatch(r"[a-z][a-z0-9_]*(\.[a-z0-9_]+)*", args.authority):
        raise SystemExit(f"--authority {args.authority!r}: a content authority such as bar")
    name, s = args.name, snake(args.name)
    quote = lambda p: f'"{p}"' if p else "null"
    values = {
        "NAME": name, "SNAKE": s, "AUTHORITY": args.authority, "AOSP_TAG": AOSP_TAG,
        "READ_PERMISSION": quote(args.read_permission),
        "WRITE_PERMISSION": quote(args.write_permission),
        "READ_PERMISSION_DOC": args.read_permission or "none",
        "WRITE_PERMISSION_DOC": args.write_permission or "none",
    }
    production = [f"app/java/com/gesher/server/{name}Store.java"]
    values["PRODUCTION_LIST"] = f"{name}Store"
    values["PRODUCTION_TUPLE"] = f'"{production[0]}",'
    values["MISSING"] = (f"no content://{args.authority} store at that revision, so the "
                         "contracts cannot run (expected for the negative control)")
    files = {
        f"app/java/com/gesher/server/{name}Provider.java": fill(PROVIDER_JAVA, values),
        production[0]: fill(STORE_JAVA, values),
        f"tests/{s}/standins/android/net/Uri.java": fill(STANDIN_URI, values),
        f"tests/{s}/standins/android/content/ContentValues.java": fill(STANDIN_VALUES, values),
        f"tests/{s}/standins/android/database/Cursor.java": fill(STANDIN_CURSOR, values),
        f"tests/{s}/{name}Contracts.java.in": fill(PROVIDER_CONTRACTS, values),
        f"tools/test_{s}_contracts.py": fill(RUNNER_PY, values),
        f"docs/{s}.md": fill(DOC_PROVIDER, values),
        f"tests/{s}/HUMAN_TEST.md": fill(HUMAN_TEST, {
            **values, "TITLE": f"content://{args.authority}",
            "BASELINE": "ContentResolver calls fail: the authority is unknown",
            "UNAVAILABLE": "query a path the provider does not serve",
            "PROBE_STEP": "",
        }),
        f"tests/{s}/PR_BODY.md": fill(PR_BODY, {
            **values, "CONTRACT": f"`content://{args.authority}`", "WINDOWS_VALIDATION": "",
        }),
    }
    patch = Patch(args.root)
    cp = "app/java/com/gesher/server/ContentProviders.java"
    field = f"m{name}Provider"
    patch.insert(cp, "    private final ContactsProvider mContacts;\n",
                 f"    private final {name}Provider {field};\n", before=False,
                 what="field (ContentProviders.java)")
    patch.insert(cp, "        mContacts = new ContactsProvider(this, pm, atm, mUriGrants);\n",
                 f"        {field} = new {name}Provider(this);  // content://{args.authority}, docs/{s}.md\n",
                 before=False, what="construction (ContentProviders.java)")
    patch.insert(cp, "        final ProviderInfo declared;\n        final ApkPackage declaredCode;\n",
                 f"""        if ({name}Provider.AUTHORITY.equals(name)) {{
            RegisteredProvider registration = registeredProvider(name);
            if (registration != {field}.registration || declaredProvider(mPm, name) != null) {{
                throw new SecurityException("{args.authority} authority is not uniquely registered");
            }}
            enforceAccess(actualPackage, registration.info);
            return {field}.holder();
        }}
""", before=True, what="holder (ContentProviders.getContentProvider)")
    patch.insert(".github/workflows/ci.yml",
                 "      - name: MediaDataSource adapter contracts with checked JNI and UBSan\n",
                 ci_java_step(values), before=True, what="Java step (ci.yml)")
    return files, patch


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="kind", required=True)
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--root", type=Path, default=ROOT,
                        help="the checkout to write into (default: this one)")
    common.add_argument("--patch-out", type=Path, help="also write the integration patch here")
    common.add_argument("--force", action="store_true", help="overwrite generated files")
    s = sub.add_parser("service", parents=[common], help="a system service (StandIn + StubGen)")
    s.add_argument("--name", required=True)
    s.add_argument("--aidl", required=True)
    s.add_argument("--aidl-path", help="its .aidl in frameworks/base, if not core/java/<package>")
    s.add_argument("--service-name", required=True)
    s.add_argument("--native", choices=("winrt", "win32", "none"), default="winrt")
    s.add_argument("--winrt-class", help="e.g. Windows.Devices.Geolocation.Geolocator")
    s.add_argument("--win32-dll", help="e.g. winspool.drv")
    p = sub.add_parser("provider", parents=[common], help="a content provider in the system server")
    p.add_argument("--name", required=True)
    p.add_argument("--authority", required=True)
    p.add_argument("--read-permission")
    p.add_argument("--write-permission")
    i = sub.add_parser("piid", help="the IID of a parameterized WinRT interface")
    i.add_argument("signature")
    args = parser.parse_args(argv)

    if args.kind == "piid":
        u = piid(args.signature)
        print(u)
        print(iid_initializer(u))
        return
    args.root = args.root.resolve()
    files, patch = service(args) if args.kind == "service" else provider(args)
    written = write_files(args.root, files, args.force)
    print("wrote:")
    for relative in written:
        print("  " + relative)
    diff = patch.diff()
    if args.patch_out:
        args.patch_out.write_text(diff, encoding="utf-8")
    print("\nIntegration patch (NOT applied; review, then `git apply`):\n")
    print(diff, end="")
    for item in patch.missing:
        print("\nWARNING " + item, file=sys.stderr)
    s_name = snake(args.name)
    print(f"\nNext: python3 tools/test_{s_name}_contracts.py --java-home \"$JAVA_HOME\"; "
          f"fill docs/{s_name}.md; delete tests/{s_name}/PR_BODY.md before committing.")
    if args.kind == "service":
        print("Do not apply the Services.java hunk until every method an application can reach "
              "answers what AOSP answers (docs/bridges/README.md).")


if __name__ == "__main__":
    main()
