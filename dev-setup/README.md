# detect-secrets developer setup

This package installs [detect-secrets](https://github.com/Yelp/detect-secrets) on your machine and
adds a git hook that scans your staged files for secrets (passwords, keys, tokens) before every
commit. If your organization also scans pull requests, the hook lets you find problems before you
push.

| Platform | Package | Scripts |
|---|---|---|
| Linux | `detect-secrets-setup-linux.tar.gz` | `install.sh`, `uninstall.sh`, `scan-repo.sh` |
| macOS | `detect-secrets-setup-macos.tar.gz` | `install.sh`, `uninstall.sh`, `scan-repo.sh` |
| Windows 11 | `detect-secrets-setup-windows.zip` | `install.ps1`, `uninstall.ps1`, `scan-repo.ps1` |

## Before you install

- **Git.** On Windows, Git for Windows.
- **Python 3.10 or later.**
  - Fedora and RHEL: included. If missing: `sudo dnf install python3`.
  - Debian and Ubuntu: `sudo apt install python3 python3-venv` (the `venv` part is needed).
  - macOS: `brew install python`, or the installer from [python.org](https://www.python.org/downloads/macos/).
    The `python3` that comes with Xcode is 3.9, which is too old.
  - Windows: install from [python.org](https://www.python.org/downloads/windows/) with the
    "py launcher" option selected. Typing `python` on a fresh Windows only opens the Microsoft
    Store; that doesn't count.

The installer checks both and stops with instructions if either is missing.

## Install

Unpack the package, open a terminal in the folder, and run:

```sh
# Linux, macOS
./install.sh --dry-run    # shows what would change
./install.sh
```

```powershell
# Windows (PowerShell)
powershell -ExecutionPolicy Bypass -File .\install.ps1 -DryRun
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

What the installer does:

- Installs detect-secrets in its own Python environment, so it can't affect your other Python
  tools: `~/.local/share/detect-secrets-setup` (Linux),
  `~/Library/Application Support/detect-secrets-setup` (macOS),
  `%LOCALAPPDATA%\detect-secrets-setup` (Windows).
- Makes the `detect-secrets` and `detect-secrets-hook` commands available: links in
  `~/.local/bin` (Linux, macOS), or a folder added to your user PATH (Windows; `-NoPathChange`
  leaves PATH alone).
- Sets one global git setting, `core.hooksPath`, so every repository gets the hook. Your
  repositories' own hooks (in `.git/hooks`) keep running after the scan. If you had a global
  hooks folder already, its hooks keep running too, and uninstalling puts it back.

Every copy of a package version installs exactly the same detect-secrets version and dependencies,
checked against locked sha256 hashes. If anything fails, your previous install is kept. To install
the tool without the git hook, add `--no-hook` (`-NoHook` on Windows).

## When a commit is stopped

The hook prints each possible secret by type, file and line (never the value).

- **It's a real secret:** remove it from the file, revoke or rotate the credential with whoever
  issued it, and commit again. Removing it from the file isn't enough on its own: assume anything
  that reached a commit has been seen.
- **It's not a secret:** mark it as a false positive in the repository's baseline file:

  ```sh
  detect-secrets scan --baseline .secrets.baseline   # first time: detect-secrets scan > .secrets.baseline
  detect-secrets audit .secrets.baseline             # answer "n" (not a secret) for each false positive
  git add .secrets.baseline
  ```

  For a single line, such as a test fixture, you can instead add the comment
  `pragma: allowlist secret` at the end of the line.
- **The hook changed `.secrets.baseline`** (line numbers moved): review it with
  `git diff .secrets.baseline`, add it, and commit again.

`git commit --no-verify` skips the hook. If your organization scans pull requests, that scan still
runs.

## Scan a whole repository

To list the possible secrets in every file a repository tracks, without changing anything in it:

```sh
./scan-repo.sh ~/git/my-repo                 # Linux, macOS
./scan-repo.sh --no-verify ~/git/my-repo     # don't check whether credentials are live
./scan-repo.sh --json ~/git/my-repo          # machine-readable report
```

```powershell
.\scan-repo.ps1 C:\src\my-repo               # Windows; also -NoVerify, -Json
```

By default detect-secrets checks whether some credential types (for example Slack or Stripe keys)
are live by asking the service that issued them. A finding marked **VERIFIED LIVE** needs revoking
now. Use `--no-verify` (`-NoVerify`) to skip those network calls.

## What the hook scans, and what it skips

- **Shared settings** (`scan-settings.txt`, from whoever built your package) apply on every
  machine. The default set scans dependency lock files but skips their checksum lines, which are
  random-looking by design. detect-secrets on its own skips lock files entirely, including any
  credential inside them.
- **Skipped repositories** (`skip-origins.txt`): clones whose `origin` matches a pattern there are
  never scanned, for organizations your secret-scanning program doesn't cover. Empty by default.

## Limits

- Repositories that set their own hooks folder (for example with Husky) override the global
  setting, so the hook doesn't run there.
- The `pre-commit` framework refuses `pre-commit install` while a global `core.hooksPath` is set.
  Hooks it installed before still run.
- The hook scans the files you staged as they are on disk.
- detect-secrets scans files, not git history.

## Uninstall

```sh
./uninstall.sh --dry-run && ./uninstall.sh                       # Linux, macOS
```

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1         # Windows
```

## Troubleshooting

| Message | What to do |
|---|---|
| `Python 3.10 or later (with the venv module) is required` | Install Python as described in [Before you install](#before-you-install). On Debian and Ubuntu, add `python3-venv`. |
| `An Application Control policy has blocked this file` | Only seen with other tools: this setup runs detect-secrets through the signed `python.exe` for that reason. Reinstall with the latest package. |
| `the developer setup is incomplete` | Run the installer again, or the uninstaller to remove the hook. |
| `installed version is ..., expected ...` | Something altered the environment during install. Your previous install was kept; run the installer again. |
