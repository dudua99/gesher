# Ground rules for every Gesher cloud task (binding)

**Repository.** This checkout is the fork `dudua99/gesher` of `gesher-runtime/gesher`. Gesher runs
Android apps on Windows as native processes: AOSP ART + framework.jar ported; Android system
services re-implemented in Java under `app/java/com/gesher/server` (registered in `Services.java`
via `StandIn` + the StubGen list in `app/build.sh`); natives in `compat/` (C++, llvm-mingw).
`git remote add upstream https://github.com/gesher-runtime/gesher && git fetch upstream main`.

**Read first.** `AGENTS.md`, `CONTRIBUTING.md`, and the bridge recipe `docs/bridges/README.md`
(+ `docs/bridges/catalog.md`, `tools/new_bridge.py`) on fork branch `feat/bridge-kit`
(`git fetch origin feat/bridge-kit && git show FETCH_HEAD:docs/bridges/README.md`).

**Overlap check before writing code.** `git ls-remote upstream` (branches and `refs/pull/*/head`),
`git log upstream/main -150 --oneline`. Maintainers palmoni5 and yom-chadash are very active. If
someone already implements the same thing, stop that part and report what exists.

**Policy (merge blockers if violated).** Preserve Android-visible contracts. Never fabricate
success, capabilities or user consent; never bypass an app's requirement. When Windows lacks
something, return the Android-defined unavailable/unsupported result. Only real Windows results.
No production fakes: test backends live only in test harnesses.

**Sources.** AOSP `android-16.0.0_r4`; android.googlesource.com is blocked here, use GitHub mirrors
(`msft-mirror-aosp/platform.frameworks.base`, `platform.libcore`, `platform.packages.*`, tag
`android-16.0.0_r4`) and Robolectric `android-all` 16 on Maven Central for bytecode. Windows:
`MicrosoftDocs/sdk-api`, `MicrosoftDocs/winrt-api`, `MicrosoftDocs/win32`, `microsoft/win32metadata`
on GitHub. Quote the lines you rely on. Do not rely on memory.

**Tests, three layers.**
1. Java host contracts: `tools/test_<x>_contracts.py` compiling the unchanged production classes
   against boundary stand-ins on JDK 21 (`/opt/jdk21` or system). Failing before, passing after
   (`--source-ref` negative control where it applies). Wire into `.github/workflows/ci.yml` next to
   sibling host contracts.
2. Windows host test without UI: a small C++ program driving the production native code, built in
   `ci.yml` `windows-host-contracts` with `cl /nologo /std:c++17 /EHsc /W4 /WX`. It must also
   cross-compile with the pinned llvm-mingw. You cannot run Windows binaries here.
3. Manual probe + `HUMAN_TEST.md`: exact build/run commands and expected output. A human runs it on
   a Windows 11 Pro machine (build 26300) that has: Windows Hello with PIN, a fingerprint reader
   (1 WinBio unit), a face camera (1 unit), `KeyCredentialManager.IsSupportedAsync` = true,
   WebAuthn API version 9 with a user-verifying platform authenticator, Hebrew voice "Microsoft
   Asaf", six printers (default "Microsoft Print to PDF"), MSVC 2022, and a full llvm-mingw Gesher
   build in WSL.

**UI.** Any user-visible UI you add (dialogs, prompts) must reuse Gesher's existing dialog style,
contain no emojis or decorative glyphs, be RTL-correct in Hebrew, and is reviewed by the project
owner from screenshots before any PR. Say in `HUMAN_TEST.md` how to screenshot it.

**Code style: modern and readable (owner's rule, 29.11).** Readability is a goal of every change,
not a side effect: small functions with one job, names that say what a thing is, comments that say
why (not what), no dead code, no clever one-liners. Use the idioms the toolchain already uses:
Java 17 (`record`, `sealed`, switch expressions, pattern `instanceof`, `var` where the type is
obvious; app/build.sh compiles `-source 17 -target 17`) and C++20 for production natives
(CMakeLists.txt). Anything a Windows host test builds with MSVC must also compile as
`cl /std:c++17 /W4 /WX` (ci.yml), and llvm-mingw with `-Werror` - build both before pushing when
you touch such code. Structural work follows the architecture RFC gesher-runtime/gesher#713: no
behavior change in structural commits; a bug found on the way is a separate test-then-fix pair.

**Git.** `git config user.name dudua99 && git config user.email 99@9900.co.il`. NO
`Co-Authored-By`, NO AI/Claude attribution anywhere (commits, comments, docs). Upstream commit
style (`feat(area): ...`, `fix(area): ...`, `test(area): ...`); the test commit comes before the
implementation. PUSH EARLY and often to `origin` (work that is not pushed is lost). Never push
`main`, never force-push. `gh` does not work here: do not open PRs and do not post comments.

**Deliverables at the end.** The feature branch, plus a branch `notes/<topic>-pr` containing only
`PR_BODY.md` (English, CONTRIBUTING "Preparing a contribution" format: contract with AOSP links,
before/after as the app observes it, changes, validation with real output, and an explicit
"Not verified" list) and `HUMAN_TEST.md`. Your final message summarizes: branches + head SHAs,
decisions, test output, overlap findings, what is not verified.
