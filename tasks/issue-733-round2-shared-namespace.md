# #733 round 2: one shared abstract namespace per Gesher environment (maintainer's design)

Read RULES.md first. This continues PR gesher-runtime/gesher#862 (branch `feat/posix-abstract-unix`
on the fork; the PR's head is the fork branch). Do NOT open a new PR and do not force-push: new
commits on the same branch update #862.

## Where it stands (2026-12-15 17:30 UTC)
- Branch head `2d8e46a7f` = our 8 commits + maintainer palmoni5's commit
  "Fix frozen abstract socket identity and public endpoint names" (frozen launch identity, public
  abstract name on accepted sockets, no stale `abstract_peer` after a refused connect). Keep it.
- Review on #862 (palmoni5, CHANGES_REQUESTED, 15:40-15:52 UTC). Read the whole review and both
  comments: `gh pr view 862 -R gesher-runtime/gesher --comments` (if gh cannot read upstream here,
  `curl -s https://api.github.com/repos/gesher-runtime/gesher/issues/862/comments` and
  `.../pulls/862/reviews`). The decision, quoted:
  > "The maintainer has now decided: keep one shared abstract namespace per Gesher environment,
  > as on Android, with authorization and isolation enforced when connecting. A separate namespace
  > per app is not the approved behavior; applications competing for the same name must observe
  > the same binding."
  The redesign it asks for, quoted:
  > 1. Keep the logical name registry in the trusted per-environment broker, using authenticated
  > launch identity (and trusted SDK/policy data where the Android access rules require it). Bind
  > collisions must remain global; denied connects must remain denied rather than silently
  > selecting a different namespace.
  > 2. Release a name through the broker's existing last-external-capability collection/retirement
  > machinery, including transferred/in-flight descriptors and process death.
  > 3. For the protected runtime, extend the existing local relay/listener transport.
  > `ManagedUnixAvailable()` currently excludes protected endpoints, so the unprotected managed
  > pathname path alone is insufficient. Avoid raw guest-supplied native paths and optional 8.3 names.
  > 4. Return canonical public names and authenticated peer credentials after
  > accept/fork/exec/SCM_RIGHTS. Verify collisions between two protected apps, allowed
  > same-identity connections, denied connections, last-reference release, binary names and
  > listener readiness on real Windows.
  Also: "retain the QA-noted concurrent publication windows for connect/accept in that redesign",
  and "The existing protected `LocalPair`, authenticated peer registry and unprotected
  managed-listener collector provide useful infrastructure".

## Resume note (19:15 UTC)
The first session (17:27) read the code and AOSP sepolicy, then stopped at 17:31 on a usage limit;
it pushed nothing. Start over from the branch head. The full review and both comments are in
`tasks/issue-733-review.md` on cloud-notes: read that instead of the upstream API, which this
environment cannot reach (`add_repo` refuses a second repository named gesher; do not retry it).

## The work
1. Before code: read the broker (binderd) socket/listener code, `ManagedBind`, `BoundNameSnapshot`,
   the last-external-capability collection/retirement code, the protected `LocalPair` relay, the
   authenticated peer registry, and `ManagedUnixAvailable()`. Write `notes/abstract-unix-pr:DESIGN.md`
   (English, short): the registry's state, who may bind/connect (quote the Android rule you follow:
   AOSP `android-16.0.0_r4` sources for abstract sockets across apps, SELinux `connectto` for
   untrusted_app, and what the maintainer's "authorization when connecting" means here), lifetime,
   protected transport, and what is removed from the per-app design (the TEMP/hash files, 8.3 paths).
   Push it FIRST, before code, so the owner can read it.
2. Implement in small commits, test commit before each behavior change, structural commits
   separate (RFC #713). Remove the per-application file mechanism rather than keeping both.
3. Tests: extend the existing host fixtures (named receive, socket control) and the Windows host
   test; add real-Windows coverage in the CI tracks for the four cases in point 4 where the CI
   runners can run them (two protected apps if the track can host them; otherwise say exactly
   why not and put it in HUMAN_TEST.md). MSVC `/W4 /WX` and llvm-mingw `-Werror`.
4. CI: dispatch `ci.yml` on the branch, and keep a test-only branch `ci/abstract-unix-r2-test-only`
   (new tests without the redesign) to show them failing. Known flakes you may rerun once: DNS
   10013 in the network track, WebView2 AuthenticationException, the microg-gms suite on one image.
5. Update `notes/abstract-unix-pr:PR_BODY.md` to describe the final design (the PR body on #862 is
   updated by the owner's session from it). Do not comment on GitHub.

If the design turns out to need a decision the review does not settle (for example which
identities may connect to which names), stop after DESIGN.md, state the question in it with the
options and their AOSP basis, and end. Never end your turn while a run you started is running.
