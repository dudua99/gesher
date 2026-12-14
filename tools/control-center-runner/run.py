#!/usr/bin/env python3
"""Fork-only runner for the Control Center architecture work (not part of the PR).

For each commit in commits.txt (``<sha> <label>`` per line), on a Windows runner:

1. exports the commit into its own directory (git archive, no worktree),
2. dumps every Control Center view through that commit's production loader and
   navigation (ViewDump.ps1, Windows PowerShell 5.1) and compares the dump with the
   commit named ``baseline`` in commits.txt,
3. runs that commit's own Control Center checks one script at a time: the Control
   Center lines of ci.yml windows-host-contracts and every step of
   android-control-center-integration.yml, when the commit has them.

Each structural commit is also compared with the commit listed before it by the
PowerShell parser (AstCompare.ps1): the same function definitions and the same
top-level statements in order once the panel's modules are inlined. A label with
``+renames-style-key`` reports, but accepts, a difference there (the theme commit
renames the key of a dialog style, which the view dump covers).
A label containing ``+shots`` also renders that commit's screens to shots/*.png.
Writes results.md (also to the job summary) and dumps/<sha>.txt. Exit status is
non-zero when a structural commit's dump differs from the baseline.
"""
import hashlib
import io
import os
import re
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

import yaml

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
OUT = REPO / 'out' / 'control-center-runner'
CI_STEPS = {
    'Release updater and control panel contracts on Windows PowerShell 5.1': 'powershell',
    'Control panel startup helpers on PowerShell 7': 'pwsh',
    'Production modal dialogs on Windows PowerShell 5.1': 'powershell',
}
CI_SCRIPT = re.compile(r'^tests/windows/shell/(ControlPanel\w*|ControlCenter\w*|Android\w*|Issue32And33Contracts|'
                       r'CameraImagePickerChecks|InstallErrorChecks|UiLocalizationChecks)\.ps1$')
TIMEOUT = 900
# The parts of a commit its Control Center checks read (no symbolic links in them).
EXPORTED = ('tools', 'tests/windows', '.github', 'app/java', 'compat/windows', 'compat/locale', 'docs')


def read_commits():
    commits = []
    for line in (HERE / 'commits.txt').read_text(encoding='utf-8').splitlines():
        if line.strip() and not line.startswith('#'):
            sha, label = line.split(None, 1)
            commits.append((sha, label.strip()))
    return commits


def export(sha, target):
    """The commit's tree in target (git archive keeps it independent of the checkout)."""
    archive = subprocess.run(['git', 'archive', '--format=tar', sha, *EXPORTED], cwd=REPO, check=True,
                             capture_output=True).stdout
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        tar.extractall(target, filter='data')


def quote(text):
    return "'" + str(text).replace("'", "''") + "'"


def environment(shell):
    # Windows PowerShell 5.1 started from a PowerShell 7 step would inherit PS 7's
    # module path and miss its own cmdlets (Get-FileHash, for example).
    env = dict(os.environ)
    if shell == 'powershell':
        for key in [key for key in env if key.upper() == 'PSMODULEPATH']:
            del env[key]
    return env


def run_powershell(shell, script, cwd):
    executable = 'powershell.exe' if shell == 'powershell' else 'pwsh.exe'
    with tempfile.NamedTemporaryFile('w', suffix='.ps1', delete=False, encoding='utf-8-sig') as handle:
        # As GitHub Actions runs a PowerShell step.
        handle.write("$ErrorActionPreference = 'Stop'\n" + script +
                     "\nif ((Test-Path -LiteralPath variable:\\LASTEXITCODE)) { exit $LASTEXITCODE }\n")
        path = handle.name
    try:
        result = subprocess.run([executable, '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
                                 '-File', path], cwd=cwd, env=environment(shell), capture_output=True, text=True,
                                encoding='utf-8', errors='replace', timeout=TIMEOUT)
        return result.returncode, (result.stdout + result.stderr)
    except subprocess.TimeoutExpired:
        return 124, 'timeout'
    finally:
        os.unlink(path)


def checks_of(tree):
    """(name, shell, script) of the commit's own Control Center checks."""
    checks = []
    ci = yaml.safe_load((tree / '.github/workflows/ci.yml').read_text(encoding='utf-8'))
    for step in ci['jobs']['windows-host-contracts']['steps']:
        shell = CI_STEPS.get(step.get('name'))
        if not shell:
            continue
        for line in step['run'].splitlines():
            script = line.strip().split()[0] if line.strip() else ''
            if CI_SCRIPT.match(script):
                checks.append((f'ci.yml {shell}: {line.strip()}', shell + '-file', line.strip()))
    workflow = tree / '.github/workflows/android-control-center-integration.yml'
    if workflow.exists():
        job = yaml.safe_load(workflow.read_text(encoding='utf-8'))['jobs']['windows-ui-integration']
        for step in job['steps']:
            if 'run' not in step:
                continue
            command = step['run']
            if command.strip().startswith('python '):
                checks.append((f"integration: {step['name']}", 'python', command.strip()))
            else:
                checks.append((f"integration: {step['name']}", step.get('shell', 'powershell'), command))
    return checks


def run_check(shell, command, tree):
    if shell.endswith('-file'):
        # One ci.yml line as its own process: a thrown error or `exit N` fails it,
        # a native exit code left over from a passing script does not.
        shell = shell[:-len('-file')]
        executable = 'powershell.exe' if shell == 'powershell' else 'pwsh.exe'
        try:
            result = subprocess.run([executable, '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
                                     '-File', *command.split()], cwd=tree, env=environment(shell),
                                    capture_output=True, text=True, encoding='utf-8', errors='replace',
                                    timeout=TIMEOUT)
            return result.returncode, result.stdout + result.stderr
        except subprocess.TimeoutExpired:
            return 124, 'timeout'
    if shell == 'python':
        arguments = command.split()[1:]
        result = subprocess.run([sys.executable, *arguments], cwd=tree, capture_output=True, text=True,
                                encoding='utf-8', errors='replace', timeout=TIMEOUT)
        return result.returncode, result.stdout + result.stderr
    return run_powershell(shell, command, tree)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / 'dumps').mkdir(exist_ok=True)
    (OUT / 'logs').mkdir(exist_ok=True)
    commits = read_commits()
    shots_for = os.environ.get('SHOTS_COMMIT', '')
    baseline = next((sha for sha, label in commits if label.startswith('baseline')), None)
    report = ['# Control Center runner', '', '| Commit | Label | View dump | Checks passed | Failed checks |',
              '| --- | --- | --- | --- | --- |']
    identity = []
    differs = False
    dumps = {}
    for sha, label in commits:
        tree = OUT / 'trees' / sha[:12]
        export(sha, tree)
        dump = OUT / 'dumps' / f'{sha[:12]}.txt'
        wants_shots = '+shots' in label.split() or (shots_for and sha.startswith(shots_for))
        shots = str(OUT / 'shots') if wants_shots else ''
        command = (f"& {quote(HERE / 'ViewDump.ps1')} -PackageDirectory {quote(tree / 'tools/package')} "
                   f"-OutFile {quote(dump)} -ShotsDirectory {quote(shots)}")
        code, log = run_powershell('powershell', command, tree)
        (OUT / 'logs' / f'{sha[:12]}-dump.log').write_text(log, encoding='utf-8')
        if code == 0 and dump.exists():
            dumps[sha] = dump.read_bytes()
            lines = dumps[sha].count(b'\n')
            digest = hashlib.sha256(dumps[sha]).hexdigest()[:16]
            view = f'{lines} lines, sha256 {digest}'
        else:
            view = f'dump failed ({code})'
        passed, failed = 0, []
        for name, shell, command in checks_of(tree):
            status, output = run_check(shell, command, tree)
            safe = re.sub(r'[^A-Za-z0-9]+', '-', name)[:80]
            (OUT / 'logs' / f'{sha[:12]}-{safe}.log').write_text(output, encoding='utf-8')
            if status == 0:
                passed += 1
            else:
                failed.append(name)
                # Artifacts may be out of reach: the end of a failure goes to the job log.
                print(f'--- {sha[:8]} FAILED {name} (exit {status})', flush=True)
                print('\n'.join(output.strip().splitlines()[-25:]), flush=True)
        report.append(f"| `{sha[:8]}` | {label} | {view} | {passed} | {'<br>'.join(failed) or '-'} |")
        print(report[-1], flush=True)
    base = dumps.get(baseline)
    previous = None
    for sha, label in commits:
        if label.startswith('structural') and previous:
            # Each structural commit against the commit listed before it.
            command = (f"& {quote(HERE / 'AstCompare.ps1')} -Baseline {quote(OUT / 'trees' / previous[:12] / 'tools/package')} "
                       f"-Candidate {quote(OUT / 'trees' / sha[:12] / 'tools/package')}")
            code, log = run_powershell('powershell', command, REPO)
            identity.append(f'AST {previous[:8]} -> {sha[:8]}: ' + ' | '.join(log.strip().splitlines()[-3:]))
            if code != 0 and '+renames-style-key' not in label.split():
                differs = True
        previous = sha
    for sha, label in commits:
        if not label.startswith('structural'):
            continue
        if base is None or sha not in dumps:
            identity.append(f'VIEWS UNKNOWN {baseline[:8]} -> {sha[:8]} (a dump failed)')
            differs = True
        elif dumps[sha] == base:
            identity.append(f'VIEWS IDENTICAL {baseline[:8]} -> {sha[:8]} ({base.count(chr(10).encode())} lines, '
                            f'sha256 {hashlib.sha256(base).hexdigest()[:16]})')
        else:
            identity.append(f'VIEWS DIFFER {baseline[:8]} -> {sha[:8]}')
            differs = True
            diff = subprocess.run(['git', 'diff', '--no-index', '--unified=1', '--',
                                   str(OUT / 'dumps' / f'{baseline[:12]}.txt'), str(OUT / 'dumps' / f'{sha[:12]}.txt')],
                                  capture_output=True, text=True, encoding='utf-8', errors='replace')
            (OUT / 'logs' / f'{sha[:12]}-dump.diff').write_text(diff.stdout, encoding='utf-8')
            identity.extend(diff.stdout.splitlines()[:40])
    for sha, label in commits:
        reference = next((token[len('ref:'):] for token in label.split() if token.startswith('ref:')), None)
        if not reference:
            continue
        command = (f"& {quote(HERE / 'AstCompare.ps1')} -Baseline {quote(OUT / 'trees' / reference[:12] / 'tools/package')} "
                   f"-Candidate {quote(OUT / 'trees' / sha[:12] / 'tools/package')}")
        code, log = run_powershell('powershell', command, REPO)
        identity.append(f'AST {reference[:8]} -> {sha[:8]}: ' + ' | '.join(log.strip().splitlines()[-3:]))
        if code != 0 and '+renames-style-key' not in label.split():
            differs = True
        if reference not in dumps or sha not in dumps:
            identity.append(f'VIEWS UNKNOWN {reference[:8]} -> {sha[:8]} (a dump failed)')
            differs = True
        elif dumps[sha] == dumps[reference]:
            lines = dumps[sha].count(b'\n')
            identity.append(f'VIEWS IDENTICAL {reference[:8]} -> {sha[:8]} ({lines} lines, '
                            f'sha256 {hashlib.sha256(dumps[sha]).hexdigest()[:16]})')
        else:
            identity.append(f'VIEWS DIFFER {reference[:8]} -> {sha[:8]}')
            differs = True
            diff = subprocess.run(['git', 'diff', '--no-index', '--unified=1', '--',
                                   str(OUT / 'dumps' / f'{reference[:12]}.txt'), str(OUT / 'dumps' / f'{sha[:12]}.txt')],
                                  capture_output=True, text=True, encoding='utf-8', errors='replace')
            (OUT / 'logs' / f'{sha[:12]}-ref-dump.diff').write_text(diff.stdout, encoding='utf-8')
            identity.extend(diff.stdout.splitlines()[:40])
    report += ['', '```', *identity, '```', '']
    text = '\n'.join(report) + '\n'
    (OUT / 'results.md').write_text(text, encoding='utf-8')
    print(text)
    summary = os.environ.get('GITHUB_STEP_SUMMARY')
    if summary:
        with open(summary, 'a', encoding='utf-8') as handle:
            handle.write(text)
    return 1 if differs else 0


if __name__ == '__main__':
    sys.exit(main())
