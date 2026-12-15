# Manual test: chooser right-to-left layout in Hebrew

Branch: `fix/chooser-rtl-layout` (dudua99/gesher). Machine: the Windows 11 Pro
test PC (build 26300) with MSVC 2022 and the llvm-mingw Gesher build in WSL.

## 1. Build (WSL)

```bash
git fetch https://github.com/dudua99/gesher fix/chooser-rtl-layout && git checkout FETCH_HEAD
# Your usual full build into out/ and dist/, then the CI-only fixtures:
ninja -C out account_chooser_test
tests/account-chooser-native/build.sh dist
cp out/account_chooser_test.exe dist/
```

## 2. Production fixture, both languages (PowerShell, Windows)

Runs the real chooser natives (`libgesher_account_crypto.so`) on a private desktop
that is never shown; nothing appears on screen.

```powershell
cd <dist folder>
foreach ($l in 'en-US','he-IL') {
  powershell -NoProfile -ExecutionPolicy Bypass -File ..\tests\windows\run-account-chooser-native.ps1 `
    -RuntimeDir . -OutputRoot "$env:TEMP\chooser-$l" -Locales $l
}
```

Expected, for each language, 16 `PASS  native account/intent chooser: <mode>` lines
and then `AccountChooserNative all 16 account/intent modes passed`.
On `main` the `he-IL` run fails at the first dialog mode with
`account chooser fixture failed at line <n>` (the new layout checks).

## 3. See it (real desktop)

Open any app that shares (Share in a gallery or browser) with at least two
targets, once with Windows display language English and once Hebrew (or set
`GESHER_LOCALES=he-IL` for the Gesher process). In Hebrew expect:

- the title-bar buttons (close X) on the LEFT, the title text on the right;
- Cancel at the far left, Select to its right (account chooser: Add account at
  the far right);
- brand, prompt and rows right-aligned; the package line stays left-to-right,
  left-aligned (as in the permission dialog).

English: unchanged (Add account left, Select, Cancel right; close X on the right).

## 4. Screenshots for the owner

Either download the draft release `chooser-rtl-shots` of dudua99/gesher (before/after
PNGs plus `rtl-check.txt`), or take them on the PC with the same harness:

```powershell
# Developer PowerShell for VS 2022, in a checkout of ci/chooser-rtl-shots, JAVA_HOME = a JDK 21
$env:RUNNER_TEMP = "$env:TEMP\shots-work"; $mingw = '<llvm-mingw>\bin'
cl /nologo /W4 /WX tests\chooser-rtl-shots\capture_chooser.c /Fe:capture_chooser.exe user32.lib gdi32.lib dwmapi.lib
tests\chooser-rtl-shots\take-shots.ps1 -Tree . -Label after -Out shots\after -MingwBin $mingw -CaptureExe "$PWD\capture_chooser.exe"
```

Keep the desktop clear while it runs: the shots are copied from the screen. It writes
`shots\after\{en,he}-after-{account,intent}.png` with a `.log` beside each (expect
`caption buttons: left` for `he-*` and `right` for `en-*`). The `shots\after-printwindow`
copies are not what the user sees, because PrintWindow mirrors the client area of a
window whose caption DWM mirrors. You can also press Alt+PrtScn on each dialog in step 3.

## Report back

The output of step 2 for both languages, and the screenshots.
