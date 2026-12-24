#!/bin/sh
# Runs every unit test suite in the repository and says which ones failed.
# These are the suites that stub what they touch, so they need no sudo, no
# auditd and no activation, and run the same on macOS, Fedora and Ubuntu.
#
# Suites are found by name, not listed, so a new one is run without anyone
# remembering to add it here:
#   test-*.sh    a shell suite beside the script it tests
#   _test-*.sh   the same, in detection/tests/, where the underscore keeps
#                detection/run-tests.sh from firing it as a live trigger
#   *_test.lua   a headless Neovim suite
# The live triggers in detection/tests/ match none of these; they need auditd
# and belong to `make sigma-test`.
#
# Nothing is left out. modules/test-shell-prompt.sh needs more than the rest
# (a Nix evaluation of this host's Home Manager configuration, python3, and
# ble.sh in the Nix store), and a host without those fails here on purpose: a
# suite that skips itself looks the same as one that passed.
#
# Usage: ./run-test-suites.sh
set -u

repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo" || exit 1

# Asked of git, tracked and untracked alike, so that ignored copies of the
# repository (.claude/worktrees/) and virtualenvs are not searched.
suites=$(git ls-files --cached --others --exclude-standard -- \
  ':(glob)**/test-*.sh' ':(glob)**/_test-*.sh' ':(glob)**/*_test.lua' | sort) || exit 1

ran=0
failed=""
while IFS= read -r suite; do
  # Tracked but deleted in the working tree: there is nothing to run.
  [ -e "$suite" ] || continue
  ran=$((ran + 1))
  echo "=== $suite"
  # stdin is the list being read, so each suite gets /dev/null in its place.
  case $suite in
    *.lua) nvim --headless -u NONE -l "$suite" </dev/null ;;
    *) "./$suite" </dev/null ;;
  esac
  status=$?
  if [ "$status" -ne 0 ]; then
    echo "=== $suite FAILED (exit $status)"
    failed="$failed
  $suite"
  fi
  echo
done <<EOF
$suites
EOF

# Finding nothing means the search is broken, not that everything passed.
if [ "$ran" -eq 0 ]; then
  echo "FAIL: no test suites found under $repo" >&2
  exit 1
fi

if [ -n "$failed" ]; then
  echo "FAIL: these suites failed (of $ran run):$failed" >&2
  exit 1
fi
echo "All $ran test suites passed."
