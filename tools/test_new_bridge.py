#!/usr/bin/env python3
# Copyright (C) 2026 The Gesher Authors
# SPDX-License-Identifier: Apache-2.0
"""Prove tools/new_bridge.py's output builds and its tests run (docs/bridges/README.md).

In a temporary copy of the files the generator reads (git archive of HEAD, or of
--source-ref), committed as a baseline:
  1. `piid` reproduces a known parameterized IID (IAsyncOperation of
     UserConsentVerificationResult, as compat/devices/hello_win.cc declares it);
  2. a service bridge for each --native kind and a provider bridge are generated;
     the generator refuses to overwrite them a second time;
  3. each integration patch applies to the copy (`git apply --check`, then applied),
     and touches only the files it names;
  4. each generated host-contract runner passes on a JDK, and fails with
     --source-ref <baseline> (the negative control: no bridge, no contracts);
  5. the generated C++ (bridge natives, JNI table, Windows test, probe) and
     compat/devices/winrt_await.h compile for x86_64-w64-mingw32: compiled and
     linked with llvm-mingw when found (--llvm-mingw, $LLVM_MINGW or PATH; CI pins
     llvm-mingw 20261006), else `clang++ -fsyntax-only --target=x86_64-w64-mingw32`
     when a distribution's mingw-w64 toolchain is installed (g++-mingw-w64-x86-64;
     this fallback was not exercised when the kit was written), else reported as
     SKIPPED (exit status unaffected; never claimed as compiled).
The JNI file is checked against the JDK's jni.h (string-literal warnings relaxed:
AOSP's jni.h declares those members const) plus three minimal stand-in headers
(log/log.h, nativehelper/JNIHelp.h, core_jni_helpers.h) written to the temp dir;
the real ones come from the AOSP checkout in the full build.
"""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
READ = ["app/java/com/gesher/server/Services.java",
        "app/java/com/gesher/server/ContentProviders.java", "app/build.sh",
        "compat/devices", ".github/workflows/ci.yml", "compat/credentials/include/jni_md.h"]
KNOWN_PIID = ("pinterface({9fc2b0bb-e446-44e2-aa61-9cab8f636af2};"
              "enum(Windows.Security.Credentials.UI.UserConsentVerificationResult;i4))",
              "fd596ffd-2318-558f-9dbe-d21df43764a5")

failures = 0


def check(ok: bool, what: str) -> None:
    global failures
    if not ok:
        failures += 1
    print(("PASS " if ok else "FAIL ") + what, flush=True)


def run(cmd: list[str], cwd: Path, **kw) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, **kw)


def git(cwd: Path, *args: str) -> str:
    return subprocess.check_output(["git", "-c", "user.name=new-bridge-test",
                                    "-c", "user.email=new-bridge-test@invalid", *args],
                                   cwd=cwd, text=True)


def find_llvm_mingw(explicit: str | None) -> Path | None:
    for candidate in (explicit, os.environ.get("LLVM_MINGW")):
        if candidate:
            path = Path(candidate) / "bin" / "x86_64-w64-mingw32-clang++"
            if path.is_file():
                return path
    found = shutil.which("x86_64-w64-mingw32-clang++")
    return Path(found) if found else None


def find_mingw_headers() -> Path | None:
    for candidate in ("/usr/x86_64-w64-mingw32/include",):
        if (Path(candidate) / "windows.h").is_file():
            return Path(candidate)
    return None


STUB_HEADERS = {
    "log/log.h": "#pragma once\n#include <stdio.h>\n"
                 "#define ALOGW(...) fprintf(stderr, __VA_ARGS__)\n"
                 "#define ALOGI(...) fprintf(stderr, __VA_ARGS__)\n",
    "nativehelper/JNIHelp.h": "#pragma once\n#include <jni.h>\n"
                              "#define NELEM(x) ((int)(sizeof(x) / sizeof((x)[0])))\n",
    "core_jni_helpers.h": "#pragma once\n#define GESHER_JNI(fn) reinterpret_cast<void*>(fn)\n",
}


def compile_cpp(copy: Path, snakes: list[str], llvm: Path | None, headers: Path | None,
                java_home: Path | None) -> None:
    devices = copy / "compat/devices"
    stubs = copy / "stub-include"
    for relative, text in STUB_HEADERS.items():
        (stubs / relative).parent.mkdir(parents=True, exist_ok=True)
        (stubs / relative).write_text(text)
    jdk_include = None
    for home in filter(None, (java_home, os.environ.get("JAVA_HOME"))):
        if (Path(home) / "include/jni.h").is_file():
            jdk_include = Path(home) / "include"
            break
    if jdk_include is None:
        javac = shutil.which("javac")
        if javac:
            home = Path(os.path.realpath(javac)).parents[1]
            if (home / "include/jni.h").is_file():
                jdk_include = home / "include"
    # jni.h includes jni_md.h: Gesher's Windows one (compat/credentials/include).
    jni_md = copy / "compat/credentials/include"
    warn = ["-std=c++17", "-Wall", "-Wextra", "-Werror", "-D_WIN32_WINNT=0x0A00",
            f"-I{devices}"]
    if llvm is None and headers is None:
        print("SKIPPED C++: no llvm-mingw (--llvm-mingw, $LLVM_MINGW, PATH) and no mingw-w64 "
              "headers; the generated C++ was not compiled", flush=True)
        return
    if llvm is not None:
        base = [str(llvm)]
        how = f"compiled and linked with {llvm}"
    else:
        # clang's MinGW driver finds a distribution's mingw-w64 GCC toolchain (headers and
        # libstdc++) under /usr by itself; llvm-mingw's libc++ needs llvm-mingw's own clang.
        base = ["clang++", "--target=x86_64-w64-mingw32", "-fsyntax-only"]
        how = "syntax-checked with clang++ --target=x86_64-w64-mingw32"
    out = copy / "out"
    out.mkdir(exist_ok=True)

    def build(sources: list[Path], exe: str, extra: list[str] = ()) -> bool:
        cmd = base + warn + list(extra) + [str(s) for s in sources]
        if llvm is not None:
            cmd += ["-o", str(out / exe), "-lole32"]
        result = run(cmd, copy, timeout=300)
        if result.returncode != 0:
            print(result.stdout + result.stderr, flush=True)
        return result.returncode == 0

    check(build([copy / "tests/bridges/winrt_await_windows_test.cc", devices / "winrt.cc"],
                "winrt-await.exe"), f"winrt_await.h and its Windows test: {how}")
    for s in snakes:
        test = copy / f"tests/{s}/{s}_windows_test.cc"
        probe = copy / f"tests/{s}/{s}_probe.cc"
        check(build([test, devices / f"{s}_win.cc", devices / "winrt.cc"], f"{s}-windows.exe"),
              f"{s}: natives + Windows host test: {how}")
        check(build([probe, devices / f"{s}_win.cc", devices / "winrt.cc"], f"{s}-probe.exe"),
              f"{s}: natives + manual probe: {how}")
        if jdk_include is None:
            print(f"SKIPPED {s}_jni.cc: no JDK include/jni.h found", flush=True)
            continue
        # The JDK's jni.h declares JNINativeMethod's strings char*; AOSP's libnativehelper
        # jni.h, which the real build uses, declares them const char*.
        jni = base + warn + ["-fsyntax-only", "-Wno-writable-strings", f"-I{stubs}",
                             f"-I{jdk_include}", f"-I{jni_md}",
                             str(devices / f"{s}_jni.cc")]
        result = run(jni, copy, timeout=300)
        if result.returncode != 0:
            print(result.stdout + result.stderr, flush=True)
        check(result.returncode == 0,
              f"{s}_jni.cc: syntax-checked for x86_64-w64-mingw32 (stand-in AOSP headers)")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--java-home", type=Path, default=os.environ.get("JAVA_HOME"))
    parser.add_argument("--llvm-mingw", help="an llvm-mingw directory (with bin/)")
    parser.add_argument("--source-ref", default="HEAD",
                        help="the revision whose files the copy starts from (default HEAD)")
    parser.add_argument("--keep", action="store_true", help="keep the temporary copy")
    args = parser.parse_args()
    java = ["--java-home", str(args.java_home)] if args.java_home else []

    with tempfile.TemporaryDirectory(prefix="gesher-new-bridge-") as temporary:
        copy = Path(temporary) / "copy"
        copy.mkdir()
        archive = subprocess.run(["git", "archive", args.source_ref, *READ], cwd=ROOT,
                                 capture_output=True, check=True).stdout
        subprocess.run(["tar", "-x", "-C", str(copy)], input=archive, check=True)
        # The kit itself, as in this working tree (it may be uncommitted while developed).
        for relative in ("tools/new_bridge.py", "compat/devices/winrt_await.h",
                         "tests/bridges/winrt_await_windows_test.cc"):
            (copy / relative).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / relative, copy / relative)
        git(copy, "init", "-q")
        git(copy, "add", "-A")
        git(copy, "commit", "-qm", "baseline")
        baseline = git(copy, "rev-parse", "HEAD").strip()
        generator = [sys.executable, "tools/new_bridge.py"]

        result = run(generator + ["piid", KNOWN_PIID[0]], copy)
        check(result.returncode == 0 and result.stdout.split()[0] == KNOWN_PIID[1],
              "piid reproduces IAsyncOperation<UserConsentVerificationResult>'s IID")

        bridges = [
            ("service", "FooSensor", ["--aidl", "android.hardware.IFooSensorManager",
                                      "--service-name", "foo_sensor", "--native", "winrt",
                                      "--winrt-class", "Windows.Devices.Geolocation.Geolocator"]),
            ("service", "WinrtPending", ["--aidl", "android.app.IWinrtPendingManager",
                                         "--service-name", "winrt_pending", "--native", "winrt"]),
            ("service", "Spooler", ["--aidl", "android.print.ISpoolerManager",
                                    "--service-name", "spooler", "--native", "win32",
                                    "--win32-dll", "winspool.drv"]),
            ("service", "JavaOnly", ["--aidl", "android.os.IJavaOnlyManager",
                                     "--service-name", "java_only", "--native", "none"]),
            ("provider", "BarItems", ["--authority", "bar.items",
                                      "--read-permission", "android.permission.READ_BAR"]),
        ]
        native_snakes = []
        for kind, name, extra in bridges:
            snake = __import__("re").sub(r"(?<=[a-z0-9])(?=[A-Z])", "_", name).lower()
            patch = copy / f"{snake}.patch"
            result = run(generator + [kind, "--name", name, *extra, "--patch-out", str(patch)],
                         copy)
            check(result.returncode == 0 and "WARNING" not in result.stderr,
                  f"{kind} {name}: generated with a complete integration patch")
            if result.returncode != 0 or result.stderr:
                print(result.stdout + result.stderr, flush=True)
            again = run(generator + [kind, "--name", name, *extra], copy)
            check(again.returncode != 0 and "refusing to overwrite" in again.stderr,
                  f"{kind} {name}: a second run refuses to overwrite")
            applies = run(["git", "apply", "--check", str(patch)], copy)
            check(applies.returncode == 0, f"{kind} {name}: integration patch applies")
            if applies.returncode == 0:
                run(["git", "apply", str(patch)], copy)
            touched = set(git(copy, "diff", "--name-only").split())
            allowed = {"app/java/com/gesher/server/Services.java", "app/build.sh",
                       "compat/devices/devices.cmake", "compat/devices/devices_jni.cc",
                       ".github/workflows/ci.yml",
                       "app/java/com/gesher/server/ContentProviders.java"}
            check(touched <= allowed, f"{kind} {name}: the patch edits only {sorted(touched)}")
            git(copy, "add", "-A")
            git(copy, "commit", "-qm", f"generate {name}")

            runner = ["tools/test_" + snake + "_contracts.py", *java]
            ok = run([sys.executable, *runner], copy, timeout=600)
            check(ok.returncode == 0 and ", 0 failures" in ok.stdout,
                  f"{kind} {name}: generated host contracts pass")
            if ok.returncode != 0:
                print(ok.stdout + ok.stderr, flush=True)
            negative = run([sys.executable, *runner, "--source-ref", baseline], copy, timeout=600)
            check(negative.returncode != 0 and "FAIL" in negative.stdout,
                  f"{kind} {name}: negative control fails at the baseline")
            if kind == "service" and "--native" in extra and extra[extra.index("--native") + 1] != "none":
                native_snakes.append(snake)

        services = (copy / "app/java/com/gesher/server/Services.java").read_text()
        build = (copy / "app/build.sh").read_text()
        cmake = (copy / "compat/devices/devices.cmake").read_text()
        check('services.put("foo_sensor"' in services and "new JavaOnlyService(null)" in services,
              "Services.java registers the generated services as printed")
        check("  android.hardware.IFooSensorManager \\\n" in build,
              "app/build.sh's StubGen list names the generated interface")
        check("compat/devices/foo_sensor_win.cc" in cmake and cmake.rstrip().endswith(
              "target_link_libraries(framework_runtime PUBLIC camera_metadata)"),
              "devices.cmake lists the generated natives and stays well formed")
        check(run(["bash", "-n", "app/build.sh"], copy).returncode == 0,
              "patched app/build.sh is valid shell")
        try:
            import yaml  # type: ignore
            yaml.safe_load((copy / ".github/workflows/ci.yml").read_text())
            check(True, "patched ci.yml is valid YAML")
        except ImportError:
            print("SKIPPED ci.yml YAML parse: PyYAML not installed", flush=True)
        except Exception as error:  # noqa: BLE001 - reported as a failure
            check(False, f"patched ci.yml is valid YAML: {error}")

        compile_cpp(copy, native_snakes, find_llvm_mingw(args.llvm_mingw), find_mingw_headers(),
                    args.java_home)
        if args.keep:
            kept = Path(tempfile.mkdtemp(prefix="gesher-new-bridge-kept-"))
            shutil.copytree(copy, kept / "copy")
            print(f"kept {kept / 'copy'}")

    print(f"{failures} failures")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
