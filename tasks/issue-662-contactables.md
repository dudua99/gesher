# Issue #662 (item 2): ContactsProvider has no `data/contactables` (Unknown URL)

Read RULES.md first (including "Code style: modern and readable"). Branch
`fix/contacts-contactables` from `upstream/main`. Overlap check first (open PRs touching
`ContactsProvider`, recent `main` commits); stop and report if someone did it.

## The report (gesher-runtime/gesher#662, comment of 2026-11-29 on Gesher 0.3.0)
The app "Me" (com.nfo.me.android) fails its contact lookup with
`IllegalArgumentException: Unknown URL content://com.android.contacts/data/contactables`.
At upstream main `app/java/com/gesher/server/ContactsProvider.java` matches `data/phones`,
`data/callables`, `data/emails`, `data/postals` (check) and their `filter` forms, but not
`data/contactables`. The provider came in #295 (`08146b1e`); contactables were never there.

## Contract (AOSP android-16.0.0_r4, via the msft-mirror-aosp GitHub mirrors; quote file:line)
- `ContactsContract.CommonDataKinds.Contactables`: `CONTENT_URI` (`data/contactables`),
  `CONTENT_FILTER_URI` (`data/contactables/filter`, `filter/*`), `VISIBLE_CONTACTS_ONLY` param.
- `packages/providers/ContactsProvider/.../ContactsProvider2.java`: the `CONTACTABLES` and
  `CONTACTABLES_FILTER` cases (rows of mimetype Email or Phone only; projection; filter matching
  on display name, email address and phone number; sort order; `VISIBLE_CONTACTS_ONLY`; query
  parameters such as `limit`, `directory`, `deferred_snippeting` if relevant). Implement the same
  semantics on top of the existing SQLite schema; reuse how `data/phones/filter` and
  `data/callables/filter` are already implemented in Gesher (same helpers, no copy-paste).
- Permissions: the same READ_CONTACTS checks as the other `data/*` URIs.

## Bug-fix procedure (binding)
1. Regression test first, through the existing contract test for this provider
   (`tests/dex-services/gesher/services/ContactsProviderContractTest.java` and/or the
   `tools/test_*contacts*.py` host driver - find which runs it and where it is wired): query
   `data/contactables` and `data/contactables/filter/<text>` and assert AOSP's rows, projection and
   order. Commit it; it must fail on main with "Unknown URL".
2. `git log -S` on the URI table to confirm it was never there (no regression); say so.
3. The fix, then the provider's whole host suite.

## Deliverables
Branch `fix/contacts-contactables` (test commit, then fix commit); `notes/contacts-contactables-pr`
with `PR_BODY.md` (Fixes part of #662: only the contactables item; contract with AOSP links;
before/after as the app sees it; validation with real output, failing-before shown; Not verified)
and `HUMAN_TEST.md` (how the owner checks it with an installed Gesher, e.g. a tiny query from an
app). Final message: SHAs, test output before/after.
