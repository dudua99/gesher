# Human test: "Add to calendar" through the Windows calendar app

Branch `feat/windows-calendar-insert`. Machine: the owner's Windows 11 Pro (build 26300)
with Outlook or Windows Calendar, MSVC 2022, and the full llvm-mingw Gesher build in WSL.
Nothing here needs a Microsoft account; no event is saved unless you press Save.

Please paste the full output of steps 1, 3 and 4 into the PR conversation and attach the
four screenshots of step 5.

## 1. Windows host test (x64 Native Tools Command Prompt for VS 2022)

From the checkout (Windows side):

```
cl /nologo /std:c++17 /EHsc /W4 /WX /D_WIN32_WINNT=0x0A00 /DWINVER=0x0A00 compat\devsvc\url_handlers_win.cc compat\devsvc\calendar_event_win.cc tests\uri-handlers\calendar_event_windows_test.cc /Fe:calendar-event-test.exe shlwapi.lib shell32.lib ole32.lib uuid.lib advapi32.lib user32.lib
calendar-event-test.exe
```

Expected: it builds with no warning, and the output is exactly this except for the
`info` lines and `<pid>`:

```
ok   empty:  is invalid extension
ok   no dot: ics is invalid extension
ok   dot only: . is invalid extension
ok   space: .i cs is invalid extension
ok   path: ..\ics is invalid extension
ok   stream name: .ics:stream is invalid extension
ok   too long: .aaaaaaaaaaaaaaaaa is invalid extension
ok   unregistered extension: .gtcal<pid> is not registered
ok   per-user test file types created
ok   per-user file type with an open command: .gtcal<pid> is registered
ok   per-user file type without a verb: .gtbare<pid> is not registered
ok   after removal: .gtcal<pid> is not registered
info .ics: registered (hr 0x00000001)
ok   .ics is asked about and answered cleanly
ok   a VCALENDAR object is one
ok   empty is not
ok   no final CRLF
ok   not a calendar
ok   a NUL
ok   too long
ok   an invalid event is refused before anything is written or opened
info event folder: C:\Users\<you>\AppData\Local\Gesher\calendar-events
ok   the user's event folder is %LOCALAPPDATA%\Gesher\calendar-events
ok   each event gets a new file
ok   the file is an .ics file
ok   the file holds the event as UTF-8 (Hebrew), without a BOM
ok   text that is not UTF-16 is not written
ok   stale-file fixtures created
ok   an event file older than a day is removed
ok   younger event files stay
ok   only *.ics files are removed
calendar-event PASSED: 29 checks, 0 failures
```

Exit code 0. Nothing opens. With Outlook or Windows Calendar installed, `info .ics` must
say `registered`; please report it if it does not. The test writes and removes
`HKCU\Software\Classes\.gtcal<pid>`, `.gtbare<pid>`, `Gesher.CalendarTest.<pid>` and
`Gesher.CalendarTest.<pid>.Bare`, and a temporary folder under `%TEMP%`. It creates
`%LOCALAPPDATA%\Gesher\calendar-events` if it is missing (empty).

## 2. Build Gesher and the probe app (WSL)

Build as in README.md "Building" (the same as the URI handler human test):

```
tools/fetch-aosp.sh
python3 tools/toolchain/prepare_pthread_cancel.py build
export GESHER_HOST_PTHREAD_SELECTION=publisher-cancel
export GESHER_PTHREAD_CANCEL_RECEIPT="$PWD/out-pthread-cancel/pthread-cancel-receipt.json"
export GESHER_PTHREAD_CANCEL_RECEIPT_SHA256="$(sha256sum "$GESHER_PTHREAD_CANCEL_RECEIPT" | cut -d' ' -f1)"
gesher_llvm="$PWD/out-pthread-cancel/llvm-mingw-20261006-ucrt-ubuntu-22.04-x86_64"
cmake --fresh -S . -B out -G Ninja -DCMAKE_TOOLCHAIN_FILE=cmake/toolchain-llvm-mingw.cmake \
  -DLLVM_MINGW="$gesher_llvm" -DCMAKE_PROJECT_INCLUDE="$PWD/tools/toolchain/pthread_cancel_link.cmake"
ninja -C out
tests/build-test-apps.sh out/test-apps
```

Then the probe app, against the framework outputs of that build (the paths CI uses in
`.github/workflows/framework.yml`; use your build's framework-res, framework classes and
core module if they are elsewhere):

```
tests/apps/calendarinsert/build.sh out/app \
  --framework-res out/framework-res/framework-res.apk \
  --framework-classes out/framework/classes --core-classes out/coremod
```

Expected: `out/app/calendarinsert.apk`. Install Gesher from this build
(`out/installer/gesher-setup-*.exe`).

## 3. ART services test (real PackageManagerService and ActivityTaskManagerService)

On Windows, PowerShell, from the checkout:

```
tests/windows/run-tests.ps1 -Dir <path to out> -Shard services
```

Expected: `services: mailto/tel/sms/geo resolve and open only through a registered
Windows handler; otherwise no activity` passes, and its output includes

```
UriHandlerIntentTest: calendar Windows .ics app registered: type-only and data-only INSERT resolve and open the event file text
UriHandlerIntentTest all passed
```

(`not registered: no activity, START_INTENT_NOT_RESOLVED` instead on a machine without a
default .ics app.) Nothing opens: the test replaces the opener.

## 4. End to end with the probe app

Make sure Outlook (or Windows Calendar) is the default app for `.ics`: Settings > Apps >
Default apps > search ".ics". Then, in PowerShell (Gesher installed from step 2):

```
gesher-app install out\app\calendarinsert.apk
gesher-app launch com.gesher.calendarinsert --activity .TypeOnlyActivity
gesher-app launch com.gesher.calendarinsert --activity .DataOnlyActivity
gesher-app launch com.gesher.calendarinsert --activity .HebrewAllDayActivity
gesher-app launch com.gesher.calendarinsert --activity .ExistingEventActivity
```

(If `gesher-app launch PACKAGE` does not take `--activity` in your build, use the APK path
instead of the package name: `gesher-app launch out\app\calendarinsert.apk --activity ...`.)

Expected, for each:

- **TypeOnlyActivity** and **DataOnlyActivity**: the calendar app opens a new, unsaved
  event: title `Gesher probe: dentist, room 3`, tomorrow 09:30-10:15 Israel time, location
  `Herzl St 1, Haifa`, description on two lines `First line` / `Second line; with a
  semicolon`, repeating weekly 4 times, attendees `dana@example.com` and `noa@example.org`
  (Outlook shows it as a meeting with these attendees), shown as Busy. Close it **without
  saving**. The probe's output (and `%LOCALAPPDATA%\Gesher\logs`) has
  `calendarinsert: type-only: resolveActivity=ComponentInfo{com.gesher.urihandlers/com.gesher.urihandlers.WindowsCalendarActivity}`,
  `calendarinsert: type-only: started`, and the system log
  `startActivity: Windows calendar event opened (ics)`; the same for `data-only`.
- **HebrewAllDayActivity**: an all-day event from 7 days from today for two days (it ends
  before the third day), with the Hebrew title
  `כנס גשר: יומיים של הרצאות, סדנאות ומפגשים עם צוות הפיתוח`, the Hebrew location and the
  two-line Hebrew description with its comma, semicolon and backslash intact, shown as
  Free. **Check that no Hebrew character is garbled** (a garbled letter would point at the
  file's line folding or encoding). Close without saving.
- **ExistingEventActivity**: nothing opens; the output has
  `calendarinsert: existing-event: resolveActivity=null` and
  `calendarinsert: existing-event: ActivityNotFoundException`.

Then look at `%LOCALAPPDATA%\Gesher\calendar-events`: one `<GUID>.ics` per event opened
above. Open one in Notepad: it starts with `BEGIN:VCALENDAR`, has `DTSTART:...Z` lines in
UTC, and long lines continue on the next line after one space. Files older than a day are
removed the next time an event is added.

**No handler**: temporarily make `.ics` have no default app is not possible from Settings
in Windows 11; to see this path, run step 1's `info .ics` line on a machine (or user
account) without a calendar app, or skip it. With no default `.ics` app, each probe
activity reports `resolveActivity=null` and `ActivityNotFoundException` and nothing opens.

## 5. Chooser screenshots (for the owner's approval before any PR)

The only UI this change adds is the label `Windows calendar app` in Gesher's existing
chooser, in the same form as `Windows mail app` and the other handlers (they are not
localized; neither is this label). The chooser's own title and buttons are Gesher's.

1. English: with Windows display language English, run
   `gesher-app launch com.gesher.calendarinsert --activity .ChooserActivity`.
   Gesher's chooser opens over the probe with the title `Add to calendar` and the entry
   `Windows calendar app` (the probe turns off single-choice auto-launch, so the chooser
   shows even with one entry). Press **Win+Shift+S**, choose window snip, click the
   chooser, and save the snip from the Snipping Tool notification as
   `calendar-chooser-en.png`. Choose the entry: the calendar app opens the event as in
   step 4; close it without saving. Take a second screenshot of the opened event window
   as `calendar-event-en.png`.
2. Hebrew: Settings > Time & language > Language & region > Windows display language >
   עברית, sign out and in, start Gesher again, and repeat: `calendar-chooser-he.png`
   (check that the chooser is laid out right to left, as its other entries are) and
   `calendar-event-he.png` with `HebrewAllDayActivity`'s event instead.
3. Attach the four PNG files to the PR conversation. The owner approves the label and
   layout from these before the PR is opened.

Switch the display language back afterwards if you wish.
