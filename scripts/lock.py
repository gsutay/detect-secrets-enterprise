#!/usr/bin/env python3
"""Regenerate dev-setup/requirements.lock from dev-setup/requirements.in.

Every published file of every locked package gets a sha256 hash, so installs fail if PyPI ever
serves different bytes. The lock is platform-independent (detect-secrets and its dependencies have
no environment markers), so it can be generated on any OS.

Usage: python scripts/lock.py
Needs: Python 3.10+ (the installers' minimum) and network access to PyPI.
Next: review the diff, run the tests (see CONTRIBUTING.md), open a pull request.
"""
import os
import subprocess
import sys
import tempfile
import venv
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SETUP = ROOT / 'dev-setup'
PIP_TOOLS = 'pip-tools==7.7.0'


def main():
    if sys.version_info < (3, 10):  # noqa: UP036 - a clear message beats a resolver error
        sys.exit('Run this with Python 3.10 or later, the installers\' minimum.')
    with tempfile.TemporaryDirectory() as work:
        env_dir = Path(work) / 'venv'
        venv.create(env_dir, with_pip=True)
        python = env_dir / ('Scripts/python.exe' if os.name == 'nt' else 'bin/python')
        subprocess.run([python, '-m', 'pip', 'install', '--quiet', '--disable-pip-version-check', PIP_TOOLS],
                       check=True)
        output = Path(work) / 'requirements.lock'
        # Relative names from dev-setup/, so the lock's "via" comments carry no local paths.
        subprocess.run([python, '-m', 'piptools', 'compile', '--quiet', '--generate-hashes', '--allow-unsafe',
                        '--strip-extras', '--no-header', '--output-file', str(output), 'requirements.in'],
                       cwd=SETUP, check=True)
        text = output.read_text(encoding='utf-8').replace('\r\n', '\n')
    (SETUP / 'requirements.lock').write_bytes(text.encode('utf-8'))
    print(f'Wrote {SETUP / "requirements.lock"}')
    print('Next: review the diff, then run the tests (CONTRIBUTING.md) before opening a pull request.')


if __name__ == '__main__':
    main()
