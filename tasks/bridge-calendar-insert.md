# New bridge: "Add to calendar" (ACTION_INSERT of a calendar event) through the Windows calendar app

Read RULES.md first (including "Code style: modern and readable" and "UI"). Branch
`feat/windows-calendar-insert` from `upstream/main`. Overlap check first (open PRs and recent
`main` commits touching `WindowsUriHandlers`, `CalendarContract`, `com.android.calendar`, `.ics`);
stop and report if someone did it.

## Why
Booking, health-fund, flight and event apps offer "Add to calendar" by starting
`Intent.ACTION_INSERT` for `CalendarContract.Events`. A Gesher PC has no Android calendar app, so
today that is `ActivityNotFoundException` (often an app crash) even when the user has Outlook or
Windows Calendar. This bridge opens the user's Windows calendar app with the event filled in.

## The pattern to follow (read it first)
`app/java/com/gesher/server/WindowsUriHandlers.java`: the Windows handlers of `mailto:`, `tel:`,
`sms:` and `geo:` appear as activities of one host package, `com.gesher.urihandlers`; an activity
exists only while Windows has a handler registered (`AssocQueryStringW`, current user's default,
`compat/devsvc/url_handlers_win.cc`); without one, `resolveActivity` is null and `startActivity`
throws `ActivityNotFoundException`; `ActivityTaskManagerService` hands the payload to Windows
(`WindowsHost.openUrl`, `ShellExecuteExW`). Add a calendar handler in the same design, without
copy-paste. Find how the protected runtime routes `openUrl` to the desktop user's identity
(the desktop bridge) and use the same path for opening the file; check what that path allows.

## Contract (quote sources: AOSP `android-16.0.0_r4` mirrors, and the AOSP Calendar app manifest)
- The intents apps send: `ACTION_INSERT` (and `ACTION_EDIT` where AOSP's Calendar app filters it)
  with data `CalendarContract.Events.CONTENT_URI` (`content://com.android.calendar/events`) and/or
  type `vnd.android.cursor.dir/event` / `vnd.android.cursor.item/event`. Quote the AOSP Calendar
  app's `EditEventActivity` filters and match them.
- Resolution subtlety, check it in Gesher's resolver: with data `content://com.android.calendar/...`
  and no explicit type, Android resolves the type through the provider's `getType`; Gesher has no
  calendar provider. Do not add a fake provider. Make both common app forms resolve truthfully:
  type-only intents (`setType("vnd.android.cursor.item/event")`, no data) and data-only intents
  (`setData(Events.CONTENT_URI)`, no type). Explain how in the PR.
- Extras: `CalendarContract.EXTRA_EVENT_BEGIN_TIME`, `EXTRA_EVENT_END_TIME`,
  `EXTRA_EVENT_ALL_DAY`, `Events.TITLE`, `Events.DESCRIPTION`, `Events.EVENT_LOCATION`,
  `Events.RRULE`, `Events.AVAILABILITY`, `Events.ACCESS_LEVEL`, `Intent.EXTRA_EMAIL` (attendees,
  comma-separated string or array; check what Calendar accepts). Values of the wrong type are
  ignored as Calendar ignores them; missing begin time follows Calendar's default (quote it).

## Windows side
- Write an RFC 5545 file (`VCALENDAR`/`VEVENT`): UTF-8 with CRLF, lines folded at 75 octets
  without splitting a UTF-8 sequence, TEXT escaping (`\\`, `;`, `,`, newline), `UID`, `DTSTAMP`,
  `DTSTART`/`DTEND` in UTC, all-day as `VALUE=DATE` with the exclusive next-day end, `RRULE`
  passed through only when it parses as an RFC 5545 recurrence (otherwise dropped, never
  invented), `LOCATION`, `DESCRIPTION`, `ATTENDEE;mailto:`, `TRANSP` from availability, `CLASS`
  from access level. Hebrew text must survive (test it).
- The handler exists only when Windows has a default app for `.ics` for the current user
  (`AssocQueryStringW` on the file extension, not as a protocol). Open the file with
  `ShellExecuteExW` (verb "open"). No handler: `ActivityNotFoundException`.
- The file lives where the desktop user's handler can read it and nowhere shared; the handler
  reads it asynchronously, so define when it is deleted (for example, files older than a day are
  removed on the next insert and on startup) and say so.
- The app's result: AOSP's Calendar does not return data for these intents; do not claim the
  event was saved (the user may cancel in Outlook).

## UI
The handler's label (siblings use "Windows mail app" etc.) can appear in a chooser: use the same
form ("Windows calendar app") and localize it exactly as the siblings are localized (check the
catalog). `HUMAN_TEST.md` says how to make it appear in a chooser and screenshot it in English and
Hebrew; the owner approves before any PR. No other UI.

## Tests (test first)
- Java host contracts next to the existing `WindowsUriHandlers` tests (find them in `tools/` and
  `ci.yml`): resolution with and without a Windows handler for both intent forms, the extras-to-ICS
  mapping with golden files (escaping, folding with Hebrew, all-day, UTC conversion, invalid
  RRULE dropped, attendees), `ActivityNotFoundException` without a handler, and that unrelated
  `content://` intents do not resolve to it. Commit them first; they must fail on main.
- Windows host test for the `.ics` association query (no assumption that the CI runner has a
  handler: it must return a clean "none" or a real path). MSVC `/std:c++17 /W4 /WX` + llvm-mingw.

## Windows CI
After pushing, try `gh workflow run ci.yml -R dudua99/gesher --ref feat/windows-calendar-insert`
and watch with `gh run list/view`; if `gh` refuses, say so and the owner's session will dispatch
it. Never end your turn while a run you started is still running.

## Deliverables
Branch `feat/windows-calendar-insert` (test commit, then implementation); `notes/calendar-insert-pr`
with `PR_BODY.md` (contract with links; before/after as the app observes it; what is not covered:
no calendar provider, `content://com.android.calendar` queries still have no provider; validation
with real output, failing-before shown; Not verified) and `HUMAN_TEST.md` (the owner's PC has
Outlook/Windows Calendar: a tiny APK or `gesher-app` probe that sends the intent, expected Windows
behavior, and the chooser screenshot steps). Final message: SHAs, decisions, test output.
