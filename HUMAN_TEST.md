# Abstract AF_UNIX names (#733): manual test on Windows

Machine: Windows 11 Pro 26300 with MSVC 2022 and the full llvm-mingw Gesher
build in WSL. Branch `feat/posix-abstract-unix` (head given in PR_BODY.md).
This change adds no Gesher UI: there is nothing to screenshot except the probe
app's own text window, which is test output.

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
