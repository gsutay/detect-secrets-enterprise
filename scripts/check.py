#!/usr/bin/env python3
"""Offline checks: no credentials or network access required. Must pass before a pull request.

Unit tests, local Markdown links, SHA-pinned actions and safe workflow triggers, the dependency
lock (every package hash-pinned, tool pin matching requirements.in), the shared scan settings,
installer parity between Bash and PowerShell, and, when dist/ exists, the built packages.
"""
import importlib.util
import re
import subprocess
import sys
import tarfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKIP_DIRS = {'.git', 'dist', '__pycache__', '.venv', '.ruff_cache'}


def tracked_text_files():
    for path in sorted(ROOT.rglob('*')):
        rel = path.relative_to(ROOT)
        if path.is_file() and not SKIP_DIRS.intersection(rel.parts):
            yield path, rel


def check_files(errors):
    for path, rel in tracked_text_files():
        if path.suffix in ('.pem', '.key') or path.name == '.env' or path.name.startswith('.env.'):
            errors.append(f'Forbidden credential filename: {rel}')
        if path.suffix not in ('.md', '.py', '.yml', '.txt', '.sh', '.ps1', '.lock', '.in'):
            continue
        text = path.read_text(encoding='utf-8')
        if re.search(r'-----BEGIN [A-Z ]*PRIVATE KEY-----', text):
            errors.append(f'Private-key header: {rel}')
        if path.suffix == '.md':
            for target in re.findall(r'\]\(([^)\s]+)\)', text):
                if '://' in target or target.startswith(('#', 'mailto:')):
                    continue
                if not (path.parent / target.split('#')[0]).exists():
                    errors.append(f'Broken local link in {rel}: {target}')
        if path.suffix == '.yml':
            for action in re.findall(r'uses:\s*([^\s#]+)', text):
                if not re.fullmatch(r'[\w.-]+/[\w./-]+@[0-9a-f]{40}', action):
                    errors.append(f'Action not SHA-pinned in {rel}: {action}')
    for workflow in (ROOT / '.github' / 'workflows').glob('*.yml'):
        text = workflow.read_text(encoding='utf-8')
        if 'pull_request_target' in text or 'secrets: inherit' in text:
            errors.append(f'Unsafe trigger or inherited secrets in {workflow.name}')


def check_lock(errors):
    lock = (ROOT / 'dev-setup' / 'requirements.lock').read_text(encoding='utf-8')
    blocks = re.split(r'\n(?=[A-Za-z0-9])', lock.strip())
    for block in blocks:
        name = block.split('==')[0]
        if '==' not in block.splitlines()[0]:
            errors.append(f'requirements.lock: unpinned entry: {block.splitlines()[0]}')
        if '--hash=sha256:' not in block:
            errors.append(f'requirements.lock: no hash for {name}')
    requirements_in = (ROOT / 'dev-setup' / 'requirements.in').read_text(encoding='utf-8')
    wanted = re.search(r'^detect-secrets==(\S+)', requirements_in, re.M)
    locked = re.search(r'^detect-secrets==([^\s\\]+)', lock, re.M)
    if not wanted or not locked or wanted[1] != locked[1]:
        errors.append('requirements.lock: detect-secrets version differs from requirements.in; run scripts/lock.py')


def check_settings(errors):
    spec = importlib.util.spec_from_file_location('scan_engine', ROOT / 'dev-setup' / 'scan.py')
    scan = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(scan)
    try:
        scan.parse_settings(ROOT / 'dev-setup' / 'scan-settings.txt')
    except scan.UsageError as error:
        errors.append(f'scan-settings.txt: {error}')


def check_installer_parity(errors):
    sh = (ROOT / 'dev-setup' / 'install.sh').read_text(encoding='utf-8')
    ps = (ROOT / 'dev-setup' / 'install.ps1').read_text(encoding='utf-8')
    sh_hooks = re.search(r'hook_names="([^"]+)"', sh)[1].split()
    ps_hooks = re.findall(r"'([a-z-]+)'", re.search(r'\$hookNames = @\((.*?)\)', ps, re.S)[1])
    if sh_hooks != ps_hooks:
        errors.append('install.sh and install.ps1 list different git hook names')
    version = (ROOT / 'VERSION').read_text(encoding='utf-8').strip()
    if not re.fullmatch(r'\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?', version):
        errors.append(f'VERSION is not a semantic version: {version}')


def check_packages(errors):
    dist = ROOT / 'dist'
    if not (dist / 'SHA256SUMS.txt').exists():
        return 'packages not built (run scripts/build.py to include them)'
    sys.path.insert(0, str(ROOT / 'scripts'))
    import build
    for asset, platform_files in build.PLATFORMS.values():
        path = dist / asset
        if not path.exists():
            errors.append(f'Missing package {asset}')
            continue
        if asset.endswith('.zip'):
            with zipfile.ZipFile(path) as archive:
                names = {n.split('/', 1)[1]: (archive.getinfo(n).external_attr >> 16) & 0o777
                         for n in archive.namelist()}
        else:
            with tarfile.open(path) as archive:
                names = {m.name.split('/', 1)[1]: m.mode for m in archive.getmembers() if m.isfile()}
        expected = set(build.COMMON + platform_files + ['LICENSE', 'VERSION'])
        if set(names) != expected:
            errors.append(f'{asset}: unexpected contents {sorted(set(names) ^ expected)}')
        for name in expected & build.EXECUTABLE:
            if names.get(name) != 0o755:
                errors.append(f'{asset}: {name} is not executable')
        if any(name.startswith('docs/') for name in names):
            errors.append(f'{asset}: contains docs/')
    return 'packages'


def main():
    errors = []
    check_files(errors)
    check_lock(errors)
    check_settings(errors)
    check_installer_parity(errors)
    packages = check_packages(errors)
    tests = subprocess.run([sys.executable, '-m', 'unittest', 'discover', '-s', 'tests', '-p', 'test_*.py'], cwd=ROOT)
    for error in errors:
        print('FAIL:', error, file=sys.stderr)
    if errors or tests.returncode:
        return 1
    print('PASS: unit tests, Markdown links, action pins, dependency lock, shared settings, '
          f'installer parity, {packages}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
