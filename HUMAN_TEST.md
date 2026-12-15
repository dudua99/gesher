# Windows Share: human test

Branch `feat/windows-share` (dudua99/gesher). Machine: Windows 11 Pro build 26300,
MSVC 2022, a full llvm-mingw Gesher build in WSL. Record `winver` with each result.
CI cannot run this part: Windows' Share UI needs an interactive desktop.

## 1. Native probe (no Android), about 5 minutes

In a "Developer Command Prompt for VS 2022" at the repository root:

```bat
cl /nologo /std:c++17 /EHsc /W4 /WX /D_WIN32_WINNT=0x0A00 /DWINVER=0x0A00 /Icompat\devices ^
   tests\share\share_probe.cc compat\devices\share_win.cc compat\devices\winrt.cc ^
   /Fe:share-probe.exe ole32.lib user32.lib uuid.lib
share-probe.exe
```

Expected output and behavior:

| Step | Expected |
| --- | --- |
| Run `share-probe.exe` from an unelevated prompt | `Share UI available: yes`; a window "Gesher share probe (the app window)" opens |
| Wait | Windows' Share UI opens over that window; `state: showing` is printed |
| Look at the Share UI's preview | Title "Gesher share probe"; one file `gesher-share-probe.txt` |
| Choose a target (Mail, or "Nearby sharing" to yourself) | The target receives the text and the file; `state: ended` follows within seconds |
| Run again and dismiss the Share UI (Esc / click outside) | `state: ended` (`ShareCanceled`) |
| Run again and choose "Copy link" if offered | Windows sends neither `ShareCompleted` nor `ShareCanceled` for it; `state: ended` comes when Windows destroys the package (at most 30 minutes) |
| `share-probe.exe C:\path\to\photo.jpg` | The photo is offered with an image preview |

If the UI does not open, record the printed `failed (0x...)` HRESULT. This is the main
open question: whether `GetForWindow`/`ShowShareUIForWindow` work for an unpackaged
process with a cross-process owner window.

## 2. Through an Android app

Build and install Gesher from this branch as usual (WSL llvm-mingw build). Install any
app that shares text and a file through `Intent.createChooser`.

| Step | Expected |
| --- | --- |
| Share text from the app | Gesher's chooser lists the Android targets, then "Windows Share (Windows apps and devices)" last |
| Same, with Windows display language Hebrew | The row reads "שיתוף ב־Windows (יישומים ומכשירים של Windows)", right-aligned like the other Hebrew text of the dialog |
| Choose Windows Share | Windows' Share UI opens over the app's window; title = the share's subject (or the chooser title); the text in the preview |
| Complete the share to a Windows app | The Windows app receives the text unchanged; the Android app returns to the foreground; no Android app opens |
| Share a file the app owns (`content://`) | The target receives a file with the provider's display name, correct extension and the same bytes |
| After completing or dismissing, look in `%TEMP%\gesher_share` | No `share-*` directory remains (allow a few seconds) |
| An app that passes a chosen-component callback | No "shared to ..." confirmation for an Android component; no crash |
| An app whose only target is Windows (no Android app accepts the type) | The Share UI opens directly, without Gesher's chooser |
| An app that shares `file://` URIs | Windows Share is not listed |

Report: Windows build, app and version, which steps differ, and the `windows share:`
lines of the system server log.

## 3. Screenshots for UI approval

The workflow `.github/workflows/windows-share-shots.yml` on branch
`ci/windows-share-shots` takes them on `windows-2022` (draft release
`windows-share-shots`, only when the right-to-left check passes). To take the same
screenshots by hand on the test machine (Developer Command Prompt, JDK 21 in
`JAVA_HOME`, llvm-mingw for Windows in `MINGW_BIN`), from a checkout of
`ci/windows-share-shots`:

```bat
cl /nologo /W4 /WX tests\windows-share-shots\capture_chooser.c /Fe:capture_chooser.exe user32.lib gdi32.lib
pwsh -File tests\windows-share-shots\take-shots.ps1 -Tree . -Label after -Out shots ^
     -MingwBin %MINGW_BIN% -CaptureExe %CD%\capture_chooser.exe
```

(`take-shots.ps1` uses `RUNNER_TEMP` for its work folder: `set RUNNER_TEMP=%TEMP%` first.)
Expected: `shots\en-after-two.png`, `he-after-two.png`, `en-after-only.png`,
`he-after-only.png`, each `.log` listing the rows (`row 2: Windows Share (Windows apps
and devices)`, and in Hebrew `right-to-left reading: yes`). Alternatively press
Alt+PrintScreen while Gesher's real chooser is open in step 2.
