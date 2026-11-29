# Wave 0 docs: architecture as it runs today, testing guide, ADR index (RFC gesher-runtime/gesher#713)

Read RULES.md first (including "Code style: modern and readable": for docs this means short
sentences, one idea per paragraph, every claim tied to a file). Branch `docs/architecture-current`
from `upstream/main`. Docs only: no code changes. One commit per document. Plain pushes, never force.

## 1. `docs/architecture.md` (commit `docs(architecture): ...`)
It still describes Phase 0 (one `app.exe` with in-process system services). Today an installed
Gesher runs `gesher-launch.exe` → `gesher-app.ps1`, which starts a "device": `binderd.exe`
(Binder driver), `servicemanager.exe`, a system-server process (`dalvikvm` running
`com.gesher.server.SystemServer`, about 65 services registered in `Services.java`), and one
`dalvikvm` process per app; a single-process mode also still exists (`Services.installInProcess`).
Verify every one of these statements in the code (`SystemServer.java`, `Services.java`,
`compat/binder/*`, `compat/shell/*`, the `gesher-app.ps1` source, `cmake/servicemanager*`,
`docs/installer.md`, `docs/lifecycle.md`) before writing it, and correct anything that differs.
Rewrite the diagram and the "Framework and system services" component for the real process model:
who starts whom, how an app call reaches a service (generated `IFooStub` from StubGen → `StandIn`
proxy → service → `Windows*` natives → `compat/`), and how both modes differ. Keep every part of
the current text that is still true, including the maintainers' "Desktop script responsibilities"
and "Native presentation boundaries" sections. Link the files you rely on.

## 2. `docs/testing/README.md` (commit `docs(testing): ...`)
A guide to the kinds of tests that exist and what each proves / cannot prove: Java host contracts
(`tools/test_*.py` + `*.java.in` stand-ins), built-framework contracts (`tests/dex-services`),
native host contracts (`*.cc.in` templates, sanitizers), Windows host tests (`*_windows_test.cc`
built with `cl /W4 /WX` in `ci.yml`), device tracks (`tests/windows/tracks`, shards in
`tests/windows/test-shards.json`), fixture apps (`tests/apps`), e2e with real apps (ADR 0034).
How to add each kind and where it must be wired (`ci.yml`, `tools/ci/preflight_plan.py`, the shard
manifest), what `--source-ref` negative controls are and that they must fail on old code. Base
everything on the code and existing docs (`docs/testing/*`, `tests/windows/tracks/README.md`,
driver docstrings); cite them. No new rules: describe what is.

## 3. `docs/decisions/README.md` (commit `docs(decisions): ...`)
An index: number, title, status, file - every file in `docs/decisions/`. Mark numbers used by
more than one file (0088, 0091, 0092, 0093 at `5769a4e5`; recount on current main) and add a short
note that they collide under the per-track numbering rule (`docs/handoff/track-rules.md`). Do not
renumber anything and do not change the rule: that is the maintainers' decision (it is asked in
the RFC).

## 4. `tests/windows/tracks/README.md` (commit `docs(tracks): ...`)
It says four shards (line ~6) and eight (line ~28); the manifest has a different count - use the
manifest's actual number on current main.

## Deliverables
Branch `docs/architecture-current`; branch `notes/docs-current-pr` with `PR_BODY.md` (what each
document now says, which statements you verified in which files, anything you found that
contradicts other docs). Final message: head SHAs, list of corrected statements, not verified.
