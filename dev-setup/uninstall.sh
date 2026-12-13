#!/usr/bin/env bash
# Removes what install.sh added on Linux or macOS, and restores the global git hooks setting
# that was in place before.
#
# Usage: ./uninstall.sh [--dry-run]
set -euo pipefail

dry_run=false
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry_run=true ;;
    -h|--help) sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg (see --help)" >&2; exit 2 ;;
  esac
done

case "$(uname -s)" in
  Linux) install_dir="${XDG_DATA_HOME:-$HOME/.local/share}/detect-secrets-setup" ;;
  Darwin) install_dir="$HOME/Library/Application Support/detect-secrets-setup" ;;
  *) echo "Error: on Windows use uninstall.ps1." >&2; exit 1 ;;
esac
bin_dir="$HOME/.local/bin"
hooks_dir="$install_dir/hooks"

current=$(git config --global --get core.hooksPath || true)
previous=""
if [ -f "$install_dir/previous-hooks-path" ]; then
  previous=$(cat "$install_dir/previous-hooks-path")
fi

actions=()
if [ "$current" = "$hooks_dir" ]; then
  if [ -n "$previous" ]; then
    actions+=("restore global core.hooksPath to $previous")
  else
    actions+=("unset global core.hooksPath")
  fi
elif [ -n "$current" ]; then
  actions+=("leave global core.hooksPath ($current) alone: it isn't this install's")
fi
for cmd in detect-secrets detect-secrets-hook; do
  link="$bin_dir/$cmd"
  if [ -L "$link" ] && [ "$(readlink "$link")" = "$install_dir/venv/bin/$cmd" ]; then
    actions+=("remove $link")
  fi
done
if [ -d "$install_dir" ]; then
  actions+=("delete $install_dir")
fi

if [ ${#actions[@]} -eq 0 ]; then
  echo "Nothing to remove: the detect-secrets developer setup isn't installed."
  exit 0
fi

echo "Uninstall will:"
printf '  - %s\n' "${actions[@]}"
if $dry_run; then
  echo "Dry run: nothing changed."
  exit 0
fi

if [ "$current" = "$hooks_dir" ]; then
  if [ -n "$previous" ]; then
    git config --global core.hooksPath "$previous"
  else
    git config --global --unset core.hooksPath
  fi
fi
for cmd in detect-secrets detect-secrets-hook; do
  link="$bin_dir/$cmd"
  if [ -L "$link" ] && [ "$(readlink "$link")" = "$install_dir/venv/bin/$cmd" ]; then
    rm -f "$link"
  fi
done
rm -rf "$install_dir"
echo "Done."
