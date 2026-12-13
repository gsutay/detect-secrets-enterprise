#!/usr/bin/env python3
"""Build the three developer setup packages into dist/.

  detect-secrets-setup-linux.tar.gz    install.sh, uninstall.sh, scan-repo.sh
  detect-secrets-setup-macos.tar.gz    same scripts as Linux
  detect-secrets-setup-windows.zip     install.ps1, uninstall.ps1, scan-repo.ps1
  SHA256SUMS.txt

Asset names carry no version, so https://github.com/<owner>/<repo>/releases/latest/download/<asset>
links never break; the version is in the top folder name and in VERSION inside each package.
Packages contain only files from dev-setup/ plus LICENSE and VERSION (never docs/dev/).

Builds are reproducible: fixed file order, modes, owners and timestamps (SOURCE_DATE_EPOCH, else
the last commit time), LF line endings. Building twice from one commit gives identical bytes.

Usage: python scripts/build.py [version]     version defaults to the VERSION file
"""
import gzip
import hashlib
import io
import os
import subprocess
import sys
import tarfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / 'dev-setup'
DIST = ROOT / 'dist'

COMMON = ['README.md', 'requirements.lock', 'scan.py', 'scan-settings.txt', 'skip-origins.txt',
          'hooks/dispatch.sh']
UNIX = ['install.sh', 'uninstall.sh', 'scan-repo.sh']
WINDOWS = ['install.ps1', 'uninstall.ps1', 'scan-repo.ps1']
PLATFORMS = {
    'linux': ('detect-secrets-setup-linux.tar.gz', UNIX),
    'macos': ('detect-secrets-setup-macos.tar.gz', UNIX),
    'windows': ('detect-secrets-setup-windows.zip', WINDOWS),
}
EXECUTABLE = {'install.sh', 'uninstall.sh', 'scan-repo.sh', 'hooks/dispatch.sh'}


def build_time():
    if os.environ.get('SOURCE_DATE_EPOCH'):
        return int(os.environ['SOURCE_DATE_EPOCH'])
    try:
        out = subprocess.run(['git', 'log', '-1', '--format=%ct'], cwd=ROOT, capture_output=True, text=True)
        if out.returncode == 0 and out.stdout.strip():
            return int(out.stdout.strip())
    except OSError:
        pass
    return 315619200  # 1980-01-02, the earliest time a ZIP file can store


def package_files(version, platform):
    """(archive path, bytes, mode) for every file in one package, sorted."""
    files = {}
    for name in COMMON + PLATFORMS[platform][1]:
        data = (SRC / name).read_bytes().replace(b'\r\n', b'\n')
        files[name] = (data, 0o755 if name in EXECUTABLE else 0o644)
    files['LICENSE'] = ((ROOT / 'LICENSE').read_bytes().replace(b'\r\n', b'\n'), 0o644)
    files['VERSION'] = (f'{version}\n'.encode(), 0o644)
    top = f'detect-secrets-setup-{version}-{platform}'
    return [(f'{top}/{name}', data, mode) for name, (data, mode) in sorted(files.items())]


def write_tar(path, entries, mtime):
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode='w', format=tarfile.PAX_FORMAT) as tar:
        directories = sorted({str(Path(name).parent).replace('\\', '/') for name, _, _ in entries} |
                             {name.split('/')[0] for name, _, _ in entries})
        for directory in directories:
            info = tarfile.TarInfo(directory)
            info.type, info.mode, info.mtime = tarfile.DIRTYPE, 0o755, mtime
            tar.addfile(info)
        for name, data, mode in entries:
            info = tarfile.TarInfo(name)
            info.size, info.mode, info.mtime = len(data), mode, mtime
            tar.addfile(info, io.BytesIO(data))
    with open(path, 'wb') as out, gzip.GzipFile(filename='', mode='wb', fileobj=out, mtime=0, compresslevel=9) as gz:
        gz.write(raw.getvalue())


def write_zip(path, entries, mtime):
    import time
    stamp = time.gmtime(max(mtime, 315619200))[:6]
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as archive:
        for name, data, mode in entries:
            info = zipfile.ZipInfo(name, date_time=stamp)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3  # Unix, so the modes below are kept
            info.external_attr = (0o100000 | mode) << 16
            archive.writestr(info, data)


def main(argv):
    version = argv[1] if len(argv) > 1 else (ROOT / 'VERSION').read_text(encoding='utf-8').strip()
    version = version.removeprefix('v')
    mtime = build_time()
    DIST.mkdir(exist_ok=True)
    sums = []
    for platform, (asset, _) in PLATFORMS.items():
        path = DIST / asset
        entries = package_files(version, platform)
        (write_zip if asset.endswith('.zip') else write_tar)(path, entries, mtime)
        sums.append(f'{hashlib.sha256(path.read_bytes()).hexdigest()}  {asset}')
    (DIST / 'SHA256SUMS.txt').write_bytes(('\n'.join(sums) + '\n').encode())
    print(f'Built detect-secrets setup {version} in {DIST}:')
    print('\n'.join(sums))


if __name__ == '__main__':
    main(sys.argv)
