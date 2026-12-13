#!/usr/bin/env bash
# End-to-end test of the Linux/macOS developer setup: install, hook behavior, shared settings,
# skip-origins, scan-repo, reinstall and uninstall. Runs with a temporary HOME, so your own git
# configuration is never touched. Needs network access to PyPI (the installer downloads the
# locked packages).
#
# Usage: tests/test-dev-setup.sh [package-dir]
#   package-dir defaults to dev-setup/; CI passes an unpacked release package instead.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
src=$(cd "${1:-$repo_root/dev-setup}" && pwd)

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
export HOME="$sandbox/home"
export GIT_CONFIG_NOSYSTEM=1
unset XDG_DATA_HOME GIT_DIR GIT_WORK_TREE GIT_CONFIG_GLOBAL
mkdir -p "$HOME"
git config --global user.name "Test"
git config --global user.email "test@example.invalid"
git config --global init.defaultBranch main

case "$(uname -s)" in
  Linux) install_dir="$HOME/.local/share/detect-secrets-setup" ;;
  Darwin) install_dir="$HOME/Library/Application Support/detect-secrets-setup" ;;
esac

passed=0
check() { # check <description> <command...>
  local what=$1; shift
  if "$@"; then
    passed=$((passed + 1)); echo "ok   $what"
  else
    echo "FAIL $what" >&2; exit 1
  fi
}
fails() { ! "$@"; }

# Fake credentials, built at run time so this file doesn't itself trip secret scanners.
fake_key="AKIA""IOSFODNN7""EXAMPLE"                         # AWS's documented example key id
fake_url="https://ci-bot:""n0t-a-real-t0ken""@registry.example.com/left-pad/-/left-pad-1.3.0.tgz"  # pragma: allowlist secret
integrity="sha512-XI5MPzVNApjAyhQzphX8BkmKsKUxD4LdyK24iZeQEGHHnuEnaG+XuN6HZMG0hGzAwG9KkWQ5wHbUo2zyc+lA4yQ=="  # pragma: allowlist secret

new_repo() {
  local dir=$1
  git init -q "$dir"
  echo "hello" > "$dir/README.md"
  git -C "$dir" add README.md
}
lock_with() { # lock_with <dir> <resolved-url>
  printf '{\n  "packages": {\n    "node_modules/left-pad": {\n      "resolved": "%s",\n      "integrity": "%s"\n    }\n  }\n}\n' \
    "$2" "$integrity" > "$1/package-lock.json"
}

echo "== dry run changes nothing"
"$src/install.sh" --dry-run > "$sandbox/dry.txt"
check "dry run leaves no install directory" test ! -e "$install_dir"
check "dry run leaves core.hooksPath unset" test -z "$(git config --global --get core.hooksPath || true)"

echo "== install"
"$src/install.sh"
check "tool installed at the locked version" \
  test "$("$HOME/.local/bin/detect-secrets" --version)" = "$(sed -n 's/^detect-secrets==\([^ ]*\).*/\1/p' "$src/requirements.lock")"
check "core.hooksPath points at the install" \
  test "$(git config --global --get core.hooksPath)" = "$install_dir/hooks"
check "shared settings copied" test -f "$install_dir/scan-settings.txt"

echo "== hook allows a clean commit and runs the repository's own hook"
repo="$sandbox/repo"
new_repo "$repo"
printf '#!/bin/sh\ntouch "%s/own-hook-ran"\n' "$sandbox" > "$repo/.git/hooks/pre-commit"
chmod 755 "$repo/.git/hooks/pre-commit"
check "clean commit succeeds" git -C "$repo" commit -q -m clean
check "repository's own pre-commit hook ran" test -e "$sandbox/own-hook-ran"

echo "== lock file checksums don't block a commit"
lock_with "$repo" "https://registry.npmjs.org/left-pad/-/left-pad-1.3.0.tgz"
git -C "$repo" add package-lock.json
check "commit with only checksums succeeds" git -C "$repo" commit -q -m lock

echo "== a credential inside a lock file is caught (detect-secrets alone would skip the file)"
lock_with "$repo" "$fake_url"
git -C "$repo" add package-lock.json
check "commit with a credential in a lock file is stopped" fails git -C "$repo" commit -q -m lock-secret
git -C "$repo" reset -q --hard HEAD

echo "== hook stops a commit with a secret"
printf 'aws_access_key_id = %s\n' "$fake_key" > "$repo/config.ini"
git -C "$repo" add config.ini
status=0
git -C "$repo" commit -q -m secret > "$sandbox/out.txt" 2>&1 || status=$?
check "commit with a secret is stopped" test "$status" -ne 0
check "output names the file" grep -q "config.ini" "$sandbox/out.txt"
check "output explains the next step" grep -q "revoke or rotate" "$sandbox/out.txt"
check "output never shows the secret value" fails grep -q "$fake_key" "$sandbox/out.txt"

echo "== a baseline audit lets the commit through"
(cd "$repo" && "$HOME/.local/bin/detect-secrets" scan > .secrets.baseline)
check "commit with the finding in the baseline succeeds" bash -c "cd '$repo' && git add .secrets.baseline config.ini && git commit -q -m baseline"

echo "== skip-origins: listed organizations aren't scanned"
printf 'github.com/example-archive/*\n' >> "$install_dir/skip-origins.txt"
oos="$sandbox/oos"
new_repo "$oos"
git -C "$oos" remote add origin "git@github.com:Example-Archive/legacy.git"
printf 'aws_access_key_id = %s\n' "$fake_key" > "$oos/config.ini"
git -C "$oos" add config.ini
check "skipped repository commit isn't scanned" git -C "$oos" commit -q -m skip

echo "== scan-repo reports findings without values"
status=0
"$src/scan-repo.sh" --no-verify "$repo" > "$sandbox/scan.txt" 2>&1 || status=$?
check "scan-repo exits 1 on findings" test "$status" -eq 1
check "scan-repo report names the file" grep -q "config.ini" "$sandbox/scan.txt"
check "scan-repo report never shows the secret value" fails grep -q "$fake_key" "$sandbox/scan.txt"
status=0
"$src/scan-repo.sh" --no-verify --json "$repo" > "$sandbox/scan.json" 2>/dev/null || status=$?
check "scan-repo --json is valid JSON" python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$sandbox/scan.json"
check "scan-repo refuses skipped repositories" fails "$src/scan-repo.sh" --no-verify "$oos"
check "scan-repo refuses to save a baseline inside the repository" \
  fails "$src/scan-repo.sh" --no-verify --save-baseline "$repo/out.json" "$repo"
"$src/scan-repo.sh" --no-verify --save-baseline "$sandbox/saved.json" "$repo" > /dev/null 2>&1 || true
check "scan-repo saves a baseline outside the repository" test -s "$sandbox/saved.json"
check "scan-repo left the repository unchanged" test -z "$(git -C "$repo" status --porcelain --untracked-files=all)"

echo "== reinstall keeps working"
"$src/install.sh" > /dev/null
check "reinstall keeps core.hooksPath" test "$(git config --global --get core.hooksPath)" = "$install_dir/hooks"
check "reinstall doesn't record its own hooks as the previous ones" test ! -e "$install_dir/previous-hooks-path"

echo "== uninstall restores git configuration"
"$src/uninstall.sh"
check "install directory removed" test ! -e "$install_dir"
check "core.hooksPath unset" test -z "$(git config --global --get core.hooksPath || true)"
check "command links removed" test ! -e "$HOME/.local/bin/detect-secrets"

echo "== an existing global hooks folder keeps running and is restored"
prev="$sandbox/prev-hooks"
mkdir -p "$prev"
printf '#!/bin/sh\ntouch "%s/prev-hook-ran"\n' "$sandbox" > "$prev/pre-commit"
chmod 755 "$prev/pre-commit"
git config --global core.hooksPath "$prev"
"$src/install.sh" > /dev/null
repo2="$sandbox/repo2"
new_repo "$repo2"
check "clean commit succeeds" git -C "$repo2" commit -q -m clean
check "previous global pre-commit hook ran" test -e "$sandbox/prev-hook-ran"
"$src/uninstall.sh" > /dev/null
check "previous core.hooksPath restored" test "$(git config --global --get core.hooksPath)" = "$prev"

echo ""
echo "All $passed checks passed."
