# Scan tuning: reducing noise before rollout

A raw detect-secrets scan of a large repository can report thousands of findings, almost all of them
false positives. Enforce that, and every pull request in the enterprise stops. This document shows
how to measure the noise, what the shared settings in
[scan-settings.txt](../dev-setup/scan-settings.txt) change and why, and the design changes that
measurement led to.

## Measured: lock files dominate, and the default fix has a blind spot

Sample: [open-telemetry/opentelemetry-demo](https://github.com/open-telemetry/opentelemetry-demo)
at commit `bc82e79` (2026-12-11), a public multi-language repository with 645 tracked files and 25
dependency lock files (npm, NuGet, Go, Cargo, Composer, Bundler, Gradle, Mix, pip). Scanned with
detect-secrets 1.5.0, no verification (`--no-verify`), no baseline.

| Configuration | Findings | In lock files | Lock files scanned? |
|---|---|---|---|
| detect-secrets 0.13.1 (the base of many older forks) | **2,953** | 2,926 (99%) | Yes |
| detect-secrets 1.5.0 with its lock-file filter off | **2,109** | 2,090 (99%) | Yes |
| detect-secrets default (`is_lock_file` filter on) | **19** | 0 | **No: 12 lock file names are skipped whole** |
| Shared settings: lock-file filter off, checksum lines skipped | **19** | 0 | **Yes** |

- **Why lock files are noisy:** they carry a checksum for every dependency
  (`"integrity": "sha512-..."` in npm, `"contentHash"` in NuGet), and the Base64 High Entropy
  detector flags each one. 2,097 of the 2,109 raw findings were Base64 High Entropy.
- **The blind spot:** detect-secrets 1.x avoids that noise with a filter that skips well-known lock
  files by name (`package-lock.json`, `yarn.lock`, `Cargo.lock`, `poetry.lock` and others). Anything
  in those files goes unreported, including a registry credential in a `"resolved"` URL, which is a
  real pattern when a private registry token leaks into an install.
- **The shared settings** turn that filter off and skip only the checksum lines, with three
  narrow line rules. On the sample they give the same 19 findings as the default, while lock files
  are still scanned for everything else. The end-to-end tests prove both halves: checksums don't
  stop a commit, and a credential in a `package-lock.json` URL does.
- **Older builds are noisier still.** detect-secrets 0.13.1, which many forks and vendor builds
  are based on, has none of the 1.x heuristic filters and also flags checksums in `go.sum`,
  `Cargo.lock`, `mix.lock` and `composer.lock` (2,926 of its 2,953 findings). If your policy
  mandates such a build, measure it the same way and add a line rule for each checksum format it
  flags.

The remaining 19 on the sample: Secret Keyword 10 (demo passwords in `.env`, a test, Elixir
configs, a SQL init script, one source file), Base64 High Entropy 7 (recorded API test cassettes,
Elixir configs), Hex High Entropy 2 (a Gemfile).
A team would audit these once: most are demo credentials, which is exactly what a baseline is for.

### Which lock formats need a rule

Measured with detect-secrets 1.5.0 on synthetic files in each format, lock-file filter off:

| Format | Flagged without a rule? | Rule |
|---|---|---|
| npm `package-lock.json` (`"integrity": "sha512-..."`) | Yes | `integrity"?:? "?sha(1\|256\|384\|512)-...` |
| pnpm `pnpm-lock.yaml` (`integrity: sha512-...`) | Yes | same rule |
| NuGet `packages.lock.json` (`"contentHash": "..."`) | Yes | `"contentHash": ?"..."` |
| SwiftPM `Package.resolved` (`"revision" : "<sha1>"`) | Yes | `"revision" ?: ?"[0-9a-f]{40}"` |
| Yarn `yarn.lock`, Go `go.sum`, Cargo, Composer, Bundler, Gradle, Mix, Poetry, uv, pip `--hash` | No | none needed |

Line rules are preferred to whole-file exclusions: a whole-file exclusion is a blind spot, while a
line rule skips only lines that can't hold a credential. Each rule is anchored on the checksum
syntax, so a credential on a line that merely mentions the word "integrity" is still scanned; unit
tests check both directions.

## Measure your own repositories

Measure before you agree on settings or dates. With the developer setup installed:

```sh
# One repository, shared settings applied, report by type, file and line (no values):
./scan-repo.sh --no-verify --save-baseline /tmp/scan.json ~/git/some-repo

# Counts by type and the files with the most findings:
"$HOME/.local/share/detect-secrets-setup/venv/bin/python" -I \
  "$HOME/.local/share/detect-secrets-setup/scan.py" summary /tmp/scan.json
```

On macOS the folder is `~/Library/Application Support/detect-secrets-setup`; on Windows,
`%LOCALAPPDATA%\detect-secrets-setup\venv\Scripts\python.exe`.

To compare configurations, run `detect-secrets scan --no-verify` in the clone with and without the
options from `scan-settings.txt` (for example
`--disable-filter detect_secrets.filters.heuristic.is_lock_file`), and summarize each result.
Across many repositories, a read-only inventory script does the same per repository in a temporary
shallow clone and records only counts (by type, tier and file category), never values.

## Proposed design changes

Measurement showed the first draft of the design couldn't be enforced as written:

| First-draft rule | Effect on a repository like the sample, before tuning |
|---|---|
| Bootstrap adds every existing finding to `.secrets.baseline` as unaudited | Thousands of unaudited entries per large repository |
| The security allowlist marks every existing finding `tracked`, and a tracked finding fails the scan until the security team clears it | Every pull request fails until the security team reviews thousands of items; across hundreds of repositories, possibly hundreds of thousands |
| "Fail on unaudited, live or audited-real findings", read literally | Every build fails until the whole backlog is audited |

The proposals that followed, now reflected in [design.md](design.md):

| # | Proposal |
|---|---|
| P1 | **Only new findings block.** The pull request scan fails on findings the pull request adds (unaudited), and on live or audited-real findings in the files it changes. Existing findings never block a merge. Same behavior as the pre-commit hook. |
| P2 | **Existing findings are an audit backlog,** tracked per repository with a target date. The security team's "blocks until cleared" list holds only confirmed real secrets: reported by security tooling or incident response, or verified live. |
| P3 | **One shared scan configuration,** approved by the security team, used identically by CI, the bootstrap, the inventory and developer machines. Every rule has a written reason. *(Developer side built: [scan-settings.txt](../dev-setup/scan-settings.txt).)* |
| P4 | **Confidence tiers** in reports: live; high-confidence types (AWS, private keys, GitHub, Slack, Stripe and similar); low-confidence (Secret Keyword, High Entropy). |
| P5 | **Dashboards show summary numbers and trends, not finding lists:** tier 1 by repository and owner; rollout coverage; backlog per repository and percent audited; pull requests blocked per week; false-positive rate. A secret is identified by its hash, so moved lines and copies aren't new items. |

### Reading the policy

If your policy says builds must fail on "unaudited" findings, get agreement in writing that this
means **new** unaudited findings (P1), with the existing backlog audited on a schedule (P2). Read
literally, it blocks every build until the backlog is done.

## Candidate rules not adopted (yet)

| Candidate | What it would remove | Risk | Status |
|---|---|---|---|
| Exclude whole generated files (minified bundles, vendored dependencies) | Entropy matches in generated code | Medium: whole-file exclusions are blind spots | Measure first with the inventory |
| Exclude test folders | Secret Keyword findings in fixtures | High: real secrets are often committed in tests | Not proposed |
| Raise entropy limits (`--base64-limit`, `--hex-limit`) or exclude keywords | Low-confidence matches | Medium to high: may hide real secrets | Evaluate with the security team |

## Limits of any detect-secrets setup

- It scans current files, not git history. To check whether a secret reported elsewhere is still
  present in history, search for its known format with `git log -p -G '<pattern>'` (read-only).
- It has detectors for many providers (AWS, Azure, GitHub, GitLab, OpenAI, Slack, Stripe, Twilio and
  more; `detect-secrets scan --list-all-plugins`), but not every format. Google OAuth client secrets,
  for example, are found only if a generic detector matches.
- Confirming whether a credential reported by another source was revoked needs the issuer, not a
  scanner.
