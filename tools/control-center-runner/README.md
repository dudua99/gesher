# Control Center runner (fork only, not for upstream)

`run.py` exports each commit of `commits.txt`, dumps every Control Center view
through that commit's production loader and navigation (`ViewDump.ps1`) and runs
that commit's own Control Center checks one script at a time. Structural commits
must give a dump byte-identical to the `baseline` commit. A `+shots` label also
renders that commit's screens; the workflow publishes them as the draft release
`control-center-781-shots`.

Run: push this branch, or Actions > "Control Center checks (fork runner, #781)" >
Run workflow (optionally with a commit prefix to render).
