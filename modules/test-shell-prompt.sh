#!/bin/sh
# Tests for the Bash prompt built in shell.nix: a Git branch name is shown as
# written and never expanded. Bash expands a prompt string each time it draws
# it, so a branch called $(...) would otherwise run as the shell user in any
# checkout they cd into.
#
# The Bash under test is the text Home Manager generates, taken with a
# non-activating `nix eval`, and run as a real interactive shell: once plain,
# once with ble.sh attached (ble.sh expands the prompt with its own code, so
# plain Bash passing proves nothing about it).
#
# Usage: ./test-shell-prompt.sh
#   HM_CONFIG=name   homeConfiguration to evaluate (default <user>-<distro>)
#   TEST_BASH=path   Bash to run it in (default the Nix profile's, then PATH's)
set -u

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)

attr=${HM_CONFIG:-$(id -un)-$(bash "$repo/common/detect-distro.sh")}

bash_bin=${TEST_BASH:-}
if [ -z "$bash_bin" ]; then
  if [ -x "$HOME/.nix-profile/bin/bash" ]; then
    bash_bin=$HOME/.nix-profile/bin/bash
  else
    bash_bin=$(command -v bash)
  fi
fi
# The generated file uses `[[ -v ]]` (Home Manager's own bash-completion
# guard), which Bash before 4.2 cannot even parse. macOS ships 3.2 as
# /bin/bash; it never loads this config, so it is not a shell worth testing.
if ! "$bash_bin" -c '[[ -v BASH_VERSION ]]' 2>/dev/null; then
  echo "FAIL: $bash_bin cannot parse the generated config (needs Bash 4.2 or newer); set TEST_BASH" >&2
  exit 1
fi
echo "config: $attr"
echo "bash:   $bash_bin ($("$bash_bin" --version | sed 1q))"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/shell-prompt-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)
# ble.sh keeps its cache under ~/.cache and gives up without one.
mkdir -p "$tmp/home/.cache" "$tmp/stub"

hm_text() {
  nix eval --raw "$repo#homeConfigurations.\"$attr\".config.programs.bash.$1"
}
if ! hm_text initExtra >"$tmp/rc-plain" || ! hm_text bashrcExtra >"$tmp/blesh-line"; then
  echo "FAIL: could not evaluate homeConfigurations.$attr" >&2
  exit 1
fi
# Home Manager writes bashrcExtra (which sources ble.sh) ahead of initExtra.
cat "$tmp/blesh-line" "$tmp/rc-plain" >"$tmp/rc-ble"

# Git refuses a backslash in a ref name, so that case is fed through a stub:
# the prompt must not lean on Git's rules for its own safety.
cat >"$tmp/stub/git" <<EOF
#!/bin/sh
[ "\$1" = symbolic-ref ] && cat "$tmp/stub/branch"
EOF
chmod +x "$tmp/stub/git"

# Types the given lines into a program on a pseudo-terminal, each one after a
# prompt has been drawn. ble.sh will not attach without a terminal.
cat >"$tmp/drive.py" <<'EOF'
import fcntl
import os
import pty
import select
import signal
import struct
import sys
import termios
import time

out_path, count = sys.argv[1], int(sys.argv[2])
lines, argv = sys.argv[3 : 3 + count], sys.argv[3 + count :]
pid, fd = pty.fork()
if pid == 0:
    os.execvp(argv[0], argv)
# Wide enough that no prompt wraps and splits the text being looked for.
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 50, 250, 0, 0))
deadline = time.time() + 120
seen = b""
with open(out_path, "wb") as out:
    while True:
        if time.time() > deadline:
            os.kill(pid, signal.SIGKILL)
            break
        if not select.select([fd], [], [], 0.5)[0]:
            # Type only once the prompt has gone quiet: ble.sh redraws it
            # while a command is still running, and a line typed then is
            # run before the next prompt is ever drawn.
            if lines and b" $ " in seen:
                seen = b""
                os.write(fd, lines.pop(0).encode() + b"\r")
            continue
        try:
            data = os.read(fd, 65536)
        except OSError:
            break
        if not data:
            break
        out.write(data)
        seen += data
os.waitpid(pid, 0)
EOF

esc=$(printf '\033')

# start_shell DIR LINE...: an interactive shell in DIR that is typed LINEs.
# Everything it prints, prompts included, lands in $tmp/out.
start_shell() {
  dir=$1
  shift
  rm -f "$tmp/out"
  set -- "$@" exit
  if [ "$mode" = ble ]; then
    (cd "$dir" && env -i HOME="$tmp/home" PATH="$path" TERM=xterm-256color \
      HISTFILE="$tmp/home/hist" CANARY=expanded \
      python3 -I "$tmp/drive.py" "$tmp/out" "$#" "$@" \
      "$bash_bin" --noprofile --rcfile "$tmp/rc-ble" -i)
  else
    (cd "$dir" && printf '%s\n' "$@" |
      env -i HOME="$tmp/home" PATH="$path" TERM=xterm-256color \
        HISTFILE="$tmp/home/hist" CANARY=expanded \
        "$bash_bin" --noprofile --rcfile "$tmp/rc-plain" -i >"$tmp/out" 2>&1)
  fi
}

# checkout NAME: a repository in $work whose HEAD is the branch NAME.
checkout() {
  git -C "$work" init -q && git -C "$work" symbolic-ref HEAD "refs/heads/$1"
}

# shown TEXT: TEXT appears in a prompt exactly, between the colour codes.
shown() {
  LC_ALL=C grep -F -q -e "m$1$esc" "$tmp/out"
}

# ── Cases ─────────────────────────────────────────────────────────
# $(...) and the backticks would each leave a file called pwned in $work.
command_substitution_in_branch_is_not_run() {
  # shellcheck disable=SC2016  # the name must reach Git unexpanded
  name='s-$(touch${IFS}pwned)'
  checkout "$name" && start_shell "$work" || return 1
  [ ! -e "$work/pwned" ] && shown "$name"
}

backticks_in_branch_are_not_run() {
  # shellcheck disable=SC2016
  name='b-`touch${IFS}pwned`'
  checkout "$name" && start_shell "$work" || return 1
  [ ! -e "$work/pwned" ] && shown "$name"
}

variable_in_branch_is_not_expanded() {
  # shellcheck disable=SC2016
  name='v-$CANARY-${CANARY}'
  checkout "$name" && start_shell "$work" || return 1
  ! LC_ALL=C grep -F -q -e 'v-expanded' "$tmp/out" && shown "$name"
}

backslashes_in_branch_are_shown_as_written() {
  # shellcheck disable=SC2016
  name='w-\w\$(touch${IFS}pwned)\\n\x41\['
  printf '%s\n' "$name" >"$tmp/stub/branch"
  path="$tmp/stub:$PATH"
  start_shell "$work" || return 1
  [ ! -e "$work/pwned" ] && shown "$name"
}

# The prompt text no longer changes when the branch does, and ble.sh caches
# what it has drawn, so check a new branch still shows up.
branch_change_in_place_is_shown() {
  checkout first-one || return 1
  start_shell "$work" 'git symbolic-ref HEAD refs/heads/second-one' || return 1
  shown first-one && shown second-one
}

no_branch_outside_a_repository() {
  start_shell "$work" || return 1
  shown "$(basename "$work")" && ! LC_ALL=C grep -F -q -e '[33m' "$tmp/out"
}

# Not the branch, but the other repository-chosen text in the same prompt:
# \W prints the directory name.
command_substitution_in_directory_name_is_not_run() {
  # shellcheck disable=SC2016
  name='d-$(touch${IFS}pwned)'
  mkdir "$work/$name" && start_shell "$work/$name" || return 1
  [ ! -e "$work/$name/pwned" ] && shown "$name"
}

fails=0
n=0
run_case() {
  n=$((n + 1))
  work=$tmp/work-$n
  mkdir "$work"
  path=$PATH
  if "$1"; then
    echo "ok   $mode: $1"
  else
    echo "FAIL: $mode: $1"
    fails=$((fails + 1))
  fi
}

modes=plain
blesh=$(sed -n 's/.*source \([^ ]*\) .*/\1/p' "$tmp/blesh-line")
if [ -z "$blesh" ]; then
  echo "note: this config does not load ble.sh, plain Bash only"
elif [ ! -r "$blesh" ] || ! command -v python3 >/dev/null 2>&1; then
  # Not a pass: the ble.sh half of the fix is unproven on this machine.
  echo "FAIL: cannot test under ble.sh (need python3 and $blesh)"
  fails=$((fails + 1))
else
  modes="plain ble"
fi

for mode in $modes; do
  for c in \
    command_substitution_in_branch_is_not_run \
    backticks_in_branch_are_not_run \
    variable_in_branch_is_not_expanded \
    backslashes_in_branch_are_shown_as_written \
    branch_change_in_place_is_shown \
    no_branch_outside_a_repository \
    command_substitution_in_directory_name_is_not_run; do
    run_case "$c"
  done
done

[ "$fails" -eq 0 ]
