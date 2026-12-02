#!/bin/sh
# Tests for tmux-cheatsheet. tmux and fzf are stubbed, so nothing here touches
# a real tmux server. Usage: ./test-tmux-cheatsheet.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
cs="$here/tmux-cheatsheet"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/tmux-cheatsheet-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)
stub="$tmp/stub"
mkdir -p "$stub/bin"

# ── Stub tmux and fzf ─────────────────────────────────────────────
cat >"$stub/bin/tmux" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$stub/tmux.log"
case \$1 in
  show-options)
    cat "$stub/prefix"
    ;;
  display-message)
    cat "$stub/in_mode"
    ;;
  list-keys)
    case "\$*" in
      *"-N -T prefix"*)       cat "$stub/notes_prefix" ;;
      *"-N -T root"*)         cat "$stub/notes_root" ;;
      *"-N -T copy-mode-vi"*) cat "$stub/notes_copy" ;;
      *"-T prefix C-s"*)      cat "$stub/resurrect" ;;
      *"-T root C-h"*)        cat "$stub/vim_nav" ;;
    esac
    ;;
esac
exit 0
EOF
chmod +x "$stub/bin/tmux"

cat >"$stub/bin/fzf" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >"$stub/fzf.args"
cat >"$stub/fzf.in"
exit 130
EOF
chmod +x "$stub/bin/fzf"

PATH="$stub/bin:$PATH"
export PATH

setup() {
  rm -f "$stub/tmux.log" "$stub/fzf.args" "$stub/fzf.in"
  echo "C-a" >"$stub/prefix"
  echo "0" >"$stub/in_mode"
  cat >"$stub/notes_prefix" <<'EOF'
g         Toggle persistent lazygit popup
e         Open pane scrollback in nvim
EOF
  cat >"$stub/notes_root" <<'EOF'
M-h       Select pane left
MouseDown1Pane   Select pane on click
WheelUpPane      Scroll up with mouse
EOF
  cat >"$stub/notes_copy" <<'EOF'
Y         Copy line N or range N-M
a         Send selection to the agent pane
DoubleClick1Pane Select word on double click
EOF
  echo "bind-key -T prefix C-s run-shell ~/.tmux/plugins/tmux-resurrect/scripts/save.sh" >"$stub/resurrect"
  echo "bind-key -T root C-h if-shell is_vim send-keys select-pane -L" >"$stub/vim_nav"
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
fails_cleanly_outside_tmux() {
  out=$(TMUX="" "$cs" --dump 2>&1)
  rc=$?
  [ "$rc" -eq 1 ] && printf '%s' "$out" | grep -q 'run inside tmux'
}

rejects_bad_arguments() {
  TMUX=/tmp/sock,1,0 "$cs" --bogus >/dev/null 2>&1
  [ $? -eq 2 ] || return 1
  TMUX=/tmp/sock,1,0 "$cs" --dump extra >/dev/null 2>&1
  [ $? -eq 2 ]
}

formats_prefix_root_and_copy_tables_and_drops_mouse() {
  out=$(TMUX=/tmp/sock,1,0 "$cs" --dump) || return 1
  printf '%s\n' "$out" | grep -q '^C-a g                   Toggle persistent lazygit popup$' || return 1
  printf '%s\n' "$out" | grep -q '^M-h                     Select pane left$' || return 1
  printf '%s\n' "$out" | grep -q '^\[copy\] Y                Copy line N or range N-M$' || return 1
  ! printf '%s\n' "$out" | grep -qE 'Mouse|Wheel|DoubleClick'
}

puts_prefix_first_outside_copy_mode() {
  first=$(TMUX=/tmp/sock,1,0 "$cs" --dump | head -n 1) || return 1
  printf '%s\n' "$first" | grep -q '^C-a '
}

puts_copy_mode_first_when_pane_is_in_copy_mode() {
  echo "1" >"$stub/in_mode"
  first=$(TMUX=/tmp/sock,1,0 "$cs" --dump | head -n 1) || return 1
  printf '%s\n' "$first" | grep -q '^\[copy\] '
}

includes_plugin_bindings_only_when_present() {
  out=$(TMUX=/tmp/sock,1,0 "$cs" --dump) || return 1
  printf '%s\n' "$out" | grep -q 'Save session (resurrect)' || return 1
  printf '%s\n' "$out" | grep -q 'Select pane left/down/up (tmux + nvim)' || return 1

  : >"$stub/resurrect"
  : >"$stub/vim_nav"
  out=$(TMUX=/tmp/sock,1,0 "$cs" --dump) || return 1
  ! printf '%s\n' "$out" | grep -q 'resurrect' || return 1
  ! printf '%s\n' "$out" | grep -q 'tmux + nvim'
}

interactive_mode_feeds_fzf_and_ignores_esc_exit() {
  TMUX=/tmp/sock,1,0 "$cs" || return 1
  grep -q 'Toggle persistent lazygit popup' "$stub/fzf.in" || return 1
  grep -q -- '--ansi' "$stub/fzf.args" || return 1
  grep -q -- 'prefix is C-a' "$stub/fzf.args"
}

for c in \
  fails_cleanly_outside_tmux \
  rejects_bad_arguments \
  formats_prefix_root_and_copy_tables_and_drops_mouse \
  puts_prefix_first_outside_copy_mode \
  puts_copy_mode_first_when_pane_is_in_copy_mode \
  includes_plugin_bindings_only_when_present \
  interactive_mode_feeds_fzf_and_ignores_esc_exit; do
  run_case "$c"
done

[ "$fails" -eq 0 ]
