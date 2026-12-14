# Human test: data/contactables

Needs an installed Gesher built from `fix/contacts-contactables`, and an app or test harness
that holds READ_CONTACTS.

1. Run the host contract (Windows 11, from the repo root, the same runner as
   `tests/windows/tracks/98-system-contracts.ps1`):
   `ServiceFixtureRunner ContactsProviderContractTest`
   Expected last line: `ContactsProviderContractTest all passed: N checks`.
2. With the app "Me" (com.nfo.me.android) and at least one contact with a phone and an email,
   repeat the contact lookup that failed in #662. Expected: no
   `Unknown URL content://com.android.contacts/data/contactables` in logcat.
3. Or from any app with READ_CONTACTS:
   `contentResolver.query(ContactsContract.CommonDataKinds.Contactables.CONTENT_URI, null, null, null, null)`
   returns only phone and email rows; `CONTENT_FILTER_URI` + `/<first letters of a contact name>`
   returns that contact's phone and email rows; `CONTENT_FILTER_URI` with no text returns 0 rows.
