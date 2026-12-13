#!/usr/bin/env python3
"""Shared engine for the detect-secrets developer setup.

Runs inside the setup's own virtual environment (started with ``python -I``), called by:

  hooks/dispatch.sh       scan.py hook                      pre-commit: scan the staged files
  scan-repo.sh/.ps1       scan.py repo PATH [options]       report on every tracked file
  install.sh/.ps1         scan.py check-settings            validate the shared settings
  maintainers             scan.py summary BASELINE          counts by type and file

The shared settings (scan-settings.txt) and the origins to skip (skip-origins.txt) are read from
this file's directory, so every machine applies the same configuration. Secret values are never
printed: reports show type, file and line only.

Standard library only, apart from detect_secrets itself, which is imported only when a scan runs.
"""
import argparse
import collections
import fnmatch
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
SETTINGS_FILE = HERE / 'scan-settings.txt'
SKIP_FILE = HERE / 'skip-origins.txt'

# Options scan-settings.txt may set. Each maps to the detect-secrets option of the same name and is
# accepted by both `detect-secrets scan` and `detect-secrets-hook`. Nothing that changes output,
# baselines or network behavior belongs here.
ALLOWED_OPTIONS = {'exclude-lines', 'exclude-files', 'exclude-secrets', 'disable-filter', 'disable-plugin'}
REGEX_OPTIONS = {'exclude-lines', 'exclude-files', 'exclude-secrets'}
BASELINE_UPDATED = 3  # detect-secrets-hook's exit status when it only refreshed the baseline

HOOK_HELP = """
detect-secrets: commit stopped. The scan above lists each possible secret by type, file and line.
  - A real secret: remove it from the file, revoke or rotate the credential, then commit again.
    Removing it isn't enough on its own: assume anything that reached a commit has been seen.
  - Not a secret: add it to the repository's baseline and mark it as a false positive:
      detect-secrets scan --baseline .secrets.baseline    (first time: detect-secrets scan > .secrets.baseline)
      detect-secrets audit .secrets.baseline
      git add .secrets.baseline
    or, for one line such as a test fixture, end the line with a "pragma: allowlist secret" comment.
"""


class UsageError(Exception):
    """A problem the user must fix; reported without a traceback (exit status 2)."""


# ---------------------------------------------------------------------------------------------
# Configuration files
# ---------------------------------------------------------------------------------------------

def config_lines(path):
    """Non-empty, non-comment lines of a configuration file, with their line numbers."""
    if not path.exists():
        return []
    lines = []
    for number, raw in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
        line = raw.strip()
        if line and not line.startswith('#'):
            lines.append((number, line))
    return lines


def parse_settings(path=SETTINGS_FILE):
    """Return the detect-secrets arguments in scan-settings.txt, or raise UsageError."""
    args = []
    for number, line in config_lines(path):
        option, _, value = line.partition(' ')
        value = value.strip()
        where = f'{path.name} line {number}'
        if option not in ALLOWED_OPTIONS:
            raise UsageError(f'{where}: unknown option "{option}". Allowed: {", ".join(sorted(ALLOWED_OPTIONS))}.')
        if not value:
            raise UsageError(f'{where}: "{option}" needs a value.')
        if option in REGEX_OPTIONS:
            try:
                re.compile(value)
            except re.error as error:
                raise UsageError(f'{where}: invalid regular expression ({error}).') from None
        args += [f'--{option}', value]
    return args


def normalize_origin(url):
    """host/path form of a git remote URL, lowercase: https, ssh and scp-style all match alike."""
    url = url.strip().lower()
    url = re.sub(r'^[a-z][a-z0-9+.-]*://', '', url)   # scheme
    url = re.sub(r'^[^@/]*@', '', url)                 # user@
    url = re.sub(r'^([^/:]+):(?!\d+/)', r'\1/', url)    # scp-style host:path (not host:port)
    url = re.sub(r'^([^/:]+):\d+/', r'\1/', url)        # drop a port
    return re.sub(r'\.git/?$', '', url).rstrip('/')


def skip_patterns(path=SKIP_FILE):
    return [line.lower() for _, line in config_lines(path)]


def skipped_origin(origin, patterns):
    """The pattern in skip-origins.txt that matches this remote URL, or None."""
    if not origin:
        return None
    normalized = normalize_origin(origin)
    for pattern in patterns:
        if fnmatch.fnmatchcase(normalized, pattern) or fnmatch.fnmatchcase(normalized + '/', pattern):
            return pattern
    return None


# ---------------------------------------------------------------------------------------------
# Git
# ---------------------------------------------------------------------------------------------

def git(*args, cwd=None):
    result = subprocess.run(['git', *args], cwd=cwd, capture_output=True)
    if result.returncode != 0:
        return None
    return result.stdout.decode('utf-8', errors='replace')


def origin_url(top):
    return (git('config', '--get', 'remote.origin.url', cwd=top) or '').strip()


# ---------------------------------------------------------------------------------------------
# Reports: never include secret values or their hashes
# ---------------------------------------------------------------------------------------------

def findings(baseline):
    """Flatten a detect-secrets baseline into (file, line, type, verified) tuples, sorted."""
    rows = []
    for filename, results in baseline.get('results', {}).items():
        for result in results:
            rows.append((filename.replace('\\', '/'), int(result.get('line_number', 0)),
                         result.get('type', 'Unknown'), bool(result.get('is_verified'))))
    return sorted(rows)


def render_report(rows, as_json=False):
    if as_json:
        return json.dumps({
            'findings': [{'file': f, 'line': n, 'type': t, 'verified_live': v} for f, n, t, v in rows],
            'total': len(rows),
            'by_type': dict(collections.Counter(t for _, _, t, _ in rows).most_common()),
        }, indent=2)
    if not rows:
        return 'No possible secrets found.'
    width = max(len(t) for _, _, t, _ in rows)
    lines = [f'{len(rows)} possible secret(s), listed by type, file and line (values are never shown):', '']
    for filename, number, kind, verified in rows:
        live = '  [VERIFIED LIVE: revoke it now]' if verified else ''
        lines.append(f'  {kind:<{width}}  {filename}:{number}{live}')
    lines += ['', 'By type:']
    for kind, count in collections.Counter(t for _, _, t, _ in rows).most_common():
        lines.append(f'  {count:>6}  {kind}')
    return '\n'.join(lines)


def render_summary(rows, top=15):
    """Measurement view for scan tuning: counts by type and the files with the most findings."""
    lines = [f'Findings: {len(rows)}', '', 'By type:']
    for kind, count in collections.Counter(t for _, _, t, _ in rows).most_common():
        lines.append(f'  {count:>6}  {kind}')
    lines += ['', f'Top {top} files:']
    for filename, count in collections.Counter(f for f, _, _, _ in rows).most_common(top):
        lines.append(f'  {count:>6}  {filename}')
    return '\n'.join(lines)


# ---------------------------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------------------------

def cmd_hook(_args):
    """pre-commit: scan staged files against the repository's baseline with the shared settings."""
    top = (git('rev-parse', '--show-toplevel') or '').strip()
    if not top:
        print('detect-secrets: not inside a git working tree; nothing scanned.', file=sys.stderr)
        return 1
    os.chdir(top)
    if skipped_origin(origin_url(top), skip_patterns()):
        return 0
    staged = git('diff', '--cached', '--name-only', '--diff-filter=ACMR', '-z')
    if staged is None:
        print('detect-secrets: could not list the staged files.', file=sys.stderr)
        return 1
    files = [name for name in staged.split('\0') if name]
    if not files:
        return 0
    argv = parse_settings()
    if Path('.secrets.baseline').is_file():
        argv += ['--baseline', '.secrets.baseline']
    from detect_secrets.pre_commit_hook import main as hook_main
    status = hook_main(argv + files)
    sys.stdout.flush()
    if status == BASELINE_UPDATED:
        print('detect-secrets: commit stopped only because .secrets.baseline was refreshed (line numbers moved).\n'
              '  Review it with "git diff .secrets.baseline", add it, and commit again.', file=sys.stderr)
    elif status != 0:
        print(HOOK_HELP, file=sys.stderr)
    return status


def cmd_repo(args):
    """Scan every file git tracks in one clone and report findings. Changes nothing in the clone."""
    path = Path(args.path)
    top = (git('rev-parse', '--show-toplevel', cwd=path) or '').strip() if path.is_dir() else ''
    if not top:
        raise UsageError(f'{args.path} is not inside a git clone.')
    top = Path(top).resolve()
    origin = origin_url(top)
    pattern = skipped_origin(origin, skip_patterns())
    if pattern:
        raise UsageError(f'{origin} matches "{pattern}" in skip-origins.txt, so it is out of scope. Nothing scanned.')
    save_to = None
    if args.save_baseline:
        save_to = Path(args.save_baseline).resolve()
        if not save_to.parent.is_dir():
            raise UsageError(f"the folder for {args.save_baseline} doesn't exist.")
        if save_to == top or top in save_to.parents:
            raise UsageError(f'save the baseline outside the repository, not in {top}.')

    head = (git('rev-parse', '--short', 'HEAD', cwd=top) or 'no commits').strip()
    print(f'Scanning {top} (files tracked by git, at {head})...', file=sys.stderr)
    if (top / '.secrets.baseline').is_file():
        print('Note: the repository has a .secrets.baseline; this scan ignores its audits and lists every finding.',
              file=sys.stderr)
    scan_args = ['scan', *parse_settings()]
    if args.no_verify:
        scan_args.append('--no-verify')

    fd, result_path = tempfile.mkstemp(prefix='detect-secrets-', suffix='.json')
    try:
        os.chmod(result_path, 0o600)
        with os.fdopen(fd, 'wb') as out:
            scan = subprocess.run([sys.executable, '-I', '-m', 'detect_secrets', *scan_args], cwd=top, stdout=out)
        if scan.returncode != 0:
            raise UsageError(f'the scan failed (exit status {scan.returncode}).')
        baseline = json.loads(Path(result_path).read_text(encoding='utf-8'))
        rows = findings(baseline)
        print(render_report(rows, as_json=args.json))
        if save_to:
            save_to.write_bytes(Path(result_path).read_bytes())
            os.chmod(save_to, 0o600)
            print(f'Saved the scan result to {save_to}', file=sys.stderr)
    finally:
        os.unlink(result_path)
    return 1 if rows else 0


def cmd_check_settings(_args):
    args = parse_settings()
    patterns = skip_patterns()
    filters = [value for option, value in zip(args[::2], args[1::2], strict=True) if option == '--disable-filter']
    for name in filters:
        module, _, function = name.rpartition('.')
        try:
            imported = __import__(module, fromlist=[function])
        except ImportError:
            imported = None
        if not callable(getattr(imported, function, None)):
            raise UsageError(f'{SETTINGS_FILE.name}: disable-filter "{name}" is not a detect-secrets filter.')
    print(f'Shared settings OK: {len(args) // 2} option(s) in {SETTINGS_FILE.name}, '
          f'{len(patterns)} pattern(s) in {SKIP_FILE.name}.')
    return 0


def cmd_summary(args):
    baseline = json.loads(Path(args.baseline).read_text(encoding='utf-8'))
    print(render_summary(findings(baseline), top=args.top))
    return 0


def main(argv=None):
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, 'reconfigure'):
            stream.reconfigure(errors='replace')
    parser = argparse.ArgumentParser(prog='scan.py', description=__doc__.split('\n\n')[0])
    sub = parser.add_subparsers(dest='command', required=True)
    sub.add_parser('hook', help='pre-commit: scan staged files')
    repo = sub.add_parser('repo', help='report on every file git tracks in one clone')
    repo.add_argument('path')
    repo.add_argument('--no-verify', action='store_true',
                      help="don't check found credentials against the services that issued them")
    repo.add_argument('--json', action='store_true', help='print the report as JSON')
    repo.add_argument('--save-baseline', metavar='FILE',
                      help='keep the scan result (hashes, types, files, lines) outside the repository')
    sub.add_parser('check-settings', help='validate scan-settings.txt and skip-origins.txt')
    summary = sub.add_parser('summary', help='counts by type and top files of a baseline (scan tuning)')
    summary.add_argument('baseline')
    summary.add_argument('--top', type=int, default=15)
    args = parser.parse_args(argv)
    commands = {'hook': cmd_hook, 'repo': cmd_repo, 'check-settings': cmd_check_settings, 'summary': cmd_summary}
    try:
        return commands[args.command](args)
    except UsageError as error:
        print(f'Error: {error}', file=sys.stderr)
        return 2


if __name__ == '__main__':
    sys.exit(main())
