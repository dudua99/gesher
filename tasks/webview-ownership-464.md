# WebView: keep newer document ownership across overlapping loads (blocker on #464)

The maintainer (palmoni5) requested changes on #464 (`fix/synthetic-gms-truthful`, head
`8cb608fe`) for a WebView defect he reproduced on that branch. He is active on that branch:
**do not push to `fix/synthetic-gms-truthful`.** Work on a new branch
`fix/webview-navigation-ownership` created from `origin/fix/synthetic-gms-truthful`, so he can
merge it if he wants. Regression test commit(s) first, then the fix, plain push, never force.

## The review, verbatim
## Changes required — WebView navigation retirement can discard a newer document

Reviewed `8cb608fe5dd9c7aeacd212fa8a7bed7cd4a63c82`. The native Host and ApiNavigations logic implicated below is byte-identical to the previously investigated `fadf40a` source. The current main merge resolves the package/URI-handler conflict, but does not close this functional blocker.

### Independently observed ordering on both Windows runners

The actual-Host [interruption diagnostic](https://github.com/gesher-runtime/gesher/actions/runs/45670042045), source `4ade9ae7445dbea45713f8d6dfb1f1a79a0c7cdc`, completed on [Windows 2022](https://github.com/gesher-runtime/gesher/actions/runs/45670042045/job/139402796176) and [Windows 2025](https://github.com/gesher-runtime/gesher/actions/runs/45670042045/job/139402797405). I independently retrieved both raw logs and matched their saved hashes.

The observed sequence was:

1. Navigate501 submits the older document.
2. Native Stop returns S_OK.
3. Navigate502 submits the newer document.
4. The **older** NavigationStarting arrives afterward, capturing handed502/API1.
5. Its completion reports status9 with handed502.
6. The newer NavigationStarting then arrives as handed502/API0.

The same-URL control also produced the old API1 → new API0 ordering. Therefore a successful Stop return is not evidence that older start/completion callbacks have drained.

### Current Java consequence

[`EVENT_PAGE_FINISHED`](https://github.com/gesher-runtime/gesher/blob/8cb608fe5dd9c7aeacd212fa8a7bed7cd4a63c82/app/java/com/gesher/app/webview/GesherWebViewProvider.java#L2027-L2031) retires through the captured handed number for every status except14. [`ApiNavigations.ended()`](https://github.com/gesher-runtime/gesher/blob/8cb608fe5dd9c7aeacd212fa8a7bed7cd4a63c82/app/java/com/gesher/app/webview/ApiNavigations.java#L105-L112) consequently removes the still-pending newer entry. Its subsequent start can be classified as page-originated and [clear the newer PendingData](https://github.com/gesher-runtime/gesher/blob/8cb608fe5dd9c7aeacd212fa8a7bed7cd4a63c82/app/java/com/gesher/app/webview/GesherWebViewProvider.java#L1994-L2016).

This invalidates the assumption that every load handed over before an older start has already started or can never start once that older navigation finishes. It is consistent with the retained Notes document404 failure; the diagnostic's native response callback deliberately returns200, so its successful run must **not** be described as an actual Java/ART Notes repair.

### Acceptance needed

A correction must preserve newer document ownership across overlapping loads, including equal URLs, Stop and Back, without reclassifying later page/history navigations as old API work. A broad queue is not yet accepted: the separate actual [history diagnostic](https://github.com/gesher-runtime/gesher/actions/runs/45663918166) observed same-document fragment/history transitions with no NavigationStarting or NavigationCompleted callbacks on either Windows version.

The approved media-fixture updates are separate compatibility work. Neither their publication nor green generic CI closes this reproduced attribution defect. Keep this PR unmerged until the ownership correction and actual Notes/ART regression are demonstrated.

## What to do
1. Overlap check (RULES.md), especially open PRs and recent `main` commits touching
   `app/java/com/gesher/app/webview/**` and `compat/webview/**` (Lev-Good and palmoni5 work
   there). Read the diagnostic runs he links (`gh run view <id> --log` on
   gesher-runtime/gesher; if logs are not reachable, use his description above).
2. Reproduce the observed ordering in a host test that drives the real `ApiNavigations` and
   `GesherWebViewProvider` event handling (follow `tools/test_webview_owned_*.py` and
   `tests/webview/*`): older submit, Stop S_OK, newer submit, the OLDER NavigationStarting
   arriving after the newer submit, its completion with status 9, then the newer start.
   Also the same-URL control, Stop and Back, and same-document fragment/history transitions
   that produce no NavigationStarting/NavigationCompleted (his history diagnostic). The test
   must fail on `8cb608fe` the way he describes (the newer PendingData is cleared / the newer
   load is reclassified as page-originated).
3. Fix the attribution so a late callback of an older navigation can never retire or
   reclassify a newer one: identify navigations by the id WebView2 assigns
   (`NavigationId` from NavigationStarting / NavigationCompleted) bound to the handed
   number at start, rather than inferring from the captured handed number at completion.
   He does not accept a broad queue. Keep later page and history navigations classified as
   page work.
4. Whole webview host suites, plus the branch's other suites you touched. If an ART
   reproduction of the "Notes document404" failure exists in the repo (search tests/,
   issues and his diagnostics for "Notes"), add or run it; otherwise give exact HUMAN_TEST
   steps.

Deliverables: branch `fix/webview-navigation-ownership`; notes branch
`notes/webview-ownership-pr` with `REPLY_464.md` (short: what the test reproduces, what
changed, SHAs, counts before/after, not verified) and `HUMAN_TEST.md`.
