# Continuing a task that a previous session left unfinished

A previous cloud session on this same task stopped in the middle (usage limit). Its work is
whatever it pushed; nothing else survived.

1. `git fetch origin` and check out the task's feature branch from `origin` if it exists
   (`git checkout -B <branch> origin/<branch>`); otherwise start as the task file says.
   Also read the task's notes branch (`notes/<topic>-pr`) if it exists.
2. Read `git log --stat <base>..HEAD` and the ADR/docs the branch added, to learn what is
   done. Do not redo finished commits, do not rewrite pushed history (no rebase, no force).
3. Compare with the task file's deliverables, list what is missing in your first message,
   and finish exactly that. Re-run the branch's host tests first to make sure the pushed
   state is green before adding to it.
4. If the base branch the task names moved (e.g. `feat/biometric-hello-native` got review
   fixes), merge it into the feature branch with a merge commit and re-run the tests.
5. Push early and often, as RULES.md says. End with the same final deliverables.
