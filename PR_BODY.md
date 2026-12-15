# Open "Add to calendar" requests in the Windows calendar app

Booking, health-fund, flight and event apps offer "Add to calendar" by starting
`Intent.ACTION_INSERT` for `CalendarContract.Events`. A Gesher PC has no Android calendar
app, so today that start throws `ActivityNotFoundException` (often an app crash), even when
the user has Outlook or Windows Calendar. With this change the request opens the user's
default Windows calendar app with the event filled in, and the user saves or discards it
there.

Branch: `feat/windows-calendar-insert` (commits: structural refactor, tests, implementation,
probe app, one CI fix).

## Contract

Sources: AOSP `android-16.0.0_r4` (GitHub mirrors), and for the Calendar app's extras
handling `android-9.0.0_r1`: the event editor's source is no longer in
`packages/apps/Calendar` at `android-16.0.0_r4` (only its manifest entry remains), and
`android-9.0.0_r1` is the latest tag of the mirror that still has
`src/com/android/calendar/event/`.

**The intents.** AOSP Calendar's `EditEventActivity` alias,
[AndroidManifest.xml L103-L118](https://github.com/msft-mirror-aosp/platform.packages.apps.Calendar/blob/android-16.0.0_r4/AndroidManifest.xml#L103-L118):

```xml
<activity-alias android:name="EditEventActivity"
    android:targetActivity=".event.EditEventActivity"
    android:exported="true">
    <intent-filter>
        <action android:name="android.intent.action.EDIT" />
        <action android:name="android.intent.action.INSERT" />
        <category android:name="android.intent.category.DEFAULT" />
        <data android:mimeType="vnd.android.cursor.item/event" />
    </intent-filter>
    <intent-filter>
        <action android:name="android.intent.action.EDIT" />
        <action android:name="android.intent.action.INSERT" />
        <category android:name="android.intent.category.DEFAULT" />
        <data android:mimeType="vnd.android.cursor.dir/event" />
    </intent-filter>
</activity-alias>
```

A data-only request (`setData(Events.CONTENT_URI)`) gets its type from
`ContentResolver.getType`, i.e. from the calendar provider,
[CalendarProvider2.java L1670-L1676](https://github.com/msft-mirror-aosp/platform.packages.providers.CalendarProvider/blob/android-16.0.0_r4/src/com/android/providers/calendar/CalendarProvider2.java#L1670-L1676):

```java
public String getType(Uri url) {
    int match = sUriMatcher.match(url);
    switch (match) {
        case EVENTS:
            return "vnd.android.cursor.dir/event";
        case EVENTS_ID:
            return "vnd.android.cursor.item/event";
```

(`EVENTS` is `sUriMatcher.addURI(CalendarContract.AUTHORITY, "events", EVENTS)`, L4940.)

**Which event.** Calendar edits an existing event when the data's last segment is an id,
[EditEventActivity.java L122-L133](https://github.com/msft-mirror-aosp/platform.packages.apps.Calendar/blob/android-9.0.0_r1/src/com/android/calendar/event/EditEventActivity.java#L122-L133):

```java
Uri data = intent.getData();
if (data != null) {
    try {
        eventId = Long.parseLong(data.getLastPathSegment());
    } catch (NumberFormatException e) {
        if (DEBUG) {
            Log.d(TAG, "Create new event");
        }
    }
```

**The extras.** Times and all-day, same file L136-L155:

```java
boolean allDay = intent.getBooleanExtra(EXTRA_EVENT_ALL_DAY, false);
long begin = intent.getLongExtra(EXTRA_EVENT_BEGIN_TIME, -1);
long end = intent.getLongExtra(EXTRA_EVENT_END_TIME, -1);
...
info.eventTitle = intent.getStringExtra(Events.TITLE);
```

The rest,
[CalendarEventModel.java L312-L358](https://github.com/msft-mirror-aosp/platform.packages.apps.Calendar/blob/android-9.0.0_r1/src/com/android/calendar/CalendarEventModel.java#L312-L358):

```java
String location = intent.getStringExtra(Events.EVENT_LOCATION);
String description = intent.getStringExtra(Events.DESCRIPTION);
int availability = intent.getIntExtra(Events.AVAILABILITY, -1);
int accessLevel = intent.getIntExtra(Events.ACCESS_LEVEL, -1);
String rrule = intent.getStringExtra(Events.RRULE);
String emails = intent.getStringExtra(Intent.EXTRA_EMAIL);
if (!TextUtils.isEmpty(emails)) {
    String[] emailArray = emails.split("[ ,;]");
    for (String email : emailArray) {
        if (!TextUtils.isEmpty(email) && email.contains("@")) {
            email = email.trim();
```

So every extra is read with its typed getter (a value of another type is the default, i.e.
ignored), and `EXTRA_EMAIL` is a single String; a `String[]` is ignored.

**Defaults when the times are missing**,
[EditEventFragment.java L499-L506](https://github.com/msft-mirror-aosp/platform.packages.apps.Calendar/blob/android-9.0.0_r1/src/com/android/calendar/event/EditEventFragment.java#L499-L506)
and
[EditEventHelper.java L601-L622](https://github.com/msft-mirror-aosp/platform.packages.apps.Calendar/blob/android-9.0.0_r1/src/com/android/calendar/event/EditEventHelper.java#L601-L622):

```java
if (mBegin <= 0) {
    // use a default value instead
    mBegin = mHelper.constructDefaultStartTime(System.currentTimeMillis());
}
if (mEnd < mBegin) {
    // use a default value instead
    mEnd = mHelper.constructDefaultEndTime(mBegin);
}
...
protected long constructDefaultStartTime(long now) {
    Time defaultStart = new Time();
    defaultStart.set(now);
    defaultStart.second = 0;
    defaultStart.minute = 30;
    long defaultStartMillis = defaultStart.toMillis(false);
    if (now < defaultStartMillis) {
        return defaultStartMillis;
    } else {
        return defaultStartMillis + 30 * DateUtils.MINUTE_IN_MILLIS;
    }
}
protected long constructDefaultEndTime(long startTime) {
    return startTime + DateUtils.HOUR_IN_MILLIS;
}
```

**Values**,
[CalendarContract.java L1192-L1231](https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/provider/CalendarContract.java#L1192-L1231):
`ACCESS_DEFAULT = 0` ("controlled by the server"), `ACCESS_CONFIDENTIAL = 1`,
`ACCESS_PRIVATE = 2`, `ACCESS_PUBLIC = 3`; `AVAILABILITY_BUSY = 0` ("takes up time and will
conflict"), `AVAILABILITY_FREE = 1` ("will not conflict"), `AVAILABILITY_TENTATIVE = 2`
("should be considered busy time that will conflict"). All-day events are stored at
midnight UTC (L1684-L1685: "If allDay is set to 1 eventTimezone must be "UTC" and the time
must correspond to a midnight boundary"), and Calendar saves an all-day event's end as the
next midnight with at least one day
([EditEventHelper.java L1234-L1252](https://github.com/msft-mirror-aosp/platform.packages.apps.Calendar/blob/android-9.0.0_r1/src/com/android/calendar/event/EditEventHelper.java#L1234-L1252)).

**Result.** `EditEventActivity` sets no result data; the editor is a screen the user saves or
leaves.

**Windows.** [AssocQueryStringW](https://github.com/MicrosoftDocs/sdk-api/blob/docs/sdk-api-src/content/shlwapi/nf-shlwapi-assocquerystringw.md),
`pszAssoc`: "A file name extension, such as .txt."; "If *pszOut* is NULL, the function
returns S_FALSE and *pcchOut* points to the required size". [ShellExecuteExW](https://github.com/MicrosoftDocs/sdk-api/blob/docs/sdk-api-src/content/shellapi/nf-shellapi-shellexecuteexw.md):
"COM should be initialized before ShellExecuteEx is called. ...
`CoInitializeEx(NULL, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE)`".
[SHELLEXECUTEINFOW](https://github.com/MicrosoftDocs/sdk-api/blob/docs/sdk-api-src/content/shellapi/ns-shellapi-shellexecuteinfow.md),
`SEE_MASK_NOASYNC`: "Only respected when launching files ... Wait for the async part of
the execute operation (e.g. DDE) to complete before returning."

**RFC 5545.** Section 3.1: "Lines of text SHOULD NOT be longer than 75 octets, excluding
the line break. ... a long line can be split between any two characters by inserting a CRLF
immediately followed by a single linear white-space character"; and the note on "improperly
folded lines in the middle of a UTF-8 multi-octet sequence". Section 3.3.10: "The value of
the UNTIL rule part MUST have the same value type as the "DTSTART" property ... If the
"DTSTART" property is specified as a date with UTC time ... the UNTIL rule part MUST be
specified as a date with UTC time." Section 3.3.11: `ESCAPED-CHAR = ("\\" / "\;" / "\," /
"\N" / "\n")`. Section 3.6.1: "The "DTEND" property for a "VEVENT" calendar component specifies the non-inclusive end of the event."

## Before and after, as the app observes it

| Request | Before | After, Windows has a default .ics app | After, no default .ics app |
| --- | --- | --- | --- |
| `ACTION_INSERT`, type `vnd.android.cursor.item/event` (or `.dir/event`), no data | `resolveActivity` null, `startActivity` throws `ActivityNotFoundException` | resolves to `com.gesher.urihandlers/.WindowsCalendarActivity` ("Windows calendar app"); `startActivity` returns, and the calendar app opens a new event with the extras | unchanged: null, `ActivityNotFoundException` |
| `ACTION_INSERT` of `Events.CONTENT_URI`, no type | same | same | same |
| `ACTION_EDIT` of a new event (type, or `Events.CONTENT_URI`) | same | same as INSERT (AOSP Calendar's filter has EDIT; with no event id it creates a new event) | same |
| `ACTION_EDIT`/`ACTION_INSERT` of `.../events/<id>` | same | **unchanged**: no activity (Calendar would edit event `<id>`; no PC app has it) | unchanged |
| `startActivityForResult` | `ActivityNotFoundException` | no result data, as from AOSP Calendar; `RESULT_CANCELED` only if the open fails or for a NEW_TASK start (the existing external-handler rule) | unchanged |
| `PackageManager.queryIntentActivities` / package visibility | nothing | the activity and its filter, only while the .ics association exists | nothing |

"Opened" means Windows started an app with the file. It does not mean the event was saved;
Gesher never reports that (the user may cancel in Outlook).

What reaches the calendar app: title, description, location, begin and end in UTC (or
all-day dates with the exclusive end), the app's `RRULE` when it is a valid RFC 5545 rule
for that start (otherwise dropped, never repaired or invented), attendees as
`ATTENDEE:mailto:`, `TRANSP` from availability (busy and tentative `OPAQUE`, free
`TRANSPARENT`), `CLASS` from access level (none for `ACCESS_DEFAULT`). Nothing is added: no
`ORGANIZER`, no `METHOD`, no alarm.

## Changes

- `WindowsUriHandlers`: a fifth handler, `CALENDAR` ("Windows calendar app"), with the AOSP
  Calendar filter. Handlers now name what Windows is asked about as a sealed
  `WindowsAssociation` (`UriScheme` or `FileType(".ics")`) and carry their filter; the
  constructor takes a second predicate for file types. **Resolution without a provider:**
  type-only requests match the filter as they are. For a data-only request whose data is
  exactly `content://com.android.calendar/events`, the handler matches its filter with the
  type CalendarContract defines for that URI (CalendarProvider2's `EVENTS` answer), because
  there is no provider to answer `getType`. Nothing else sees a provider or a type: the
  intent and `ContentResolver.getType` are unchanged, and no other `content://` URI is given
  a type. Requests whose data names an existing event never match.
- `CalendarEventIcs` (new): reads the request as AOSP Calendar does and writes RFC 5545
  (UTF-8 text with CRLF, 75-octet folding by whole code points, TEXT escaping, `UID`,
  `DTSTAMP`). `RecurrenceRuleSyntax` (new): the RFC 5545 RECUR grammar, value ranges, the
  frequency restrictions of section 3.3.10 and the UNTIL type rule.
- `ActivityTaskManagerService`: the unresolved-start delegation now chooses one
  `ExternalLaunch` (browser URL, handler URI or, new, calendar event); the result routing is
  unchanged. A separate structural commit (no behavior change) extracts this first.
  `canDelegateExternalUrl` requires the PackageManager resolution to the handler, as for the
  schemes. Log line: `startActivity: Windows calendar event opened (ics)`.
- `WindowsHost.hasFileTypeHandler` / `openCalendarEvent`, `DesktopFiles`: the same route as
  `openUrl`. In the protected runtime both go through the desktop bridge to the helper that
  runs as the desktop user (two new operations, `kFileTypeHandler` and
  `kOpenCalendarEvent`, after `kPcRooted`; `services_natives.cc` allows them;
  `desktop_filesystem_client.h` bound). That path carries at most 64 KiB of arguments per
  message (`desktop_filesystem_host.inc`), so an event longer than 32,000 UTF-16 units is
  not carried and the start fails as unresolved; the helper only accepts text that is one
  `BEGIN:VCALENDAR` ... `END:VCALENDAR` object.
- `compat/devsvc/url_handlers_win.cc`: `QueryFileTypeHandler` (AssocQueryStringW on the
  extension, the "open" verb's command or DelegateExecute, as for schemes).
  `compat/devsvc/calendar_event_win.cc` (new): validates the text, creates
  `%LOCALAPPDATA%\Gesher\calendar-events` of the desktop user (SHGetKnownFolderPath with the
  helper's own token; the helper has no `%TEMP%` environment), removes event files there
  older than 24 hours, writes `<GUID>.ics` (CREATE_NEW, UTF-8), and opens it with
  `ShellExecuteExW` (verb `open`, `SEE_MASK_NOASYNC`, COM STA as documented). If no app
  takes the file it is deleted at once. **File lifetime:** the calendar app reads the file
  after `ShellExecuteExW` returns, at a time Gesher cannot observe, so files stay up to a
  day and are removed on the next insert after that. The folder is in the user's own
  profile (its ACL is inherited), not shared.
- `docs/installer.md`: the "Add to calendar" entry next to the other Windows handlers.
- Tests: see Validation. Probe app `tests/apps/calendarinsert` (built in framework.yml next
  to the other test apps).

**UI.** The only user-visible text is the handler label `Windows calendar app`, in the form
of `Windows mail app`, `Windows phone app`, `Windows messaging app` and `Windows maps app`.
Those labels are plain `nonLocalizedLabel` strings, not in Gesher's UI catalog
(`compat/locale/ui_messages.h`), so this one is not localized either. It appears in Gesher's
existing chooser. Screenshots in English and Hebrew follow HUMAN_TEST.md step 5 and need
the owner's approval before the PR is opened.

**Scope question for the maintainer.** The operation the app asks for is "let the user
add this event to their calendar". AOSP performs it by showing Calendar's editor, which the
user saves or leaves. Here the user's own Windows calendar app shows the event, and the user
saves or discards it. I believe this is the PC's real equivalent and not a different
operation. The one internal adaptation is the event type used to match the filter for the
data-only form (above). I'd like confirmation that it is acceptable without a calendar
provider.

## Not covered

- There is still no calendar provider: `content://com.android.calendar/...` queries,
  inserts through `ContentResolver` and `CalendarContract.Instances` have no provider, as
  before. Apps that write events directly with `WRITE_CALENDAR` are not helped.
- Editing or viewing an existing event (`ACTION_EDIT`/`ACTION_VIEW` of `events/<id>`)
  still has no handler.
- `Events.EVENT_TIMEZONE` is not read (AOSP Calendar's intent path does not read it).
  Times are written in UTC, so a recurring event follows UTC rather than the app's zone
  across a DST change.
- Calendar's own extras `event_color`, `reminders` and `Events.CALENDAR_ID` choose
  Calendar-internal state and have no iCalendar counterpart here.

## Validation

Overlap check (`git ls-remote upstream`: 728 PR heads and all branches fetched; the
diffs of each against `upstream/main` searched for `com.android.calendar`,
`CalendarContract`, `vnd.android.cursor.*/event`, `text/calendar`, `VCALENDAR`, `.ics`,
and for changes to `WindowsUriHandlers` / `url_handlers_win`; `git log upstream/main
-150`): nothing implements this. The only PR touching those files is #796, already in
main.

**Java host contracts** (`tools/test_uri_handler_contracts.py`, JDK 21, unchanged
production classes against AOSP's android-16 Intent/IntentFilter/Uri from Robolectric
android-all; javac `-Xlint:all -Werror`), at the implementation commit:

```
app/java/com/gesher/server/WindowsUriHandlers.java SHA256 b468513a576f64894299e6270103e776f82a76097c3d3726e4eb98a854d2913e
app/java/com/gesher/server/DialRequests.java SHA256 c2f59aac3238dc876896b927a9bf8e00e6a20b8026344fea01a5e5fe0f21dac0
app/java/com/gesher/server/CalendarEventIcs.java SHA256 d8f78da2f05a3fcfe58171ed93dd5dd85c35756f2be3a8373a93ebb91bdabf62
app/java/com/gesher/server/RecurrenceRuleSyntax.java SHA256 489f8b2b172737c258806ac8c87e116206a07177d3312b00e985189df49ffb7a
uri-handler contracts: 132 checks passed
Dial requests: 82 checks passed
calendar insert contracts: 387 checks passed
```

Failing before. At the test commit (a clean export of `f381022c4`, which has the tests but
not the implementation):

```
app/java/com/gesher/server/WindowsUriHandlers.java SHA256 2db28a1911475d47088d815bcc803797fa8c13e200adce30fd29855fdcad260c
app/java/com/gesher/server/DialRequests.java SHA256 c2f59aac3238dc876896b927a9bf8e00e6a20b8026344fea01a5e5fe0f21dac0
FAIL: app/java/com/gesher/server/CalendarEventIcs.java does not exist in the working tree
```

and `--source-ref upstream/main`:

```
FAIL: app/java/com/gesher/server/CalendarEventIcs.java does not exist at upstream/main
```

The calendar contracts cover:
- resolution with and without a Windows .ics app for both forms, and for EDIT;
- that Windows is asked about `.ics` as a file type and never as a scheme;
- no resolution for `events/<id>`, VIEW, calendars/reminders/contacts/other providers'
  URIs, other types, https data, and a named other package;
- explicit components matched against the filter;
- golden files `tests/uri-handlers/calendar/*.ics` (byte-exact, CRLF kept by
  `.gitattributes`): escaping, Hebrew folding with a non-BMP character, all-day ends,
  UTC, defaults (including a UTC+5:30 zone), wrong-type extras, an invalid RRULE dropped
  and RRULE injection (`\r\n`) refused;
- 36 RRULE syntax cases.

**Other host tests** that compile these production classes, all passing:
`test_running_tasks_contracts`, `test_device_admin_requests`, `test_storage_stats_scans`,
`test_desktop_document_paths`, `test_windows_host_events`, `test_camera_image_picker`,
`test_camera_selection_and_orientation`, `test_control_center_requests`, and
`python3 -m unittest discover -s tools/ci -p 'test_*.py'` (328 tests). A javac of all of
`app/java` against android-all gives the same 383 errors (generated Binder stubs this host
does not have) before and after the change, both for the structural commit and the
feature.

**Windows host test** `tests/uri-handlers/calendar_event_windows_test.cc` (added to
`ci.yml` `windows-host-contracts` with `cl /std:c++17 /EHsc /W4 /WX`). It cross-compiles
here with the pinned llvm-mingw 20261006 (`x86_64-w64-mingw32-clang++ -Wall -Wextra
-Werror`, as C++17 and C++20): no diagnostics. The production `calendar_event_win.cc` and
`url_handlers_win.cc` also build as gnu++23 with `-fno-exceptions` (framework_runtime's
flags), and `filesystem_desktop_host.cc` passes `-fsyntax-only` with `-Wall -Wextra
-Werror`. It cannot run here (no Windows). CI: see below.

**Windows CI** (`ci.yml`, run 49573601220 on `fa18130d9`): green on windows-2022 and
windows-2025 (87 jobs succeeded, 8 skipped). In `windows-host-contracts`, the host test above
prints `calendar-event PASSED: 29 checks, 0 failures` on both images. In `test-contracts`, the
services check `mailto/tel/sms/geo resolve and open only through a registered Windows
handler`, which now expects `UriHandlerIntentTest: calendar Windows .ics app`, passes on both
images.

## Not verified

- The end-to-end probe (`tests/apps/calendarinsert`): `framework.yml` builds it, but no CI
  track runs it. HUMAN_TEST.md runs it by hand.
- `devsvc_natives.cc` and `services_natives.cc` were not compiled here (they need the AOSP
  checkout); the full CI build compiles them.
- How Outlook and the Windows Calendar app treat the file: that they open it as a new
  unsaved event, keep the Hebrew text, the attendees (Outlook may show a meeting), `TRANSP`
  and `CLASS`, and the all-day end. HUMAN_TEST.md step 4 checks this.
- That the desktop helper (medium integrity, LUA token, minimal environment) can create
  `%LOCALAPPDATA%\Gesher\calendar-events` and start the calendar app on the owner's PC in
  the protected runtime.
- The chooser's appearance and RTL layout with the new label (HUMAN_TEST.md step 5, owner
  approval pending).
