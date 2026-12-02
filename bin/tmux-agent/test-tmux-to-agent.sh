#!/bin/sh
# Tests for tmux-to-agent. tmux is a stub, so nothing here touches a real
# pane. Usage: ./test-tmux-to-agent.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
ta="$here/tmux-to-agent"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/tmux-to-agent-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)
stub="$tmp/stub"
mkdir -p "$stub/bin"

# ── Stub tmux ─────────────────────────────────────────────────────
# Answers from files in $stub: `panes` (the pane ids in the window, one a
# line) and `bracket` (what a pane says when asked whether it is taking
# bracketed paste). Logs every call, and keeps what load-buffer was fed.
cat > "$stub/bin/tmux" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$stub/tmux.log"
case \$1 in
  list-panes) cat "$stub/panes" ;;
  load-buffer) cat > "$stub/loaded" ;;
  display-message)
    case "\$*" in
      *bracket_paste_flag*) cat "$stub/bracket" ;;
    esac ;;
esac
exit 0
EOF
chmod +x "$stub/bin/tmux"
PATH="$stub/bin:$PATH"
export PATH

setup() {
  rm -f "$stub/tmux.log" "$stub/loaded"
  printf '%%1\n%%2\n' > "$stub/panes"
  echo 1 > "$stub/bracket"
}

# send <text> <args...>: sets RC.
send() {
  text=$1
  shift
  printf '%s' "$text" | "$ta" "$@" > /dev/null 2>&1
  RC=$?
}

logged() { grep -q -- "$1" "$stub/tmux.log" 2> /dev/null; }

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
pastes_into_the_only_other_pane_bracketed() {
  send "FAILED test_x" %1
  [ "$RC" -eq 0 ] || return 1
  logged '^paste-buffer -d -p -b to-agent-[0-9]* -t %2$'
}

# The newline keeps a second paste from running on from the first; inside a
# bracketed paste it is only a line break.
the_text_arrives_whole_with_one_newline_on_the_end() {
  send "line one
line two" %1
  [ "$(cat "$stub/loaded")" = "line one
line two" ] || return 1
  [ "$(wc -l < "$stub/loaded" | tr -d ' ')" = 2 ]
}

never_presses_enter() {
  send "FAILED test_x" %1
  ! logged '^send-keys'
}

moves_to_the_agent_pane_afterwards() {
  send "FAILED test_x" %1
  logged '^select-pane -t %2$'
}

# Without bracketed paste tmux turns every newline into Enter, and whatever
# is in the pane would run the text line by line.
a_pane_not_taking_bracketed_paste_is_never_pasted_into() {
  echo 0 > "$stub/bracket"
  send "rm -rf x" %1
  [ "$RC" -eq 1 ] || return 1
  ! logged '^paste-buffer' || return 1
  logged '^delete-buffer -b to-agent-' || return 1
  logged '^display-message.*bracketed paste'
}

with_no_other_pane_nothing_is_sent() {
  echo '%1' > "$stub/panes"
  send "FAILED test_x" %1
  [ "$RC" -eq 1 ] || return 1
  ! logged '^paste-buffer' || return 1
  ! logged '^load-buffer' || return 1
  logged '^display-message.*no other pane'
}

with_several_other_panes_it_asks_which() {
  printf '%%1\n%%2\n%%3\n' > "$stub/panes"
  send "FAILED test_x" %1
  [ "$RC" -eq 0 ] || return 1
  ! logged '^paste-buffer' || return 1
  logged '^display-panes -d 0 -t %1 .*--paste to-agent-[0-9]* '
}

the_chosen_pane_gets_the_waiting_text() {
  "$ta" --paste to-agent-42 %3 > /dev/null 2>&1 || return 1
  logged '^paste-buffer -d -p -b to-agent-42 -t %3$' || return 1
  ! logged '^load-buffer'
}

nothing_selected_sends_nothing() {
  send "" %1
  [ "$RC" -eq 1 ] || return 1
  ! logged '^load-buffer' || return 1
  ! logged '^paste-buffer'
}

# The arguments come from a key binding and end up in tmux commands.
only_takes_pane_ids_and_its_own_buffer_names() {
  for bad in "" "1" "%1;id" "%1 %2" "-t"; do
    send "x" "$bad"
    [ "$RC" -eq 2 ] || return 1
  done
  "$ta" --paste "other-buffer" %3 > /dev/null 2>&1
  [ $? -eq 2 ] || return 1
  "$ta" --paste to-agent-42 "%3;id" > /dev/null 2>&1
  [ $? -eq 2 ] || return 1
  [ ! -e "$stub/tmux.log" ]
}

for c in \
  pastes_into_the_only_other_pane_bracketed \
  the_text_arrives_whole_with_one_newline_on_the_end \
  never_presses_enter \
  moves_to_the_agent_pane_afterwards \
  a_pane_not_taking_bracketed_paste_is_never_pasted_into \
  with_no_other_pane_nothing_is_sent \
  with_several_other_panes_it_asks_which \
  the_chosen_pane_gets_the_waiting_text \
  nothing_selected_sends_nothing \
  only_takes_pane_ids_and_its_own_buffer_names; do
  run_case "$c"
done

[ "$fails" -eq 0 ]
