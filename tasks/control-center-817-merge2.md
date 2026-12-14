# #817: follow #781's new head and current main (round 2)

Read RULES.md, tasks/control-center-781.md and tasks/control-center-817-merge.md first: this repeats
the last task with newer inputs. Never push to shishko's repo; never post; never view images.

shishko updated #781: `shishko/feat/android-control-center-default-upstream` is now `f383af85`
("Merge current main and adapt Android Control Center to Gesher 0.4.0 protected profiles"), and `main`
moved again (installer/diagnostics/public-shell changes, `git log 9783e4d..upstream/main -- tools/package
tests/windows/shell`). #817 (`arch/control-center-781`, head `a64b2368`) now conflicts.

1. Merge `shishko/feat/android-control-center-default-upstream` (his new head) into
   `arch/control-center-781`, then `upstream/main` (two merge commits, no rebase, plain push). His
   new changes and main's are to the monolithic files: port each into the module/page that owns that
   code now, `main`'s and his text unchanged. If his update already does something our step-1 fixes
   or the #644 App Info isolation row did, keep one copy and say which.
2. Same proof method as MERGE_NOTE.md of `notes/control-center-781-pr`: reference = the same merges
   applied to the pre-restructuring branch `ref/control-center-781-main` (extend it); view dumps and
   AST must match the merged head except the known `DialogPrimaryButton` rename; all Control Center
   checks of the merged `ci.yml` and his workflow, `tools/test_control_center_ui.py`, i18n checks,
   preflight test.
3. Re-render screenshots into `control-center-781-shots` (replace).
4. Rewrite `MERGE_NOTE.md` for both merges (it is posted as the #817 comment) and refresh PR_BODY.md.
   If #781 changed so much that stacking is no longer sensible, stop after step 1's analysis and say
   why instead.

Final message: merge SHAs, ports, proof lines, test results.
