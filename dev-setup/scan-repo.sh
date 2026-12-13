#!/usr/bin/env bash
# Scans every file git tracks in one repository clone for secrets and prints a report of type,
# file and line for each finding, with the same shared settings as the pre-commit hook. Never
# prints secret values. Changes nothing in the repository.
#
# Usage: ./scan-repo.sh [--no-verify] [--json] [--save-baseline FILE] <path-to-clone>
#   --no-verify           Don't check found credentials against the services that issued them.
#                         By default detect-secrets checks whether some credential types (for
#                         example Slack or Stripe keys) are live by calling the issuing service.
#   --json                Print the report as JSON.
#   --save-baseline FILE  Keep the scan result (a baseline file: hashes, types, files and
#                         lines; no secret values). Must be outside the repository.
#
# Exit status: 0 no findings, 1 findings, 2 usage or setup error.
set -euo pipefail

case "${1:-}" in
  -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac

case "$(uname -s)" in
  Linux) install_dir="${XDG_DATA_HOME:-$HOME/.local/share}/detect-secrets-setup" ;;
  Darwin) install_dir="$HOME/Library/Application Support/detect-secrets-setup" ;;
  *) echo "Error: on Windows use scan-repo.ps1." >&2; exit 2 ;;
esac
python="$install_dir/venv/bin/python"
if [ ! -x "$python" ] || [ ! -f "$install_dir/scan.py" ]; then
  echo "Error: detect-secrets isn't installed. Run ./install.sh first." >&2
  exit 2
fi
exec "$python" -I "$install_dir/scan.py" repo "$@"
