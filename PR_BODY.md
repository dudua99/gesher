fix(contacts): serve data/contactables and its filter

Fixes the contactables item of #662 (only that item).

## Contract

`ContactsContract.CommonDataKinds.Contactables` (`CONTENT_URI` = `data/contactables`,
`CONTENT_FILTER_URI` = `data/contactables/filter`, `VISIBLE_CONTACTS_ONLY`):
https://github.com/msft-mirror-aosp/platform.frameworks.base/blob/android-16.0.0_r4/core/java/android/provider/ContactsContract.java#L8409

`ContactsProvider2` `CONTACTABLES` / `CONTACTABLES_FILTER` (URI registration at L1329-1332, query at L7524-7620):
https://github.com/msft-mirror-aosp/platform.packages.providers.ContactsProvider/blob/android-16.0.0_r4/src/com/android/providers/contacts/ContactsProvider2.java#L7524

- Rows are Data rows with mimetype Email or Phone only.
- `data/contactables/filter` with no text returns no rows.
- With a filter, every email and phone row of each contact is returned whose
  email `data1` starts with the text, whose normalized phone number starts with the
  normalized text, or whose name matches.
- `visible_contacts_only=true` restricts to contacts in the default directory.
- The same READ_CONTACTS / AppOps admission as the other `data/*` URIs applies (unchanged generic path).
- AOSP's `getType` has no case for these URIs either, so none is added.

## Before / after as the app observes it

Before: `query(content://com.android.contacts/data/contactables)` throws
`IllegalArgumentException: Unknown URL ...` (app "Me", com.nfo.me.android, #662).
After: the query returns the rows above.

History: `git log -S"contactables"` over `app/java` and `tests` on upstream/main finds
no commit, so the URI was never present (not a regression); the provider arrived in #295.

## Changes

- `ContactsProvider`: URI matcher entries and one query case that uses the existing `view_data`
  and projection map; `restrictToContactables` implements the filter.
- The display-name match already used by `data/callables/filter` is extracted into
  `displayNameMatch` and shared (no behavior change for callables).
- `ContactsProviderContractTest.testContactablesRoutes` (test commit first).

## Validation

- Compile check: `ContactsProvider.java` and the changed test file produce no javac errors
  against Robolectric android-all 16 (the only errors in the changed test file are one
  pre-existing line, `ParsedUsesPermissionImpl`, which differs in Gesher's patched framework).
- The contract test runs in the DVM runner on Windows (`tests/windows/tracks/98-system-contracts.ps1`);
  it could not be run in this environment, so the failing-before and passing-after runs are not shown here.

## Not verified

- Neither the new test nor the existing ContactsProvider host suite was executed (needs the Windows DVM runner).
- Failing-before on main ("Unknown URL") is expected from the URI matcher, not observed.
- Known differences from AOSP: the text is matched literally (`%` and `_` are escaped, as in
  `data/callables/filter`; AOSP passes them to LIKE); names match by prefix of the display name,
  or of a name, nickname or organization word, since Gesher has no FTS index; the phone prefix is compared
  in Java against the normalized stored numbers (AOSP uses the phone_lookup table).
- `visible_contacts_only` is covered only for contacts in the default directory.
- `deferred_snippeting` and the address-book index extras are not applied (Gesher does not apply them
  to other data URIs).
- Overlap: no branch or recent commit on upstream touches contactables; open PR diffs were not inspected.
