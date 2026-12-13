# Design

How the requirements in [requirements.md](requirements.md) are met on GitHub Enterprise Cloud
(GHEC). Items marked **Verify** are assumptions about GitHub behavior to confirm in a sandbox
organization before rollout (see [rollout-plan.md](rollout-plan.md), Phase 0). Example names:
`acme` (an organization), `acme-sandbox` (the test organization), `acme-archive` (out of scope).

## Overview

| Component | What it does | Where it lives | Status |
|---|---|---|---|
| Developer setup package | Installs detect-secrets and a global pre-commit hook on Linux, macOS and Windows | [dev-setup/](../dev-setup/), released as packages | **Built** |
| Shared scan settings | One set of exclusions and filters for every machine and CI | [scan-settings.txt](../dev-setup/scan-settings.txt) | **Built** (developer side) |
| Scan workflow | Runs detect-secrets on every pull request; fails the check and comments on findings | A central repository, required by an organization ruleset | Designed |
| Scan ruleset (per organization) | Requires the scan workflow to pass before merge. Its enforcement state is the on/off switch | Each in-scope organization | Designed |
| Pull request ruleset (per organization) | Requires a pull request to change the default branch, so the scan can't be skipped by pushing directly | Each in-scope organization | Designed |
| Security allowlist protection | Lets only the security team change the security allowlist file | Each in-scope organization (push ruleset) | Designed |
| Baseline bootstrap | Opens a pull request in each repository that adds `.secrets.baseline` | Script, run as a GitHub App | Designed |
| Tool update job | Watches detect-secrets releases and opens a pull request that moves the pin | Scheduled workflow | Designed |
| Scheduled scan and dashboard | Full scans; results summarized for the security team | Follow-up phase | Designed |

## From "scan every build" to GHEC

| Usual guidance | On GHEC |
|---|---|
| Developer pre-commit hook | Developer setup package (opt-in tooling; can't be enforced on laptops) |
| Pipeline scan after clone, fails the build | Required scan workflow on every pull request |
| Pre-receive hooks (common on GitHub Enterprise Server) | Not available on GHEC. Replaced by required pull requests on default branches, plus the merge-time scan |

**Pushes to the default branch.** Requiring pull requests for the default branch means every change
to it goes through the scan. Pushes by ruleset bypass actors are the exception; the scheduled scan
(follow-up phase) catches those.

## Scan workflow

- Runs on `pull_request` events, on **GitHub-hosted** Ubuntu runners: a fresh virtual machine per
  job, patched by GitHub, isolated from internal networks and from self-hosted runner fleets. A scan
  takes about a minute; minutes on private and internal repositories are billed to the
  organization, and public repositories are free.
- Installs detect-secrets from the same hash-locked [requirements.lock](../dev-setup/requirements.lock)
  as developer machines, and applies the same [shared settings](../dev-setup/scan-settings.txt).
- Scans the files the pull request changes against the repository's `.secrets.baseline`, then
  applies the security allowlist (below).
- **Fails** when the pull request adds a finding that is unaudited, audited as real, or verified
  live, or touches a security-tracked finding not cleared by the security team. Existing findings
  elsewhere don't block (see [scan-tuning.md](scan-tuning.md), P1).
- **Reports** through the check result, the job summary, and one pull request comment (updated, not
  repeated) listing secret type, file and line. Never the secret value.
- **Permissions:** `contents: read`, `pull-requests: write` (for the comment). No secrets needed.
- **Repositories without a baseline** (before their bootstrap pull request merges): every new
  finding counts as unaudited.
- **Verify:** an organization ruleset can require a workflow stored in a repository of another
  organization. If not, each organization gets a small copy or a caller workflow, maintained
  centrally.
- Every action is pinned to a full commit SHA.

## Public repositories

What differs from private and internal repositories:

- **Pull requests from forks by outside contributors** run with a read-only token and no secrets. The
  scan still runs and fails the check, but it can't post a comment; the finding is shown in the check
  result and job summary instead. First-time outside contributors' workflows wait for a
  maintainer's approval (organization Actions setting); the scan then runs.
- **Baseline files are public.** `.secrets.baseline` holds only hashes, types, file names and line
  numbers, but it points at where findings are. For pre-existing findings tracked as real, revoke
  the credential before the baseline pull request is opened in a public repository.
- **Security allowlist protection.** **Verify:** push rulesets that restrict file paths may not apply
  to public repositories. If not, public repositories keep their security allowlist in a private
  central repository instead, read by the scan through a read-only GitHub App.
- **Forks of upstream projects** carry upstream test fixtures, which tend to produce many false
  positives; their baseline pull requests carry more findings to audit.

## Enforcement switch

Rulesets have three enforcement states, and the scan ruleset's state is the switch:

| State | Effect | Use |
|---|---|---|
| Disabled | Scan not required | Paused |
| Evaluate | Scan runs and results are recorded in rule insights; merges aren't blocked | Evaluation phase |
| Active | A failed scan blocks the merge | Enforced |

- One mechanism serves both the phased rollout (Evaluate, then Active) and the security lead's
  pause and resume (Active ⇄ Disabled).
- A script changes the state for one or all in-scope organizations. It defaults to a dry run and
  prints what it would change; `--apply` makes the change. Undo is the same command with the
  previous state. Procedure: [runbooks/enforcement-toggle.md](runbooks/enforcement-toggle.md).
- **Who can switch it:** organization owners, plus security leads through a custom organization role
  limited to managing rulesets. **Verify:** the custom role permission set.
- **Verify:** in Evaluate mode, a required workflow actually runs and its result is recorded.
- Rulesets are kept at the **organization** level, not the enterprise level: it's simple to leave out
  organizations that are out of scope, and each organization can be switched on its own.
- **Bypass list:** empty by default for the scan ruleset. The emergency bypass is the Disabled state,
  which is recorded in the organization audit log.

## Allowlisting: two levels

detect-secrets baselines contain a SHA-1 hash of each finding, its type, file and line, and an
`is_secret` audit flag. No secret values.

**Engineer level: `.secrets.baseline`.** Engineers audit findings with `detect-secrets audit` and
commit the result, or mark single lines with `pragma: allowlist secret`. An engineer's "false
positive" is accepted for new findings.

**Security level: `.secrets-allowlist.json` in each repository (name to be confirmed).**

- Lists the hashes of **confirmed real** secrets: reported by security tooling or incident response,
  or verified live. Each stays `tracked` until it's removed from the code and the credential is
  revoked, or the security team marks it `cleared`, whatever the engineer's baseline says.
- Only the security team can change it: an organization **push ruleset** restricts that file path,
  with the security team and the bootstrap GitHub App as the only bypass actors. **Verify:** push
  rulesets with file-path restrictions on internal and private repositories.
- Existing low-confidence findings are **not** put on this list: they become an audit backlog with a
  target date (see [scan-tuning.md](scan-tuning.md), P2). An earlier draft tracked every existing
  finding here; measurement showed that would block nearly every pull request.

Why a file in each repository rather than one central list: the scan reads it with the workflow's own
token, so no extra credential has to reach hundreds of repositories, and each repository's readers
see only their own entries.

## Existing secrets and git history

- **The real risk is an unrevoked credential.** Once revoked, a secret left in history is useless.
- **Purging history is costly and incomplete:** it rewrites every later commit, breaks every clone
  and open pull request, and GitHub keeps pull request refs and cached views until GitHub Support
  removes them. Forks and local clones keep their copies.
- **Decision:** fixed means revoked and removed from the current code. **Git history is not purged**
  as part of the rollout.
- detect-secrets scans files, not history, so the check passes once the secret is gone from the code.

## Baseline bootstrap

- Run in batches, per organization, as a GitHub App with Contents and Pull requests write on the
  target repositories (the write-app pattern from
  [github-app-ci-auth](https://github.com/gsutay/github-app-ci-auth/blob/main/docs/write-access.md)).
- Each pull request adds `.secrets.baseline` (all findings unaudited, generated with the shared
  settings) and explains how to audit, with a link to the developer setup package.
- Dry run by default: lists the repositories and the number of findings in each, without opening pull
  requests.
- Undo: close the pull requests (before merge) or revert the commit (after merge).

## Developer setup package

Goal: least effort for engineers, still meeting the usual guidance (scan on commit against the
repository's baseline). Built: [dev-setup/](../dev-setup/).

- **Isolated install.** The tool goes into its own virtual environment in the user's home folder, not
  a global `pip install`. A global install fails on Fedora and Homebrew Python (externally managed
  environments), and an isolated install can't break other tools.
- **Python check.** The installer stops with clear instructions if Python 3.10 or later, with `venv`
  and `ensurepip`, is missing. Current releases of `requests`, `urllib3`, `idna` and `PyYAML` need
  3.10. macOS's built-in Python (Xcode tools) is 3.9; Debian and Ubuntu omit `ensurepip` unless
  `python3-venv` is installed; Windows has no Python by default.
- **Locked, hash-checked install.** detect-secrets and its dependencies come from
  `requirements.lock`: exact versions, sha256 for every published file, binary wheels only
  (`--require-hashes --only-binary=:all:`), so no build backend or unpinned code runs during
  installation. The installer checks that the installed version matches the lock, then validates
  the shared settings, before anything else changes.
- **Atomic.** The previous environment is kept until the new one works, and restored on failure.
- **One global hook, chained.** The installer sets a global git hooks folder whose `pre-commit` runs
  the scan on staged files, then runs the repository's own hook (`.git/hooks` or the `pre-commit`
  framework's) so existing hooks keep working. With a global hooks folder set, git ignores
  `.git/hooks`, so the installer puts a pass-through script under every hook name, not only
  `pre-commit`. A global hooks folder set before installing keeps running, and uninstalling restores
  it.
- **One engine.** [scan.py](../dev-setup/scan.py) (standard library plus detect-secrets) implements
  the hook, `scan-repo`, settings validation and measurement summaries, run by the virtual
  environment's Python with `-I` so files in the scanned repository can't shadow modules. The Bash
  and PowerShell scripts only install and launch it.
- **Application control on Windows.** Smart App Control and WDAC/AppLocker block unsigned
  executables such as pip's generated `detect-secrets.exe`. Everything runs through the virtual
  environment's `python.exe`, which is signed by the Python Software Foundation; command shims call
  `python.exe -I -m detect_secrets`.
- **Skipped organizations:** the hook doesn't scan clones whose `origin` matches
  [skip-origins.txt](../dev-setup/skip-origins.txt), and `scan-repo` refuses them.
- **Reports never contain values.** `detect-secrets audit --report` prints secret values, so
  `scan-repo` renders its own report (type, file, line, verified-live flag) from the scan result.
- **Limits:** repositories that set their own hooks folder (for example Husky) override the global
  one, and `git commit --no-verify` skips hooks. The pull request scan remains the enforcement point.
- **Delivered as** three packages built reproducibly by [scripts/build.py](../scripts/build.py) and
  published as releases with build provenance attestations.

## Tool supply and updates

- **Source:** upstream [detect-secrets](https://github.com/Yelp/detect-secrets) from PyPI, version
  pinned in [requirements.in](../dev-setup/requirements.in), every file hash-locked in
  [requirements.lock](../dev-setup/requirements.lock) by [scripts/lock.py](../scripts/lock.py).
  Developer machines and CI install the identical bytes.
- **Updates:** today, a maintainer runs `scripts/lock.py`, reviews the diff and releases. Planned: a
  scheduled workflow that relocks, runs the end-to-end tests on three OSes, and opens a pull request
  for the security team to approve. The pin is never a moving target.
- **If your policy mandates a specific build** (a vendor fork or a signed container image), point
  `requirements.in` at it and keep the hash lock; the rest of the package doesn't change. Measure
  noise again: forks based on older releases may lack upstream's filters (see
  [scan-tuning.md](scan-tuning.md)).

## Notifications and reporting

- **Engineers:** failed check and pull request comment. No other reporting of engineer-level events.
- **Security (follow-up phase):** summary numbers and trends, not finding lists (see
  [scan-tuning.md](scan-tuning.md), P5), fed by scheduled scans through a read-only GitHub App.
- **Chat alerts:** a later phase.
