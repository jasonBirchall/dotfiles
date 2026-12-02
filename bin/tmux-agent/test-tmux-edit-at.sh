#!/bin/sh
# Tests for tmux-edit-at. tmux is a stub, so no popup opens and nvim never
# starts. Usage: ./test-tmux-edit-at.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
ea="$here/tmux-edit-at"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/tmux-edit-at-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)
stub="$tmp/stub"
mkdir -p "$stub/bin"

# ── Stub tmux: logs every call, one argument a line ───────────────
cat > "$stub/bin/tmux" <<EOF
#!/bin/sh
{ printf '%s\n' "\$@"; echo "--"; } >> "$stub/tmux.log"
exit 0
EOF
chmod +x "$stub/bin/tmux"
PATH="$stub/bin:$PATH"
HOME="$tmp/home"
export PATH HOME

# ── A repo with a file in it, and a home directory ────────────────
repo="$tmp/repo"
mkdir -p "$repo/nvim/lua" "$repo/sub dir" "$HOME/notes"
git -C "$repo" init -q
seq 1 40 > "$repo/nvim/lua/x.lua"
seq 1 40 > "$repo/Makefile"
seq 1 40 > "$HOME/notes/todo.md"

setup() { rm -f "$stub/tmux.log"; }

# edit <dir> <match>: sets RC.
edit() {
  "$ea" %1 "$1" "$2" > /dev/null 2>&1
  RC=$?
}

# The popup's command, as the one line the stub was given.
popup() {
  grep -q '^display-popup$' "$stub/tmux.log" 2> /dev/null || return 1
  tail -n 2 "$stub/tmux.log" | head -n 1
}
message() { grep -A3 '^display-message$' "$stub/tmux.log" 2> /dev/null | tail -n 1; }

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

# ── Cases ─────────────────────────────────────────────────────────
opens_the_file_at_the_line() {
  edit "$repo" "nvim/lua/x.lua:22"
  [ "$RC" -eq 0 ] || return 1
  [ "$(popup)" = "nvim '+call cursor(22, 1)' -- '$repo/nvim/lua/x.lua'" ]
}

a_column_is_used_when_there_is_one() {
  edit "$repo" "nvim/lua/x.lua:22:7"
  [ "$(popup)" = "nvim '+call cursor(22, 7)' -- '$repo/nvim/lua/x.lua'" ]
}

without_a_line_it_opens_at_the_top() {
  edit "$repo" "Makefile"
  [ "$(popup)" = "nvim '+call cursor(1, 1)' -- '$repo/Makefile'" ]
}

# Agents cite paths from the top of the repo, whichever folder the pane is in.
a_path_from_the_top_of_the_repo_is_found_from_a_subdirectory() {
  edit "$repo/nvim" "nvim/lua/x.lua:3"
  [ "$(popup)" = "nvim '+call cursor(3, 1)' -- '$repo/nvim/lua/x.lua'" ]
}

# git diff writes a/path and b/path.
a_diff_prefix_is_dropped_when_the_file_is_not_there_with_it() {
  edit "$repo" "b/nvim/lua/x.lua:3"
  [ "$(popup)" = "nvim '+call cursor(3, 1)' -- '$repo/nvim/lua/x.lua'" ]
}

absolute_and_home_paths_work() {
  edit "$repo" "$repo/Makefile:5"
  [ "$(popup)" = "nvim '+call cursor(5, 1)' -- '$repo/Makefile'" ] || return 1
  setup
  # shellcheck disable=SC2088 # the literal ~ is the point
  edit "$repo" "~/notes/todo.md:9"
  [ "$(popup)" = "nvim '+call cursor(9, 1)' -- '$HOME/notes/todo.md'" ]
}

a_pane_directory_with_a_space_in_it_is_fine() {
  seq 1 5 > "$repo/sub dir/a.txt"
  edit "$repo/sub dir" "a.txt:2"
  [ "$(popup)" = "nvim '+call cursor(2, 1)' -- '$repo/sub dir/a.txt'" ]
}

a_file_that_is_not_there_opens_nothing_and_says_so() {
  edit "$repo" "nvim/lua/gone.lua:22"
  [ "$RC" -eq 1 ] || return 1
  ! popup > /dev/null || return 1
  message | grep -q 'no such file: nvim/lua/gone.lua'
}

a_directory_is_not_opened() {
  edit "$repo" "nvim/lua"
  [ "$RC" -eq 1 ] || return 1
  ! popup > /dev/null
}

# The match is text from a pane, which anything may have printed, and it
# ends up in a command line.
a_match_with_anything_odd_in_it_is_refused() {
  # shellcheck disable=SC2016 # the unexpanded $(id) is the point
  for bad in 'x.lua;id' 'x.lua:1$(id)' "x'.lua" 'a b.lua' '-c:1' 'x.lua:1:2:3' ''; do
    edit "$repo" "$bad"
    [ "$RC" -eq 2 ] || return 1
  done
  ! popup > /dev/null
}

a_pane_directory_with_a_quote_in_it_is_refused() {
  mkdir -p "$tmp/it's"
  seq 1 5 > "$tmp/it's/a.txt"
  edit "$tmp/it's" "a.txt:2"
  [ "$RC" -eq 2 ] || return 1
  ! popup > /dev/null
}

for c in \
  opens_the_file_at_the_line \
  a_column_is_used_when_there_is_one \
  without_a_line_it_opens_at_the_top \
  a_path_from_the_top_of_the_repo_is_found_from_a_subdirectory \
  a_diff_prefix_is_dropped_when_the_file_is_not_there_with_it \
  absolute_and_home_paths_work \
  a_pane_directory_with_a_space_in_it_is_fine \
  a_file_that_is_not_there_opens_nothing_and_says_so \
  a_directory_is_not_opened \
  a_match_with_anything_odd_in_it_is_refused \
  a_pane_directory_with_a_quote_in_it_is_refused; do
  run_case "$c"
done

[ "$fails" -eq 0 ]
