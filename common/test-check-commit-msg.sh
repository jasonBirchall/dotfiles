#!/bin/sh
# Tests for check-commit-msg.sh. Each case writes a message file to a
# temporary directory and hands it to the script the way the commit-msg hook
# does, so no commit is made and no repository is touched.
# Usage: ./test-check-commit-msg.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/check-commit-msg.sh"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/check-commit-msg-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

# run <message>: sets RC, leaves what the script said in $tmp/out and $tmp/err.
run() {
  printf '%s\n' "$1" >"$tmp/msg"
  "$script" "$tmp/msg" >"$tmp/out" 2>"$tmp/err"
  RC=$?
}

fails=0

accepts() {
  run "$1"
  if [ "$RC" -eq 0 ]; then
    echo "ok   accepts: $1"
  else
    echo "FAIL: should accept (exit $RC): $1"
    fails=$((fails + 1))
  fi
}

# Exactly 1: a usage or read error exits 2, and must not pass for a rejection.
rejects() {
  run "$1"
  if [ "$RC" -eq 1 ]; then
    echo "ok   rejects: $1"
  else
    echo "FAIL: should reject (exit $RC): $1"
    fails=$((fails + 1))
  fi
}

run_case() {
  if "$1"; then
    echo "ok   $1"
  else
    echo "FAIL: $1"
    fails=$((fails + 1))
  fi
}

# ── Conventional subjects, as the history writes them ─────────────
accepts 'fix(lint): make the hooks pass on a clean checkout'
accepts 'feat: lazygit popup, delta diffs and diffview review'
accepts 'docs(readme): point the local-config opt-out at modules/dotfiles.nix'
accepts 'revert(packages): remove gcx and mzcld'
accepts 'chore(flake): update home-manager and nixpkgs locks'
accepts 'feat(podman-&-sops): add both to the home manager config'
accepts 'feat(lazygit): make Diffview quit the review with q or :q'
accepts 'feat(tmux): 256 colours in every pane'
accepts 'feat(api)!: drop the old flag'
accepts 'refactor!: rename every target'
for type in build bump chore ci docs feat fix perf refactor revert style test; do
  accepts "$type: say what changed"
done

# ── Subjects Git and GitHub write themselves ──────────────────────
accepts 'fix(suricata): gate the user units on ac power (#14)'
accepts 'Merge pull request #9 from jasonBirchall/fm/dotfiles-readme-optout-para'
accepts "Merge branch 'mac-m1' of github.com:jasonBirchall/dotfiles into mac-m1"
accepts "Merge remote-tracking branch 'origin/main' into topic"
accepts 'Merge ubuntu-support into main'
accepts 'Revert "feat(packages): add gcx and mzcld for yardstick access"'
accepts 'Reapply "feat(packages): add gcx and mzcld for yardstick access"'
accepts 'fixup! fix(lint): make the hooks pass on a clean checkout'
accepts 'squash! fix(lint): make the hooks pass on a clean checkout'
accepts 'amend! fix(lint): make the hooks pass on a clean checkout'

# ── Subjects that are not conventional commits ────────────────────
rejects 'Update the flake lock file'
rejects 'document a few more gotchas'
rejects ':sparkles: Add a connection checker script'
rejects 'feat: Add a thing'
rejects 'feat(tmux): Add a thing'
rejects 'Feat: add a thing'
rejects 'FIX(lint): add a thing'
rejects 'feature: add a thing'
rejects 'wip: add a thing'
rejects 'feat:add a thing'
rejects 'feat:  add a thing'
rejects 'feat : add a thing'
rejects 'feat (tmux): add a thing'
rejects 'feat(): add a thing'
rejects 'feat(tmux: add a thing'
rejects 'feat(tmux):'
rejects 'feat: '
rejects 'feat'
rejects ' feat: add a thing'
rejects 'git -feat: displaylink for the dell d6000 dock'
rejects 'fix(lint) make the hooks pass'
# The generated forms are matched from the start of the line and in full.
rejects 'Merged the branch'
rejects 'Revert the last change'
rejects 'revert "feat: add a thing"'
rejects 'fixup: add a thing'
rejects 'please Merge branch main'

# ── The rest of the message file ──────────────────────────────────
the_body_is_not_checked() {
  run 'fix(lint): make the hooks pass

Not A Conventional Line
Signed-off-by: Someone <someone@example.com>'
  [ "$RC" -eq 0 ]
}

a_good_body_does_not_rescue_a_bad_subject() {
  run 'Make the hooks pass

fix(lint): make the hooks pass'
  [ "$RC" -eq 1 ]
}

# What the editor is given: Git removes the comment lines afterwards, so the
# subject is the first line that is not one.
comment_and_blank_lines_before_the_subject_are_skipped() {
  run '
# A line from a commit template.

fix(lint): make the hooks pass
# Please enter the commit message for your changes.'
  [ "$RC" -eq 0 ]
}

a_bad_subject_after_comment_lines_is_rejected() {
  run '# A line from a commit template.
Make the hooks pass'
  [ "$RC" -eq 1 ]
}

# Fails closed: with -m Git keeps a line starting with '#', so a message that
# is nothing but such lines must not slip through as "empty".
a_message_with_no_subject_is_rejected() {
  run '# Please enter the commit message for your changes.
#	modified:   Makefile'
  [ "$RC" -eq 1 ] || return 1
  : >"$tmp/msg"
  "$script" "$tmp/msg" >"$tmp/out" 2>"$tmp/err"
  [ $? -eq 1 ]
}

a_subject_without_a_final_newline_is_read() {
  printf 'fix(lint): make the hooks pass' >"$tmp/msg"
  "$script" "$tmp/msg" >/dev/null 2>&1 || return 1
  printf 'Make the hooks pass' >"$tmp/msg"
  "$script" "$tmp/msg" >/dev/null 2>&1
  [ $? -eq 1 ]
}

a_rejection_quotes_the_subject_and_shows_the_format() {
  run 'Update the flake lock file'
  [ "$RC" -eq 1 ] || return 1
  [ ! -s "$tmp/out" ] || return 1
  grep -qF 'Update the flake lock file' "$tmp/err" || return 1
  grep -qF 'type(scope): lower-case summary' "$tmp/err"
}

an_accepted_message_prints_nothing() {
  run 'fix(lint): make the hooks pass'
  [ "$RC" -eq 0 ] && [ ! -s "$tmp/out" ] && [ ! -s "$tmp/err" ]
}

the_message_file_is_left_as_it_was() {
  run 'Update the flake lock file'
  [ "$(cat "$tmp/msg")" = 'Update the flake lock file' ]
}

# A subject is data: nothing in it is expanded, globbed or run.
a_subject_is_never_expanded_or_run() {
  # shellcheck disable=SC2016 # the literal text is the point
  run 'feat: add $(touch '"$tmp"'/ran) `touch '"$tmp"'/ran` * -n'
  [ "$RC" -eq 0 ] && [ ! -e "$tmp/ran" ]
}

a_missing_message_file_is_an_error_not_a_pass() {
  "$script" "$tmp/no-such-file" >"$tmp/out" 2>"$tmp/err"
  [ $? -eq 2 ] || return 1
  "$script" >"$tmp/out" 2>"$tmp/err"
  [ $? -eq 2 ]
}

run_case the_body_is_not_checked
run_case a_good_body_does_not_rescue_a_bad_subject
run_case comment_and_blank_lines_before_the_subject_are_skipped
run_case a_bad_subject_after_comment_lines_is_rejected
run_case a_message_with_no_subject_is_rejected
run_case a_subject_without_a_final_newline_is_read
run_case a_rejection_quotes_the_subject_and_shows_the_format
run_case an_accepted_message_prints_nothing
run_case the_message_file_is_left_as_it_was
run_case a_subject_is_never_expanded_or_run
run_case a_missing_message_file_is_an_error_not_a_pass

if [ "$fails" -gt 0 ]; then
  echo "FAIL: $fails case(s) failed" >&2
  exit 1
fi
echo "All cases passed."
