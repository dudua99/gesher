# Abstract AF_UNIX names (#733): manual test on Windows

Machine: Windows 11 Pro 26300 with MSVC 2022 and the full llvm-mingw Gesher
build in WSL. Branch `feat/posix-abstract-unix` (head given in PR_BODY.md).
This change adds no Gesher UI: there is nothing to screenshot except the probe
app's own text window, which is test output.

## 0. Round 2 so far: the connect policy and the launch policy (run these first)

Round 2 replaces the per-application files with one shared namespace in the
broker. This push has the first part only: the Android connect rule (SELinux
domain + MLS) as a pure policy, and the trusted launch policy carried from the
package manager into both brokers' peer records. Nothing reads the launch policy
yet, so applications must behave exactly as before; sections 0.4-0.5 check that.
Sections 1-4 below still test the round-1 per-application mechanism, which is
still in the branch until the namespace change lands.

### 0.1 Connect-policy table (MSVC, no install)

In "x64 Native Tools Command Prompt for VS 2022", from the repository root:

    git fetch origin feat/posix-abstract-unix && git checkout feat/posix-abstract-unix
    cl /nologo /std:c++17 /EHsc /W4 /WX tests\native\android_connect_policy_test.cc /Fe:android-connect-policy-test.exe
    android-connect-policy-test.exe

Expected: no compiler warnings, no `FAIL` lines, last line

    android connect policy: 114 checks, 0 failures

and `echo %errorlevel%` prints `0`.

### 0.2 Launch policy in the broker's peer record (llvm-mingw in WSL, run on Windows)

In WSL, from the repository root (`$LLVM_MINGW` is the pinned llvm-mingw):

    $LLVM_MINGW/bin/x86_64-w64-mingw32-clang++ -std=c++20 -Wall -Wextra -Werror -static \
      -DWIN32_LEAN_AND_MEAN -DNOMINMAX -D_WIN32_WINNT=0x0A00 -Icompat/posix/include \
      tests/native/peer_launch_policy_test.cc -o peer-launch-policy-test.exe -lbcrypt -ladvapi32 -lmincore

Copy `peer-launch-policy-test.exe` to Windows and run it from an ordinary
(not elevated) Command Prompt. Expected, exactly:

    PASS  an application enrolls with its launch policy
    PASS  the enrolled peer keeps that launch policy
    PASS  an application enrolls without a launch policy
    PASS  a peer enrolled without one has none
    PASS  a system role cannot be enrolled with an application launch policy
    PASS  the same system role enrolls without one
    PASS  the system server carries no launch policy
    peer launch policy: 0 failures

### 0.3 Protected peer registration (MSVC, no install)

From the same prompt:

    cmake -S probes/binder-protected -B out\binder-protected -G Ninja -DCMAKE_BUILD_TYPE=Release
    cmake --build out\binder-protected
    ctest --test-dir out\binder-protected --output-on-failure

Expected: `100% tests passed`. `binder_protected_peers` includes
"reject an application launch policy on a system role" and "the registered peer
keeps its launch policy"; `binder_protected_bootstrap` sends a registration frame
with a launch policy.

### 0.4 Launches still work with the new launch wires (installed build)

Build and install Gesher from the branch (section 2). The launcher wire is now
version 3, the protected runtime spawn wire version 7 and the broker bootstrap
wire version 5; a stale component would refuse every launch. With the protected
runtime (the default):

1. Open any installed ordinary app (for example the Aurora Store): it starts.
2. Open microG settings (`com.google.android.gms`) and the Play Store
   (`com.android.vending`) if installed: both start.
3. If an app has the operator sandbox opt-out, open it: it starts.
4. In `%ProgramData%\Gesher Protected Android\<SID>\logs`, the newest startup
   log has no `ERROR_INVALID_DATA` (13) or `ERROR_INVALID_PARAMETER` (87) at
   `launch.register-binder-peer`.

Expected: every app starts as it did before this branch.

### 0.5 Round-1 checks

Sections 1-4 below are unchanged and still apply to this push.

## 5. Round 2 (a): the shared namespace in the unprotected broker (run after section 0)

Branch head: the `feat/posix-abstract-unix` head in PR_BODY.md (16f27f1 or later).
This step moves abstract names of the unprotected runtime's managed stream
sockets into binderd's one namespace. Installed apps run in the protected
runtime, which still uses the round-1 per-application names (sections 1-3 keep
their round-1 expectations until step (b)).

### 5.1 Registry table (MSVC, no install)

In "x64 Native Tools Command Prompt for VS 2022", from the repository root:

    cl /nologo /std:c++17 /EHsc /W4 /WX tests\native\abstract_names_test.cc /Fe:abstract-names-test.exe
    abstract-names-test.exe

Expected: no compiler warnings, no `FAIL` lines, last line

    abstract names: 110 checks, 0 failures

and `echo %errorlevel%` prints `0`.

### 5.2 Two real processes through a real binderd (llvm-mingw build, run on Windows)

From a full llvm-mingw Gesher build in WSL (section 2), copy `binderd.exe` and
`unix_rights_process_test.exe` from the build directory into one Windows folder,
for example `C:\gesher-733`. In PowerShell there (not elevated):

    cd C:\gesher-733
    $device = 'rights-processes-' + [guid]::NewGuid().ToString('N')
    $broker = Start-Process -FilePath .\binderd.exe -ArgumentList $device -PassThru -WindowStyle Hidden
    Start-Sleep -Milliseconds 500
    $env:GESHER_BINDER = $device
    .\unix_rights_process_test.exe | Tee-Object -FilePath out.txt
    Stop-Process -Id $broker.Id -Force
    Select-String -Path out.txt -Pattern 'abstract|ABSTRACT|checks,'

Expected (these are the same commands as the CI `native-libs` track): 14
`abstract:` lines, each ending in `ok` and none in `FAIL`, among them

    abstract: another process gets EADDRINUSE for the bound name             ok
    abstract: connect to a name nobody bound is ECONNREFUSED                 ok
    abstract: another process connects, and its byte arrives                 ok
    abstract: after this process closes it, the name is still bound (the child holds it) ok
    abstract: the holder's death frees the name for a new bind               ok

a line `ABSTRACT_LAST_REFERENCE bind_attempts=<n>` (report n; 1 means the name
was free at the first bind after the holder died), and the last line ends with
` checks, 0 failures`. Since a0095da the run also prints

    ABSTRACT_CONNECT accepted=1 accept_errno=0 recv=1 recv_errno=0 client_exit=0
    ABSTRACT_HELD_CONNECT client_exit=0

Report both lines whatever they say. Before a0095da the three connection cases
failed on Windows (CI 49743675065); a `client_exit=203` there means the client's
send was refused.

Nothing is left in the broker's hidden directory for this device afterwards:

    Get-ChildItem "$env:LOCALAPPDATA\Gesher\u" -Force | Measure-Object

prints the same `Count` before and after the run (the test cleans up its own
pathname files; the broker deletes each abstract name's hidden file with it).

### 5.3 Step (b) so far: the protected broker's listener queue (MSVC, no install)

Branch head a0095da or later. In "x64 Native Tools Command Prompt for VS 2022",
from the repository root:

    cl /nologo /std:c++17 /EHsc /W4 /WX tests\native\local_listener_test.cc /Fe:local-listener-test.exe
    local-listener-test.exe

Expected: no compiler warnings, no `FAIL` lines, last line

    local listener: 37 checks, 0 failures

and `echo %errorlevel%` prints `0`. Nothing else of step (b) can be run by hand
yet: the queue is not wired into the protected relay, so an installed app still
behaves as in sections 1-3.

### 5.4 Not covered manually yet

EACCES between two real apps needs two enrolled apps with launch policies in one
broker. Installed apps use the protected runtime, which gets the shared namespace
in step (b); section 3's probe then changes its expectation for the outsider from
`Connection refused` to `Permission denied`. Until then the policy is covered by
5.1 and the connect-policy table (0.1).

## 1. Windows host test (no Gesher install needed)

In "x64 Native Tools Command Prompt for VS 2022", from the repository root:

    git fetch origin feat/posix-abstract-unix && git checkout feat/posix-abstract-unix
    cl /nologo /std:c++17 /EHsc /W4 /WX /D_WIN32_WINNT=0x0A00 /DNOMINMAX tests\native\abstract_unix_windows_test.cc compat\posix\src\abstract_unix.cc /Fe:abstract-unix-test.exe ws2_32.lib bcrypt.lib
    abstract-unix-test.exe

Expected: it compiles with no warnings, prints 32 lines ending in `: ok`, and the last line is

    abstract AF_UNIX: 32 checks, 0 failures

and the exit code is 0 (`echo %errorlevel%` prints `0`). It starts the same exe
twice as a child process (`--hold` is killed on purpose, `--connect` connects
from a second process). `%TEMP%\gesher-abstract-<pid>` is removed at the end.
The checks include `a second process connects to the name: ok`,
`the killed owner's name is free to bind: ok` and
`every bound name is gone from disk once closed: ok`.

The same file also cross-compiles in WSL with the pinned llvm-mingw:

    x86_64-w64-mingw32-clang++ -std=c++17 -municode -Wall -Wextra -Werror -D_WIN32_WINNT=0x0A00 -DNOMINMAX \
      tests/native/abstract_unix_windows_test.cc compat/posix/src/abstract_unix.cc \
      -o abstract-unix-test.exe -lws2_32 -lbcrypt

## 2. Build and install Gesher from the branch

In WSL: the usual full Gesher build and installer from `feat/posix-abstract-unix`,
then install it on Windows over the existing Gesher (protected runtime, the
default).

## 3. Probe app: LocalServerSocket and LocalSocket in an installed app

Make a directory `abstractprobe` (outside the repository is fine) with the four
files below. Then copy `tests/apps/lifeapp/build.sh` into it as `build.sh` and run
`sed -i 's/lifeapp/abstractprobe/g' build.sh`.

`abstractprobe/AndroidManifest.xml`:

```xml
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="com.gesher.abstractprobe" android:versionCode="1" android:versionName="1.0">
    <application android:label="@string/app_name">
        <activity android:name="com.gesher.abstractprobe.ProbeActivity" android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
        <service android:name="com.gesher.abstractprobe.PeerService"
            android:process=":peer" android:exported="false" />
    </application>
</manifest>
```

`abstractprobe/res/values/strings.xml`:

```xml
<resources><string name="app_name">Abstract probe</string></resources>
```

`abstractprobe/java/com/gesher/abstractprobe/ProbeActivity.java`:

```java
package com.gesher.abstractprobe;

import android.app.Activity;
import android.content.Intent;
import android.net.LocalServerSocket;
import android.net.LocalSocket;
import android.net.LocalSocketAddress;
import android.os.Bundle;
import android.os.Process;
import android.system.Os;
import android.util.Log;
import android.widget.TextView;
import java.io.IOException;
import java.io.InputStream;

/** Abstract AF_UNIX names through LocalServerSocket/LocalSocket (gesher #733). */
public final class ProbeActivity extends Activity {
  static final String NAME = "gesher.probe.abstract";
  static final String TAG = "AbstractProbe";
  private final StringBuilder report = new StringBuilder();
  private TextView view;

  @Override protected void onCreate(Bundle state) {
    super.onCreate(state);
    view = new TextView(this);
    setContentView(view);
    boolean outsider = getPackageName().endsWith(".outsider");
    new Thread(outsider ? this::outsider : this::owner).start();
  }

  private void line(String text) {
    Log.i(TAG, text);
    runOnUiThread(() -> {
      report.append(text).append('\n');
      view.setText(report);
    });
  }

  private String connect(String name) {
    try (LocalSocket socket = new LocalSocket()) {
      socket.connect(new LocalSocketAddress(name));
      return "connected";
    } catch (IOException e) {
      return "IOException: " + e.getMessage();
    }
  }

  private void owner() {
    try {
      line("1 unbound name: " + connect("gesher.probe.unbound"));
      LocalServerSocket server = new LocalServerSocket(NAME);
      line("2 bound: " + Os.getsockname(server.getFileDescriptor()));
      try {
        new LocalServerSocket(NAME).close();
        line("3 second bind: bound (WRONG)");
      } catch (IOException e) {
        line("3 second bind: IOException: " + e.getMessage());
      }
      startService(new Intent(this, PeerService.class));
      try (LocalSocket peer = server.accept()) {
        byte[] buffer = new byte[64];
        InputStream input = peer.getInputStream();
        int count = input.read(buffer);
        line("4 accepted: \"" + new String(buffer, 0, Math.max(count, 0), "UTF-8") + "\", this pid "
            + Process.myPid());
      }
      server.close();
      line("5 after close: " + connect(NAME));
      server = new LocalServerSocket(NAME);
      line("6 rebind: " + Os.getsockname(server.getFileDescriptor()));
      line("7 holding " + NAME + " for 60 s: start the outsider now");
      Thread.sleep(60000);
      server.close();
      line("8 done");
    } catch (Exception e) {
      line("FAILED: " + e);
    }
  }

  private void outsider() {
    line("outsider " + getPackageName() + ": " + connect(NAME));
  }
}
```

`abstractprobe/java/com/gesher/abstractprobe/PeerService.java`:

```java
package com.gesher.abstractprobe;

import android.app.Service;
import android.content.Intent;
import android.net.LocalSocket;
import android.net.LocalSocketAddress;
import android.os.IBinder;
import android.os.Process;
import android.util.Log;
import java.io.IOException;

/** Runs in the app's ":peer" process and connects to the owner's abstract name. */
public final class PeerService extends Service {
  @Override public int onStartCommand(Intent intent, int flags, int id) {
    new Thread(() -> {
      try (LocalSocket socket = new LocalSocket()) {
        socket.connect(new LocalSocketAddress(ProbeActivity.NAME));
        socket.getOutputStream().write(("peer pid " + Process.myPid()).getBytes("UTF-8"));
        Log.i(ProbeActivity.TAG, "peer connected from pid " + Process.myPid());
      } catch (IOException e) {
        Log.i(ProbeActivity.TAG, "peer: IOException: " + e.getMessage());
      }
      stopSelf();
    }).start();
    return START_NOT_STICKY;
  }

  @Override public IBinder onBind(Intent intent) { return null; }
}
```

Build two APKs in WSL with the framework outputs of your Gesher build (the same
arguments as `.github/workflows/framework.yml` passes to `tests/apps/lifeapp/build.sh`):

    cd abstractprobe
    ./build.sh out --framework-res <build>/framework-res/framework-res.apk \
        --framework-classes <build>/framework/classes --core-classes <build>/coremod
    sed -i 's/package="com.gesher.abstractprobe"/package="com.gesher.abstractprobe.outsider"/' AndroidManifest.xml
    ./build.sh out-outsider --framework-res <build>/framework-res/framework-res.apk \
        --framework-classes <build>/framework/classes --core-classes <build>/coremod

On Windows (PowerShell):

    $app = "$env:LOCALAPPDATA\Programs\Gesher\gesher-app.cmd"
    & $app install <path>\out\abstractprobe.apk
    & $app install <path>\out-outsider\abstractprobe.apk
    & $app launch com.gesher.abstractprobe

Expected in the probe's window, in this order (pids vary):

    1 unbound name: IOException: Connection refused
    2 bound: UnixSocketAddress[sun_path=[0, 103, 101, 115, 104, 101, 114, 46, 112, 114, 111, 98, 101, 46, 97, 98, 115, 116, 114, 97, 99, 116]]
    3 second bind: IOException: Address already in use
    4 accepted: "peer pid <P>", this pid <Q>        (P and Q differ: two processes)
    5 after close: IOException: Connection refused
    6 rebind: UnixSocketAddress[sun_path=[0, 103, 101, ...same as line 2]]
    7 holding gesher.probe.abstract for 60 s: start the outsider now

Lines 2 and 6 print libcore's `UnixSocketAddress`; what matters is the byte
list: a 0, then the name's 21 bytes, and nothing after them.

Within those 60 seconds:

    & $app launch com.gesher.abstractprobe.outsider

Expected in the outsider's window:

    outsider com.gesher.abstractprobe.outsider: IOException: Connection refused

It must be "Connection refused", not "connected" and not "Permission denied".
Then the first window shows `8 done`. Take a screenshot of each window
(Win+Shift+S) for the PR.

Also check that nothing is left behind: after `8 done`, close the app. As an administrator,
the app's temp directory (`%ProgramData%\Gesher Protected Android\<your SID>\tmp\com.gesher.abstractprobe.<installation>`)
holds no `gu-*` file. Expected command output: nothing.

    Get-ChildItem "$env:ProgramData\Gesher Protected Android\*\tmp\com.gesher.abstractprobe.*\gu-*" -Force -ErrorAction SilentlyContinue

If line 2 says `IOException: File name too long` instead, the data volume has no 8.3
short names and the per-app `TEMP` path does not fit `sun_path`. Report that
with the output of `fsutil 8dot3name query C:`.

## 4. Framework test on ART (optional; also in the Windows test tracks)

`gesher.FrameworkLocalSocketTest` (tests/dex-framework) now includes the
abstract round trip. With a built `framework-tests.dex`, run it through
`tests\windows\run-framework-jni.ps1` with `-Classes gesher.FrameworkLocalSocketTest`.
Expected output includes `FrameworkLocalSocketTest all passed`.
