# detect-secrets-enterprise

**Roll out secret scanning across a GitHub Enterprise with the open-source
[detect-secrets](https://github.com/Yelp/detect-secrets): a hash-locked, one-command developer setup
for Linux, macOS and Windows, plus the playbook to go from zero to enforced without stopping every
merge in the company.**

[![CI](https://github.com/gsutay/detect-secrets-enterprise/actions/workflows/ci.yml/badge.svg)](https://github.com/gsutay/detect-secrets-enterprise/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/gsutay/detect-secrets-enterprise?sort=semver)](https://github.com/gsutay/detect-secrets-enterprise/releases)
[![License: MIT](https://img.shields.io/github/license/gsutay/detect-secrets-enterprise)](LICENSE)
![Linux | macOS | Windows](https://img.shields.io/badge/platform-Linux%20%7C%20macOS%20%7C%20Windows-lightgrey)
[![Downloads](https://img.shields.io/github/downloads/gsutay/detect-secrets-enterprise/total)](https://github.com/gsutay/detect-secrets-enterprise/releases)
[![Stars](https://img.shields.io/github/stars/gsutay/detect-secrets-enterprise?style=social)](https://github.com/gsutay/detect-secrets-enterprise/stargazers)
[![Forks](https://img.shields.io/github/forks/gsutay/detect-secrets-enterprise?style=social)](https://github.com/gsutay/detect-secrets-enterprise/network/members)
[![clones](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/gsutay/repo-stats/main/badges/detect-secrets-enterprise-clones.json)](https://github.com/gsutay/repo-stats)
[![views](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/gsutay/repo-stats/main/badges/detect-secrets-enterprise-views.json)](https://github.com/gsutay/repo-stats)

> **Where it comes from:** I started this as the secret-scanning program for a large GitHub
> Enterprise Cloud (GHEC) enterprise, with 18 cross-functional teams lined up for scan onboarding.
> The developer setup and the rollout playbook were built there; the organization-wide enforcement
> pieces were designed but not yet built when I published this. This public version uses upstream
> detect-secrets, with every company-specific detail removed.

## The problem

A policy that says "scan every build for secrets" sounds simple. Rolling it out across hundreds of
repositories is not:

- **Developer machines differ.** A global `pip install` fails on Fedora and Homebrew Python, the
  Python that ships with macOS is too old, Windows has none, and application-control policies block
  unsigned executables.
- **Raw scans are mostly noise.** On a public multi-language sample, detect-secrets 0.13.1 (the
  base of many vendor forks) reports **2,953 findings, 99% of them dependency checksums**; 1.5.0
  with its lock-file filter off, 2,109. Enforce that and every pull request in the company stops.
- **The default fix leaves a blind spot.** detect-secrets avoids that noise by skipping lock files
  entirely, so a registry token embedded in a `package-lock.json` URL is never reported.
- **GHEC has no pre-receive hooks.** Enforcement has to happen at merge time, phased in, with a
  pause switch, and announced before it affects anyone.

## What's here

| Part | What it does | Status |
|---|---|---|
| **Developer setup package** ([dev-setup/](dev-setup/)) | One command installs detect-secrets in an isolated, hash-locked environment and a global pre-commit hook that keeps every existing hook working. `scan-repo` reports on a whole clone. | **Released.** Tested end to end on Linux, macOS and Windows |
| **Shared scan settings** ([scan-settings.txt](dev-setup/scan-settings.txt)) | Scan lock files, skip only checksum lines: same 19 findings as the default on the sample, without the blind spot | **Released** |
| **Enterprise playbook** ([docs/](docs/)) | Requirements, design, phased rollout, pause/resume runbook, announcement templates, scan-tuning method and measurements | **Written.** Adapt to your enterprise |
| **Organization-wide enforcement** | Required pull request scan through organization rulesets, enforcement switch script, baseline bootstrap app | **Designed** in [docs/design.md](docs/design.md); not built yet ([roadmap](docs/dev/STATUS.md#roadmap)) |

## Highlights

- **Found and closed a detection gap, with numbers.** detect-secrets' default lock-file filter
  skips whole files. The shared settings turn it off and skip only the checksum lines instead:
  **2,109 → 19 findings** on the sample, identical to the default, while credentials inside lock
  files are still caught. An end-to-end test proves both. Method and data:
  [docs/scan-tuning.md](docs/scan-tuning.md).
- **Supply chain locked down.** The tool and every dependency are pinned with sha256 hashes and
  installed as binary wheels only, so no build tool or unpinned code runs during installation.
  Release packages are byte-for-byte reproducible and carry signed build provenance attestations.
- **Never shows a secret.** The hook and reports list type, file and line only. Upstream's own
  `audit --report` prints secret values, so `scan-repo` uses its own report instead.
- **Safe to install on any laptop.** Dry run first; install is atomic and rolls back on failure.
  One global hook chains to each repository's own hooks and to any global hooks folder already in
  place, and uninstall puts everything back.
- **Works under Windows application control.** Smart App Control and WDAC/AppLocker policies block
  pip's unsigned `.exe` launchers. The Windows setup runs everything through the virtual
  environment's PSF-signed `python.exe` instead. This turned up in native testing.
- **One engine, three platforms.** Hook and scan logic live in one standard-library Python file
  ([scan.py](dev-setup/scan.py)) with offline unit tests. The Bash and PowerShell scripts only
  install and launch it.

## How the developer hook works

```mermaid
flowchart LR
  C[git commit] --> D["global hooks folder<br/>(core.hooksPath)<br/>dispatch.sh"]
  D -->|pre-commit| S["scan.py hook<br/>(venv python -I)"]
  S --> K{origin in<br/>skip-origins.txt?}
  K -->|yes| R
  K -->|no| H["detect-secrets-hook<br/>staged files<br/>+ shared settings<br/>+ repo .secrets.baseline"]
  H -->|finding| X["commit stopped:<br/>type, file, line<br/>and what to do"]
  H -->|clean| R["repository's own hook<br/>(.git/hooks or previous<br/>global folder)"]
  R --> OK[commit proceeds]
```

## Quick start

**Engineers:** download the package for your OS from the
[latest release](https://github.com/gsutay/detect-secrets-enterprise/releases/latest), unpack it,
and follow [the package guide](dev-setup/README.md):

| OS | Download | Install |
|---|---|---|
| Linux | [detect-secrets-setup-linux.tar.gz](https://github.com/gsutay/detect-secrets-enterprise/releases/latest/download/detect-secrets-setup-linux.tar.gz) | `./install.sh --dry-run && ./install.sh` |
| macOS | [detect-secrets-setup-macos.tar.gz](https://github.com/gsutay/detect-secrets-enterprise/releases/latest/download/detect-secrets-setup-macos.tar.gz) | `./install.sh --dry-run && ./install.sh` |
| Windows | [detect-secrets-setup-windows.zip](https://github.com/gsutay/detect-secrets-enterprise/releases/latest/download/detect-secrets-setup-windows.zip) | `powershell -ExecutionPolicy Bypass -File .\install.ps1` |

Verify a download: `gh attestation verify detect-secrets-setup-linux.tar.gz --repo gsutay/detect-secrets-enterprise`.

**Security and platform teams:** [QUICK_START.md](QUICK_START.md) takes you from fork to your own
release in about an hour: set your shared settings and skip list, measure noise on your own
repositories, publish your packages, and plan the rollout.

## What's in this repository

| Path | What it is |
|---|---|
| [QUICK_START.md](QUICK_START.md) | For security and platform teams: adapt, measure, release, roll out |
| [dev-setup/](dev-setup/) | Package sources: installers, `scan.py` engine, global hook, shared settings, hash-locked requirements |
| [scripts/build.py](scripts/build.py) | Builds the three packages reproducibly into `dist/` |
| [scripts/lock.py](scripts/lock.py) | Regenerates the hash-locked requirements |
| [scripts/check.py](scripts/check.py) | Offline checks: unit tests, links, action pins, lock, settings, package contents |
| [tests/](tests/) | Engine unit tests; end-to-end installer tests for Bash and PowerShell |
| [docs/requirements.md](docs/requirements.md) | Requirements template: goals, scope, constraints |
| [docs/design.md](docs/design.md) | Design on GHEC: PR scan, rulesets as the enforcement switch, two-level allowlist |
| [docs/rollout-plan.md](docs/rollout-plan.md) | Phases, engineer impact, and how to undo each one |
| [docs/scan-tuning.md](docs/scan-tuning.md) | Measuring and reducing noise before enforcement |
| [docs/runbooks/enforcement-toggle.md](docs/runbooks/enforcement-toggle.md) | Pause or resume enforcement |
| [docs/communications/announcements.md](docs/communications/announcements.md) | Engineer announcement templates, one per phase |
| [docs/using-with-ai.md](docs/using-with-ai.md) | How to adapt this repository with an AI coding agent |
| [AGENTS.md](AGENTS.md) | Instructions for AI coding agents (also read via [CLAUDE.md](CLAUDE.md)) |

## Built with AI, documented for AI

I built this with an AI coding agent as a pair programmer, and wrote the docs so your agent can pick
it up just as quickly. [AGENTS.md](AGENTS.md) gives any agent the commands, conventions and
invariants it must not break. [docs/dev/STATUS.md](docs/dev/STATUS.md) records decisions and
gotchas. [llms.txt](llms.txt) is an index of every document. Ready-made prompts, such as "adapt the
rollout plan to our organizations" or "measure noise on our repositories", are in
[docs/using-with-ai.md](docs/using-with-ai.md).

## Usage

Stars, forks and release downloads are shown live in the badges above. Clone and view traffic
(which GitHub keeps for only 14 days) is archived daily in **[gsutay/repo-stats](https://github.com/gsutay/repo-stats)**.

## Related projects

- **[github-app-ci-auth](https://github.com/gsutay/github-app-ci-auth)**: replace PATs in CI with
  per-team, read-only GitHub Apps. The planned baseline bootstrap here uses its write-app pattern.
- **[gh-cli-oauth-setup](https://github.com/gsutay/gh-cli-oauth-setup)**: move developers from PATs
  to expiring GitHub CLI OAuth on Linux, macOS and Windows.

## Contributing, security and license

- Contributions are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md) and [CHANGELOG.md](CHANGELOG.md).
- Found a vulnerability? Please report it privately: [SECURITY.md](SECURITY.md).
- detect-secrets is © Yelp, Inc., Apache 2.0; this project installs it from PyPI and doesn't
  redistribute it.
- [MIT License](LICENSE) © Gene Sutay
