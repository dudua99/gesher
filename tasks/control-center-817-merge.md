# #817: merge current main into the Control Center architecture branch (RFC #713)

Read RULES.md and tasks/control-center-781.md first: this continues that task.
PR gesher-runtime/gesher#817 is open from `arch/control-center-781` (stacked on shishko's #781).
`main` moved: #644 and others changed `tools/package/gesher-control-panel.ps1`,
`tools/package/gesher-panel-dashboard.xaml` and `tests/windows/shell/ControlPanelVirtualizationChecks.ps1`
(`git log 05af1782..upstream/main -- tools/package tests/windows/shell`). Never push to shishko's
repo; never post anywhere; never open or view image files.

1. `git fetch upstream main` and merge it into `arch/control-center-781` (merge commit, no rebase,
   plain push). Our branch split `gesher-control-panel.ps1` into a composition script plus
   `gesher-panel-<module>.ps1` modules and the dashboard into `gesher-panel-page-*.xaml`: every change
   `main` made to the old monolithic files must land in the module or page that now owns that code,
   with the same behavior. List each upstream change and where it went in the merge commit message.
2. Re-run the proofs on the merge result against a reference that includes main's changes: build the
   reference by merging upstream/main into `914a1bb7` (step-1 final, before the restructuring) on a
   throwaway branch, then compare its view dump and inlined-modules AST with the merged head, the
   same way PR_BODY.md of `notes/control-center-781-pr` describes (fork Windows runner). Plus every
   Control Center check of the merged `ci.yml`, shishko's workflow checks,
   `tools/test_control_center_ui.py`, `tools/i18n/generate.py --check`, `tools/i18n/check.py --check`,
   `tools/ci/test_preflight_plan.py`.
3. Re-render the screenshots into the draft release `control-center-781-shots` (replace the assets).
4. Update `notes/control-center-781-pr`: a short `MERGE_NOTE.md` with the merge SHA, where each
   upstream change went, the proof lines and test counts (this text is posted as a PR comment by the
   owner's session), and refresh PR_BODY.md's validation section.

Final message: merge SHA, each upstream change and its new home, proof results, runs used.
