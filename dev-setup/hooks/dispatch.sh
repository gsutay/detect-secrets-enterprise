#!/bin/sh
# Global git hook installed by the detect-secrets developer setup.
#
# The installer copies this file under every git hook name into one directory and points the
# global `core.hooksPath` at it. Git then runs it instead of each repository's own hooks, so for
# every hook it:
#   1. pre-commit only: scans the staged files (scan.py hook: shared settings, repository baseline,
#      skip-origins.txt);
#   2. runs the hook that would have run without this setup: the repository's own
#      .git/hooks/<name>, or the global hooks directory that was set before installing.
#
# Runs under /bin/sh on Linux and macOS, and under Git for Windows' sh on Windows.

hook_name=$(basename "$0")
hooks_dir=$(cd "$(dirname "$0")" && pwd)
install_dir=$(dirname "$hooks_dir")

if [ "$hook_name" = "pre-commit" ]; then
  python="$install_dir/venv/bin/python"
  if [ ! -x "$python" ]; then
    python="$install_dir/venv/Scripts/python.exe"
  fi
  if [ ! -x "$python" ] || [ ! -f "$install_dir/scan.py" ]; then
    echo "detect-secrets: the developer setup is incomplete in $install_dir." >&2
    echo "detect-secrets: run the installer again, or the uninstaller to remove this hook." >&2
    exit 1
  fi
  "$python" -I "$install_dir/scan.py" hook || exit 1
fi

# Find the hook that would run without this setup.
chained_hook() {
  previous_file="$install_dir/previous-hooks-path"
  if [ -f "$previous_file" ]; then
    dir=$(cat "$previous_file")
    case "$dir" in
      /*|[A-Za-z]:*) ;;
      *) dir="$(git rev-parse --show-toplevel 2>/dev/null)/$dir" ;;
    esac
  else
    common_dir=$(git rev-parse --git-common-dir 2>/dev/null) || return 1
    dir="$common_dir/hooks"
  fi
  candidate="$dir/$hook_name"
  if [ -f "$candidate" ] && [ -x "$candidate" ] && ! [ "$candidate" -ef "$0" ]; then
    printf '%s\n' "$candidate"
    return 0
  fi
  return 1
}

if next=$(chained_hook); then
  exec "$next" "$@"
fi
exit 0
