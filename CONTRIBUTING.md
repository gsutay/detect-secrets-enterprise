# Contributing

Thanks for helping. Teams adopting the package should start with the [Quick Start](QUICK_START.md);
this page is for changes to the project itself. AI coding agents: read [AGENTS.md](AGENTS.md) first.

## Making changes

1. Fork, branch, and open a pull request. Explain the change and its effect on engineers' machines.
2. Run the offline checks: `python3 scripts/check.py` (on Windows: `python scripts\check.py`).
   They need no credentials and no network. Run `python3 scripts/build.py` first to include the
   package checks.
3. Installer, hook or engine changes: run the end-to-end test on the OS you have
   (`tests/test-dev-setup.sh` on Linux and macOS,
   `powershell -ExecutionPolicy Bypass -File tests\test-dev-setup.ps1` on Windows). They sandbox your
   git configuration and never touch your own install. CI runs both on all three OSes, from the
   built packages.
4. Lint: `ruff check dev-setup scripts tests`, `shellcheck dev-setup/*.sh dev-setup/hooks/dispatch.sh tests/*.sh`,
   and `actionlint` for workflow changes. Pinned versions are in
   [.github/workflows/ci.yml](.github/workflows/ci.yml).
5. Shared settings changes: measure the effect first, explain the reason in a comment in
   [scan-settings.txt](dev-setup/scan-settings.txt), and record the measurement in
   [docs/scan-tuning.md](docs/scan-tuning.md). Add unit tests for any new line rule in both
   directions (what it skips, and what it must still scan).
6. Keep action references pinned to full commit SHAs. Dependabot pull requests are proposals:
   review the upstream changes before merging.

Never commit credentials, real scan output or private source. Fake credentials in tests are built
at run time or marked `pragma: allowlist secret`; CI scans this repository with its own settings.

## Updating detect-secrets or its dependencies

1. Change the pin in [dev-setup/requirements.in](dev-setup/requirements.in) if needed, then run
   `python3 scripts/lock.py`.
2. Review the diff: every package, version and hash change reaches engineers' machines.
3. Read the detect-secrets changelog for changed defaults, filters or plugins, and measure noise
   again ([docs/scan-tuning.md](docs/scan-tuning.md)) if they changed.
4. Open a pull request; CI runs the end-to-end tests on Linux, macOS and Windows.

## Releasing (maintainers)

1. In one pull request: set `VERSION`, and move the CHANGELOG's "Unreleased" entries under that
   version.
2. Merge it and confirm CI passes on `main`.
3. Tag the merge commit and push the tag. The [release workflow](.github/workflows/release.yml)
   builds the packages, tests the Linux package end to end, attests provenance, and publishes the
   release with that version's CHANGELOG section as its notes:
   ```bash
   git tag -a vX.Y.Z <merge-sha> -m "vX.Y.Z" && git push origin vX.Y.Z
   ```

Asset names never change, so `releases/latest/download/...` links always point at the newest
release.

## Repository settings this depends on

- **Rulesets:** `main` can't be force-pushed or deleted; `v*` tags can't be moved or deleted, so a
  released version always means the same code.
- **Private vulnerability reporting** is on (Settings → Code security), for [SECURITY.md](SECURITY.md).

## License

By contributing you agree that your contributions are licensed under the [MIT License](LICENSE).
