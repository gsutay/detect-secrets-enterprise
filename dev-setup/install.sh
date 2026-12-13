#!/usr/bin/env bash
# Installs detect-secrets for one user on Linux or macOS, and a global git pre-commit hook that
# scans staged files before every commit.
#
# Usage: ./install.sh [--dry-run] [--no-hook]
#   --dry-run  Print what would change; change nothing.
#   --no-hook  Install the tool only; leave git configuration alone.
#
# What it changes:
#   - Installs the tool in its own Python virtual environment under the data directory below.
#   - Links `detect-secrets` and `detect-secrets-hook` into ~/.local/bin.
#   - Sets the global git setting core.hooksPath (unless --no-hook). Any global hooks
#     directory set before is remembered, still runs, and is restored by ./uninstall.sh.
set -euo pipefail

dry_run=false
install_hook=true
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry_run=true ;;
    --no-hook) install_hook=false ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg (see --help)" >&2; exit 2 ;;
  esac
done

here=$(cd "$(dirname "$0")" && pwd)
lock_file="$here/requirements.lock"
dispatch_file="$here/hooks/dispatch.sh"
support_files="scan.py scan-settings.txt skip-origins.txt"

say() { printf '%s\n' "$*"; }
fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

for f in "$lock_file" "$dispatch_file"; do
  [ -f "$f" ] || fail "missing $f. Run this script from the unpacked setup package."
done
for f in $support_files; do
  [ -f "$here/$f" ] || fail "missing $here/$f. Run this script from the unpacked setup package."
done
tool_version=$(sed -n 's/^detect-secrets==\([^ ]*\).*/\1/p' "$lock_file")
[ -n "$tool_version" ] || fail "no detect-secrets pin in $lock_file."
package_version=$(cat "$here/VERSION" 2>/dev/null || cat "$here/../VERSION" 2>/dev/null || echo dev)

case "$(uname -s)" in
  Linux)
    install_dir="${XDG_DATA_HOME:-$HOME/.local/share}/detect-secrets-setup"
    python_hint="Install it with: sudo dnf install python3 (Fedora, RHEL) or sudo apt install python3 python3-venv (Debian, Ubuntu)"
    ;;
  Darwin)
    install_dir="$HOME/Library/Application Support/detect-secrets-setup"
    python_hint="Install it with: brew install python, or from https://www.python.org/downloads/macos/ (the python3 that comes with Xcode is 3.9, too old)"
    ;;
  *) fail "this installer supports Linux and macOS. On Windows use install.ps1." ;;
esac
bin_dir="$HOME/.local/bin"
hooks_dir="$install_dir/hooks"

# Hooks git can run. Each gets a copy of dispatch.sh so the repository's own hooks keep running.
hook_names="applypatch-msg pre-applypatch post-applypatch pre-commit pre-merge-commit
prepare-commit-msg commit-msg post-commit pre-rebase post-checkout post-merge pre-push
pre-receive update proc-receive post-receive post-update reference-transaction
push-to-checkout pre-auto-gc post-rewrite sendemail-validate post-index-change"

command -v git >/dev/null 2>&1 || fail "git is not installed."

# ensurepip is checked too: Debian and Ubuntu ship Python without it unless python3-venv is installed.
find_python() {
  for candidate in python3 python3.14 python3.13 python3.12 python3.11 python3.10; do
    if command -v "$candidate" >/dev/null 2>&1 &&
      "$candidate" -c 'import sys, venv, ensurepip; sys.exit(sys.version_info < (3, 10))' 2>/dev/null; then
      command -v "$candidate"
      return 0
    fi
  done
  return 1
}
python=$(find_python) || fail "Python 3.10 or later (with the venv module) is required. $python_hint"

current_hooks_path=$(git config --global --get core.hooksPath || true)

say "detect-secrets $tool_version (setup package $package_version)"
say "  Python:        $python ($("$python" -c 'import platform; print(platform.python_version())'))"
say "  Install into:  $install_dir"
say "  Commands in:   $bin_dir"
if $install_hook; then
  if [ "$current_hooks_path" = "$hooks_dir" ]; then
    say "  Git hook:      already set (core.hooksPath = $hooks_dir)"
  elif [ -n "$current_hooks_path" ]; then
    say "  Git hook:      core.hooksPath $current_hooks_path -> $hooks_dir (old hooks still run)"
  else
    say "  Git hook:      set core.hooksPath = $hooks_dir"
  fi
else
  say "  Git hook:      not installed (--no-hook)"
fi

if $dry_run; then
  say ""
  say "Dry run: nothing changed. Run again without --dry-run to install."
  exit 0
fi

# Keep the previous environment until the new one works, so a failed install changes nothing.
mkdir -p "$install_dir"
venv="$install_dir/venv"
backup="$install_dir/venv.previous"
rm -rf "$backup"
if [ -d "$venv" ]; then
  mv "$venv" "$backup"
fi
restore() {
  rm -rf "$venv"
  if [ -d "$backup" ]; then mv "$backup" "$venv"; fi
}
trap restore EXIT

say ""
say "Creating virtual environment..."
"$python" -m venv "$venv"
venv_python="$venv/bin/python"

say "Installing detect-secrets $tool_version and its dependencies (hash-checked)..."
"$venv_python" -m pip install --quiet --disable-pip-version-check --no-input \
  --require-hashes --only-binary=:all: -r "$lock_file"

installed=$("$venv/bin/detect-secrets" --version)
[ "$installed" = "$tool_version" ] ||
  fail "installed version is $installed, expected $tool_version. The previous install was kept."

# Validate the shared settings with the new environment before anything else changes.
staged_check=$("$venv_python" -I "$here/scan.py" check-settings) ||
  fail "the package's scan-settings.txt or skip-origins.txt is invalid (see above). The previous install was kept."

trap - EXIT
rm -rf "$backup"
for f in $support_files; do
  cp "$here/$f" "$install_dir/$f"
done
printf '%s\n' "$package_version" > "$install_dir/VERSION"

mkdir -p "$bin_dir"
for cmd in detect-secrets detect-secrets-hook; do
  ln -sfn "$install_dir/venv/bin/$cmd" "$bin_dir/$cmd"
done

if $install_hook; then
  mkdir -p "$hooks_dir"
  for name in $hook_names; do
    cp "$dispatch_file" "$hooks_dir/$name"
    chmod 755 "$hooks_dir/$name"
  done
  if [ -n "$current_hooks_path" ] && [ "$current_hooks_path" != "$hooks_dir" ]; then
    printf '%s\n' "$current_hooks_path" > "$install_dir/previous-hooks-path"
  fi
  git config --global core.hooksPath "$hooks_dir"
fi

say ""
say "Installed: detect-secrets $("$bin_dir/detect-secrets" --version). $staged_check"
case ":$PATH:" in
  *":$bin_dir:"*) ;;
  *) say "Note: $bin_dir is not on your PATH. Add it to use the detect-secrets command." ;;
esac
if $install_hook; then
  say "Every git commit now scans the staged files. Repositories without .secrets.baseline"
  say "report every finding. Your repositories' own hooks still run."
fi
say "To check a whole repository: ./scan-repo.sh <path-to-clone>"
say "To remove: ./uninstall.sh"
