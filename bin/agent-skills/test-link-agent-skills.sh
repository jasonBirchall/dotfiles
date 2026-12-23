#!/bin/sh
# Tests for link-agent-skills. Everything happens in a temporary directory:
# no real skill folder is read or written. Usage: ./test-link-agent-skills.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
las="$here/link-agent-skills"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/link-agent-skills-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)

src="$tmp/source"
dst="$tmp/target"

# skill <dir>: a folder a tool would load as a skill.
skill() {
  mkdir -p "$1"
  echo "skill" >"$1/SKILL.md"
}

setup() {
  rm -rf "$src" "$dst" "$tmp/elsewhere" "$tmp/err"
  skill "$src/diagnose"
  skill "$src/tdd"
}

# link [args]: sets RC, leaves what the script said in $tmp/err.
link() {
  "$las" "$@" >/dev/null 2>"$tmp/err"
  RC=$?
}

# What a symlink names, or nothing when the path is not a symlink.
points_at() {
  [ -L "$1" ] || return 0
  readlink "$1"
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

# ── Cases ─────────────────────────────────────────────────────────
every_skill_in_the_source_is_linked() {
  mkdir -p "$dst"
  link "$src" "$dst"
  [ "$RC" -eq 0 ] || return 1
  [ "$(points_at "$dst/diagnose")" = "$src/diagnose" ] || return 1
  [ "$(points_at "$dst/tdd")" = "$src/tdd" ]
}

the_target_is_made_when_it_is_not_there() {
  link "$src" "$dst/deeper"
  [ "$RC" -eq 0 ] || return 1
  [ "$(points_at "$dst/deeper/tdd")" = "$src/tdd" ]
}

# The folder Claude syncs skills down into sits beside the personal ones and
# holds skills two levels further in. None of that is a personal skill.
a_folder_that_is_not_itself_a_skill_is_not_linked() {
  skill "$src/synced/bucket/docx"
  skill "$src/.trash/old"
  mkdir -p "$src/notes"
  link "$src" "$dst"
  [ "$RC" -eq 0 ] || return 1
  [ ! -e "$dst/synced" ] && [ ! -L "$dst/synced" ] || return 1
  [ ! -e "$dst/.trash" ] && [ ! -L "$dst/.trash" ] || return 1
  [ ! -e "$dst/notes" ] && [ ! -L "$dst/notes" ]
}

a_skill_name_with_a_space_in_it_is_linked() {
  skill "$src/two words"
  link "$src" "$dst"
  [ "$(points_at "$dst/two words")" = "$src/two words" ]
}

a_skill_something_else_installed_is_left_alone_and_reported() {
  skill "$dst/tdd"
  echo "theirs" >"$dst/tdd/SKILL.md"
  link "$src" "$dst"
  [ "$RC" -eq 0 ] || return 1
  [ ! -L "$dst/tdd" ] || return 1
  [ "$(cat "$dst/tdd/SKILL.md")" = "theirs" ] || return 1
  grep -q "tdd" "$tmp/err" || return 1
  # The clash does not stop the others.
  [ "$(points_at "$dst/diagnose")" = "$src/diagnose" ]
}

a_link_to_somewhere_else_is_left_alone_and_reported() {
  skill "$tmp/elsewhere/tdd"
  mkdir -p "$dst"
  ln -s "$tmp/elsewhere/tdd" "$dst/tdd"
  link "$src" "$dst"
  [ "$RC" -eq 0 ] || return 1
  [ "$(points_at "$dst/tdd")" = "$tmp/elsewhere/tdd" ] || return 1
  grep -q "tdd" "$tmp/err"
}

a_link_to_a_skill_that_has_gone_is_removed() {
  link "$src" "$dst"
  rm -rf "$src/tdd"
  link "$src" "$dst"
  [ "$RC" -eq 0 ] || return 1
  [ ! -e "$dst/tdd" ] && [ ! -L "$dst/tdd" ] || return 1
  [ "$(points_at "$dst/diagnose")" = "$src/diagnose" ]
}

# Codex keeps its own skills in .system inside the same folder, and other
# installers may leave links of their own, working or not.
what_this_script_did_not_put_there_survives() {
  skill "$dst/.system/imagegen"
  skill "$dst/theirs"
  ln -s "$tmp/elsewhere/gone" "$dst/dangling"
  link "$src" "$dst"
  rm -rf "$src/tdd"
  link "$src" "$dst"
  [ "$RC" -eq 0 ] || return 1
  [ -f "$dst/.system/imagegen/SKILL.md" ] || return 1
  [ -f "$dst/theirs/SKILL.md" ] && [ ! -L "$dst/theirs" ] || return 1
  [ "$(points_at "$dst/dangling")" = "$tmp/elsewhere/gone" ]
}

a_second_run_changes_nothing() {
  link "$src" "$dst"
  before=$(ls -la "$dst")
  link "$src" "$dst"
  [ "$RC" -eq 0 ] || return 1
  [ "$(ls -la "$dst")" = "$before" ] || return 1
  [ ! -s "$tmp/err" ]
}

# The source is a private repo that may not be cloned yet, or sit on a disk
# that is not mounted. Neither should take away links that worked yesterday,
# nor fail the Home Manager activation this runs in.
a_missing_source_changes_nothing_and_says_so() {
  link "$src" "$dst"
  mv "$src" "$tmp/elsewhere"
  link "$src" "$dst"
  [ "$RC" -eq 0 ] || return 1
  [ "$(points_at "$dst/tdd")" = "$src/tdd" ] || return 1
  [ -s "$tmp/err" ]
}

# Unlike a missing source, this is not a state the machine is expected to be
# in, so it is an error and Home Manager stops to show it.
a_target_that_cannot_be_made_is_an_error() {
  echo "a file where the folder should be" >"$dst"
  link "$src" "$dst"
  [ "$RC" -eq 1 ] || return 1
  [ -s "$tmp/err" ]
}

a_trailing_slash_on_the_source_links_the_same_paths() {
  link "$src/" "$dst/"
  [ "$RC" -eq 0 ] || return 1
  [ "$(points_at "$dst/tdd")" = "$src/tdd" ] || return 1
  rm -rf "$src/tdd"
  link "$src/" "$dst/"
  [ ! -L "$dst/tdd" ]
}

# A link made from a relative source would resolve against the target folder
# and point nowhere.
a_relative_path_is_refused() {
  mkdir -p "$dst"
  (cd "$tmp" && "$las" source "$dst" >/dev/null 2>&1)
  [ $? -eq 2 ] || return 1
  (cd "$tmp" && "$las" "$src" target >/dev/null 2>&1)
  [ $? -eq 2 ] || return 1
  [ -z "$(ls -A "$dst")" ]
}

the_wrong_number_of_arguments_is_a_usage_error() {
  link "$src"
  [ "$RC" -eq 2 ] || return 1
  link "$src" "$dst" extra
  [ "$RC" -eq 2 ] || return 1
  [ ! -e "$dst" ]
}

for c in \
  every_skill_in_the_source_is_linked \
  the_target_is_made_when_it_is_not_there \
  a_folder_that_is_not_itself_a_skill_is_not_linked \
  a_skill_name_with_a_space_in_it_is_linked \
  a_skill_something_else_installed_is_left_alone_and_reported \
  a_link_to_somewhere_else_is_left_alone_and_reported \
  a_link_to_a_skill_that_has_gone_is_removed \
  what_this_script_did_not_put_there_survives \
  a_second_run_changes_nothing \
  a_missing_source_changes_nothing_and_says_so \
  a_target_that_cannot_be_made_is_an_error \
  a_trailing_slash_on_the_source_links_the_same_paths \
  a_relative_path_is_refused \
  the_wrong_number_of_arguments_is_a_usage_error; do
  run_case "$c"
done

[ "$fails" -eq 0 ]
