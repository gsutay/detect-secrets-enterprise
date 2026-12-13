# Changelog

All notable changes to this project. Versions follow [semantic versioning](https://semver.org/).

## Unreleased

## 0.1.0 - 2026-12-12

First public release of the developer setup package and the rollout playbook.

### Developer setup package

- **Upstream detect-secrets 1.5.0** from PyPI, hash-locked with all dependencies and installed as
  binary wheels only. Replaces the vendor fork installed from git source in the internal version.
- **Shared scan settings** (`scan-settings.txt`): scan dependency lock files, which detect-secrets
  otherwise skips entirely, and skip only their checksum lines. Same findings as the default on the
  measured sample, without missing credentials inside lock files.
- **Skipped origins** (`skip-origins.txt`): a configurable list of organizations the hook never
  scans, replacing names hard-coded in the internal version.
- **One engine** (`scan.py`) for the hook, `scan-repo`, settings validation and measurement
  summaries, shared by Linux, macOS and Windows.
- **`scan-repo` reports never include secret values** (upstream `audit --report` does); `--json`
  output added.
- **Windows:** runs through the virtual environment's signed `python.exe` instead of pip's unsigned
  launchers, which Smart App Control and WDAC/AppLocker block. New `-NoPathChange` option.
- **Python 3.10+** (was 3.11+). Intel Macs supported (the fork's `cryptography` dependency had
  dropped them). Debian and Ubuntu: the installer detects a missing `python3-venv`.
- Clear message when the hook only refreshed `.secrets.baseline` line numbers.
- Reproducible packages with fixed asset names, `SHA256SUMS.txt` and build provenance attestations.

### Tests and CI

- Offline unit tests for the engine and the shipped settings (both directions of every line rule).
- End-to-end installer tests for Bash and PowerShell in a sandbox, run in CI from the built packages
  on Ubuntu, macOS and Windows; also passed natively on Windows 11.
- Lint (ruff, shellcheck, actionlint, PSScriptAnalyzer), reproducible-build check, and a scan of this
  repository with its own settings.

### Playbook

- Requirements, design, rollout plan, runbook and announcements generalized as templates.
- Scan tuning rewritten with reproducible measurements on a public repository, including
  detect-secrets 0.13.1 for comparison with older forks.
