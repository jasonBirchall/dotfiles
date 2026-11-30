#!/bin/sh
# Tests for second-opinion. tmux and review-split are both stubs, so nothing
# here opens a pane or calls Codex. Usage: ./test-second-opinion.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
so="$here/second-opinion"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/second-opinion-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)
stub="$tmp/stub"
mkdir -p "$stub/bin"

# ── Stub tmux ─────────────────────────────────────────────────────
# Answers from files in $stub: `origin` (the recorded pane), `alive` (present
# if that pane still exists), `session` (the session name). Logs every call.
cat > "$stub/bin/tmux" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$stub/tmux.log"
case \$1 in
  show-options) cat "$stub/origin" 2>/dev/null ;;
  display-message)
    case "\$*" in
      *session_name*) cat "$stub/session" 2>/dev/null ;;
      *) [ -e "$stub/alive" ] || exit 1 ;;
    esac ;;
esac
exit 0
EOF

# ── Stub review-split ─────────────────────────────────────────────
# Keeps the brief it was given, the pane it was told to split beside, and the
# directory it was run from.
cat > "$stub/review-split" <<EOF
#!/bin/sh
cp "\$1" "$stub/brief"
printf '%s\n' "\$TMUX_PANE" > "$stub/pane"
pwd -P > "$stub/cwd"
echo "%99 review-1-2 /tmp/findings.md"
EOF
chmod +x "$stub/bin/tmux" "$stub/review-split"

PATH="$stub/bin:$PATH"
SECOND_OPINION_REVIEW_SPLIT="$stub/review-split"
TMUX="/tmp/sock,1,0"
TMUX_PANE="%1"
export PATH SECOND_OPINION_REVIEW_SPLIT TMUX TMUX_PANE

# ── A repo to review ──────────────────────────────────────────────
repo="$tmp/repo"
mkdir -p "$repo/sub"
g() { git -C "$repo" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }
g init -q -b main
echo one > "$repo/sub/a.txt"
g add . && g commit -q -m "feat: add a"
g checkout -q -b feature
echo two >> "$repo/sub/a.txt"
g commit -q -am "fix: change a in the feature"
sha=$(g rev-parse HEAD)
g checkout -q main

setup() {
  rm -f "$stub/tmux.log" "$stub/brief" "$stub/pane" "$stub/cwd" "$stub/alive"
  echo "%7" > "$stub/origin"
  : > "$stub/alive"
  echo "lazygit-repo-123" > "$stub/session"
  g checkout -q main
  g reset -q --hard
  g clean -q -fd
}

# run <args...>: from a subdirectory of the repo; sets RC.
run() {
  (cd "$repo/sub" && "$so" "$@" > /dev/null 2>&1)
  RC=$?
}

fails=0
run_case() {
  setup
  if "$1"; then
    echo "ok   $1"
  else
    echo "FAIL: $1"
    fails=$((fails + 1))
  fi
}

has() { grep -q -F -- "$1" "$stub/brief"; }

# ── Cases ─────────────────────────────────────────────────────────
commit_brief_names_the_repo_and_the_commit() {
  run commit "$sha"
  [ "$RC" -eq 0 ] || return 1
  has "$repo" || return 1
  has "git show $sha" || return 1
  has "fix: change a in the feature" || return 1
  has "Do not edit, create or delete any file" || return 1
}

branch_brief_names_the_three_dot_range() {
  run branch main feature
  [ "$RC" -eq 0 ] || return 1
  has "git diff main...feature" || return 1
  has "git log main..feature"
}

# The checked-out branch against itself, say: there is nothing to send.
branch_with_no_changes_is_refused() {
  run branch main main
  [ "$RC" -eq 1 ] || return 1
  [ ! -e "$stub/brief" ]
}

changes_brief_covers_uncommitted_work() {
  echo three >> "$repo/sub/a.txt"
  echo new > "$repo/untracked.txt"
  run changes
  [ "$RC" -eq 0 ] || return 1
  has "git diff HEAD" || return 1
  has "untracked.txt"
}

changes_with_a_clean_tree_is_refused() {
  run changes
  [ "$RC" -eq 1 ] || return 1
  [ ! -e "$stub/brief" ]
}

review_runs_from_the_top_of_the_repo() {
  run commit "$sha"
  [ "$(cat "$stub/cwd")" = "$repo" ]
}

# From lazygit's popup the pane to split beside is the one underneath it,
# not lazygit's own.
splits_beside_the_pane_under_the_popup() {
  run commit "$sha"
  [ "$(cat "$stub/pane")" = "%7" ]
}

falls_back_to_own_pane_when_the_recorded_one_is_gone() {
  rm -f "$stub/alive"
  run commit "$sha"
  [ "$(cat "$stub/pane")" = "%1" ]
}

falls_back_to_own_pane_when_none_was_recorded() {
  : > "$stub/origin"
  run commit "$sha"
  [ "$(cat "$stub/pane")" = "%1" ]
}

# The split opens underneath the popup, so the popup is hidden to show it,
# with the same idle sweep that prefix + g schedules on a hide.
hides_the_lazygit_popup_afterwards() {
  run commit "$sha"
  grep -q '^detach-client' "$stub/tmux.log" || return 1
  grep -q 'lazygit-sweep 1790' "$stub/tmux.log"
}

leaves_an_ordinary_session_attached() {
  echo "work" > "$stub/session"
  run commit "$sha"
  [ "$RC" -eq 0 ] || return 1
  ! grep -q '^detach-client' "$stub/tmux.log"
}

unknown_commit_is_refused() {
  run commit deadbeefdeadbeef
  [ "$RC" -eq 2 ] || return 1
  [ ! -e "$stub/brief" ]
}

# A ref is only ever data: nothing in one is run or read as an option.
hostile_refs_are_refused_and_never_run() {
  # shellcheck disable=SC2016  # the unexpanded $( ) is the point
  run commit '$(touch '"$tmp"'/pwned)'
  [ "$RC" -eq 2 ] || return 1
  run commit "--output=$tmp/pwned"
  [ "$RC" -eq 2 ] || return 1
  run branch main '; touch '"$tmp"'/pwned'
  [ "$RC" -eq 2 ] || return 1
  [ ! -e "$tmp/pwned" ] && [ ! -e "$stub/brief" ]
}

outside_tmux_is_refused() {
  (cd "$repo" && env -u TMUX "$so" commit "$sha" > /dev/null 2>&1)
  RC=$?
  [ "$RC" -eq 2 ] || return 1
  [ ! -e "$stub/brief" ]
}

outside_a_repo_is_refused() {
  (cd "$tmp" && "$so" changes > /dev/null 2>&1)
  RC=$?
  [ "$RC" -eq 2 ] || return 1
  [ ! -e "$stub/brief" ]
}

bad_usage_is_refused() {
  run
  [ "$RC" -eq 2 ] || return 1
  run commit
  [ "$RC" -eq 2 ] || return 1
  run nonsense x
  [ "$RC" -eq 2 ]
}

for c in \
  commit_brief_names_the_repo_and_the_commit \
  branch_brief_names_the_three_dot_range \
  branch_with_no_changes_is_refused \
  changes_brief_covers_uncommitted_work \
  changes_with_a_clean_tree_is_refused \
  review_runs_from_the_top_of_the_repo \
  splits_beside_the_pane_under_the_popup \
  falls_back_to_own_pane_when_the_recorded_one_is_gone \
  falls_back_to_own_pane_when_none_was_recorded \
  hides_the_lazygit_popup_afterwards \
  leaves_an_ordinary_session_attached \
  unknown_commit_is_refused \
  hostile_refs_are_refused_and_never_run \
  outside_tmux_is_refused \
  outside_a_repo_is_refused \
  bad_usage_is_refused; do
  run_case "$c"
done

[ "$fails" -eq 0 ]
