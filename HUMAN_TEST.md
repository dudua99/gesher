# Manual check: Windows Share and Windows calendar app rows in Hebrew

Run on the Windows 11 machine with the full llvm-mingw Gesher build of branch
`ci/share-calendar-shots` installed, Windows display language or Gesher locale set to he-IL.

1. Share: in any installed app with a text share button (or `adb`-free: the share probe of
   `tests/share/HUMAN_TEST.md`), share plain text. Expected: Gesher's chooser titled
   "גשר — בחירת יישום", rows aligned to the right, the last row
   "שיתוף ב־Windows (יישומים ומכשירים של Windows)", caption buttons on the left,
   "ביטול" leftmost and "בחירה" to its right.
2. Calendar: build and install `tests/apps/calendarinsert` (`tests/apps/calendarinsert/build.sh`),
   open its `ChooserActivity`. Expected: the same chooser with the app's title
   "Add to calendar" and one row "Windows calendar app (com.gesher.urihandlers)", laid out
   right-to-left as above. Choosing it opens the event in the default `.ics` app.
3. Repeat both in en-US: everything as on upstream main (caption buttons right, "Select"
   then "Cancel" at the right).

Screenshot: Win+Shift+S, window snip of the chooser; or Alt+PrintScreen and paste into Paint.
Do not use a tool based on PrintWindow: it returns a DWM right-to-left window's client area
mirrored.
