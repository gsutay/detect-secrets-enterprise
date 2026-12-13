# Development status

Current state, decisions and gotchas for whoever works on this repository next, person or AI
agent. Read before starting; update before stopping. History lives in Git and the
[CHANGELOG](../../CHANGELOG.md); keep this file current, not chronological.

## Current state

- **v0.1.0 is the first public release** of the developer setup package.
- **Validation:**
  - Windows 11: the end-to-end test (27 checks: install, hook, shared settings, skip-origins,
    scan-repo, uninstall, hook chaining) passes natively, on a machine with an application-control
    policy that blocks unsigned executables, and in CI.
  - Linux and macOS: the end-to-end test passes in CI (Ubuntu 24.04, macOS 15), from the built
    release package. An earlier version of the Linux installer was also tested by hand on Fedora:
    install, a commit stopped by the hook, audit, marking a false positive.
- **Noise measured** on a public sample; shared settings close the lock-file blind spot with the
  same finding count as the default ([scan-tuning.md](../scan-tuning.md)).
- **Organization-wide enforcement** (pull request scan workflow, ruleset toggle script, baseline
  bootstrap) is designed in [design.md](../design.md), not built.

## Decisions

- **Upstream detect-secrets from PyPI,** pinned and hash-locked. An earlier internal version used a
  vendor fork installed from git source; the public version uses upstream so anyone can adopt it,
  and so installation needs no build step. A policy-mandated build can replace the pin
  ([design.md](../design.md), "Tool supply and updates").
- **Python 3.10 minimum:** current `requests`, `urllib3`, `idna` and `PyYAML` require it. Intel
  Macs are supported: every locked package publishes Intel macOS wheels (the earlier fork's
  `cryptography` dependency didn't).
- **One Python engine (`scan.py`), thin shell launchers,** so Windows, macOS and Linux run identical
  hook and report logic, and that logic has offline unit tests.
- **Shared settings in the package** rather than per-repository config: every machine (and later
  CI) applies the same rules, and repositories without a baseline get them too.
- **Scan lock files; skip only checksum lines.** Measured equal noise to the default's whole-file
  skip, without the blind spot.
- **Own report instead of `audit --report`,** which prints secret values.
- **Windows runs through `python.exe -I -m`,** never pip's `.exe` launchers: native testing showed
  application control blocking them.
- **Global chained hook** (`core.hooksPath` plus a pass-through under every hook name), so engineers
  set nothing up per repository and existing hooks keep working.
- **Only new findings block** (scan-tuning P1); existing low-confidence findings become an audit
  backlog (P2). Measurement showed the first draft would block nearly every pull request.
- **Git history is never purged;** fixed means revoked and removed from current code.
- **Rulesets at organization level,** their enforcement state is the pause switch.
- **Reproducible packages with fixed asset names** so `releases/latest/download/...` links never
  break; provenance attested by the release workflow.

## Roadmap

1. **Pull request scan workflow** (required by organization rulesets): installs from the same lock,
   applies the shared settings, fails only on new findings, comments without values.
2. **Enforcement toggle script** wrapping the [runbook](../runbooks/enforcement-toggle.md), dry run
   by default.
3. **Baseline bootstrap** as a GitHub App (write-app pattern from
   [github-app-ci-auth](https://github.com/gsutay/github-app-ci-auth)).
4. **Read-only inventory script:** counts by type, tier and file category across an organization.
5. **Scheduled relock workflow:** relock, run end-to-end tests on three OSes, open a pull request.
6. **Confidence tiers** (P4) in `scan.py` reports.

## Gotchas

- With a global `core.hooksPath`, git ignores `.git/hooks`. That's why the installer adds a
  pass-through for every hook name. Keep the list complete and identical in both installers.
- detect-secrets 1.x skips 12 lock file names entirely (`is_lock_file` filter). The shared settings
  disable it on purpose; don't "simplify" that away.
- When a repository has a baseline and the hook refreshes its line numbers, the hook rewrites the
  baseline with the current settings, including the shared settings.
- `detect-secrets scan` without a path scans only files git tracks; in a folder that isn't a clone it
  finds nothing. `scan-repo` refuses non-clones for that reason.
- Debian and Ubuntu Python lacks `ensurepip` without `python3-venv`; `import venv` alone succeeds,
  so the installer checks `ensurepip` too.
- Windows PowerShell 5.1 turns redirected stderr from native commands into terminating errors under
  `$ErrorActionPreference = 'Stop'`; the PowerShell test uses `Continue` and checks explicitly.
- `GIT_CONFIG_GLOBAL` (git 2.32+) sandboxes global config on Windows; on Linux and macOS a temporary
  `HOME` does the same.
- Upstream's hook message suggests asking in `#security`; `scan.py` adds its own guidance after it.
- Files in this repository that contain deliberate fake credentials build them at run time or carry
  `pragma: allowlist secret`, because CI scans this repository with its own settings.
