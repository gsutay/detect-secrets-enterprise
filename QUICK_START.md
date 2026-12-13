# Quick start for security and platform teams

From fork to your own developer setup release in about an hour, then a measured, phased rollout.
Engineers installing the package want [the package guide](dev-setup/README.md) instead.

You need: a GitHub organization to host your copy, the GitHub CLI, Python 3.10+, and git. Example
names below: organization `acme`, archive organization `acme-archive`.

## 1. Make your copy

Fork or import this repository into your organization, for example `acme/detect-secrets-setup`,
then clone it:

```sh
gh repo fork gsutay/detect-secrets-enterprise --org acme --fork-name detect-secrets-setup --clone
cd detect-secrets-setup
python3 scripts/check.py        # offline checks; on Windows: python scripts\check.py
```

## 2. Set your shared settings and skip list

- **[dev-setup/scan-settings.txt](dev-setup/scan-settings.txt):** start with the defaults (scan lock
  files, skip checksum lines). Add a rule only after measuring it (step 3), with a comment giving
  the reason. Allowed options: `exclude-lines`, `exclude-files`, `exclude-secrets`,
  `disable-filter`, `disable-plugin`.
- **[dev-setup/skip-origins.txt](dev-setup/skip-origins.txt):** organizations your program doesn't
  cover, one pattern per line, for example `github.com/acme-archive/*`.

`python3 scripts/check.py` validates both files; the installer validates them again on every
machine before it changes anything.

## 3. Measure noise on your own repositories

Install the setup on your own machine without the hook, then scan a few large, typical repositories:

```sh
dev-setup/install.sh --no-hook                    # Windows: powershell -ExecutionPolicy Bypass -File dev-setup\install.ps1 -NoHook
dev-setup/scan-repo.sh --no-verify --save-baseline /tmp/big-repo.json ~/git/big-repo
```

Read [docs/scan-tuning.md](docs/scan-tuning.md) for how to compare configurations and what to bring
to the security team: total findings by type, the share in lock files and tests, and how many are
high-confidence. Agree on the shared settings before any engineer sees a blocked commit.

## 4. Publish your packages

Set `VERSION`, add a `CHANGELOG.md` section for it, merge, then tag:

```sh
git tag -a v0.1.0 -m "v0.1.0" && git push origin v0.1.0
```

The [release workflow](.github/workflows/release.yml) runs the checks, builds the three packages
reproducibly, attests their build provenance, and publishes the release. Engineers download from
`https://github.com/acme/detect-secrets-setup/releases/latest/download/detect-secrets-setup-<os>...`
and can verify with `gh attestation verify <file> --repo acme/detect-secrets-setup`.

Private or internal copies work the same way; engineers then need read access to download.

## 5. Plan the rollout

Adapt the playbook to your enterprise; each document is a template with example names:

1. [docs/requirements.md](docs/requirements.md): your policy wording, scope table (a `gh` command
   to count repositories is included), constraints and known secrets.
2. [docs/design.md](docs/design.md): the pull request scan, rulesets as the enforcement switch, and
   the two-level allowlist. Note the **Verify** items for your sandbox.
3. [docs/rollout-plan.md](docs/rollout-plan.md): phases, impact and undo for each.
4. [docs/communications/announcements.md](docs/communications/announcements.md): one announcement per
   phase.
5. [docs/runbooks/enforcement-toggle.md](docs/runbooks/enforcement-toggle.md): pause and resume.

An AI coding agent can do much of this adaptation for you: see
[docs/using-with-ai.md](docs/using-with-ai.md).

## 6. Keep the tool current

When detect-secrets or its dependencies release, update the pin in
[dev-setup/requirements.in](dev-setup/requirements.in) if needed, run `python3 scripts/lock.py`,
review the diff, let CI run the end-to-end tests on all three OSes, and release.
