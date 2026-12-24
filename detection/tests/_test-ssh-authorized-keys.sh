#!/bin/sh
# Safety tests for ssh_authorized_keys.sh: whatever goes wrong while it runs,
# a real ~/.ssh/authorized_keys must come out byte for byte as it went in.
# Needs no auditd, so it runs on macOS too: HOME points at a temporary
# directory and the scan is stubbed. The leading underscore keeps
# run-tests.sh, which fires every other script in this directory as a live
# trigger, from picking this file up. Usage: ./_test-ssh-authorized-keys.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)

tmp=$(mktemp -d "${TMPDIR:-/tmp}/ssh-authorized-keys-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)

home="$tmp/home"
ak="$home/.ssh/authorized_keys"
stub="$tmp/stub"

# _lib.sh finds sigma-scan.sh relative to itself, so the test and its library
# run from a copy with a stub scan beside them: the real scan would clone
# Zircolite and read the audit log.
mkdir -p "$tmp/detection/tests"
cp "$here/_lib.sh" "$here/ssh_authorized_keys.sh" "$tmp/detection/tests/"

# The stub records what ~/.ssh held at scan time, then does what $stub/scan
# says: "none" prints no findings path, "found" prints one.
cat >"$tmp/detection/sigma-scan.sh" <<EOF
#!/bin/sh
for f in "\$HOME"/.ssh/*; do
  [ -f "\$f" ] || continue
  printf '%s\n' "\$f" >>"$stub/at-scan.names"
  cat "\$f" >>"$stub/at-scan.content"
done
if [ "\$(cat "$stub/scan")" = found ]; then
  : >"$stub/findings.json"
  echo "[*] auditd findings: $stub/findings.json"
fi
EOF
chmod +x "$tmp/detection/sigma-scan.sh"

# jq only ever counts matches for _lib.sh; one match means the rule fired.
mkdir -p "$stub/bin"
cat >"$stub/bin/jq" <<'EOF'
#!/bin/sh
echo 1
EOF
chmod +x "$stub/bin/jq"

# Two failing versions of each tool, each in a directory of its own to put
# first on PATH. "fail" breaks every call. "once" breaks the first call and
# then hands over to the real tool, which is the dangerous shape: the step
# in the trigger fails and the one in cleanup goes on to work.
tools="mkdir mktemp cp chmod rm date"
for tool in $tools; do
  mkdir -p "$stub/fail-$tool" "$stub/once-$tool"
  printf '#!/bin/sh\nexit 1\n' >"$stub/fail-$tool/$tool"
  cat >"$stub/once-$tool/$tool" <<EOF
#!/bin/sh
[ -e "$stub/called-$tool" ] && exec "$(command -v "$tool")" "\$@"
: >"$stub/called-$tool"
exit 1
EOF
  chmod +x "$stub/fail-$tool/$tool" "$stub/once-$tool/$tool"
done

# A mktemp that hands back a file nobody can write, so the append that
# follows it is the step that fails.
mkdir -p "$stub/readonly-mktemp"
real_mktemp=$(command -v mktemp)
cat >"$stub/readonly-mktemp/mktemp" <<EOF
#!/bin/sh
f=\$("$real_mktemp" "\$@") || exit 1
chmod 400 "\$f"
printf '%s\n' "\$f"
EOF
chmod +x "$stub/readonly-mktemp/mktemp"

setup() {
  rm -rf "$home" "$stub"/at-scan.* "$stub"/called-* "$stub/findings.json"
  mkdir -p "$home/.ssh"
  echo none >"$stub/scan"
}

# A key file with the awkward bytes a careless restore would lose: a blank
# line, trailing spaces and no final newline.
existing_keys() {
  printf 'ssh-ed25519 AAAAC3real one@host\n\nssh-rsa AAAAB3real two@host  ' >"$ak"
  chmod 600 "$ak"
  cp -p "$ak" "$tmp/expected"
}

# run [extra-path-dir]: sets RC.
run() {
  HOME="$home" PATH="${1:+$1:}$stub/bin:$PATH" \
    bash "$tmp/detection/tests/ssh_authorized_keys.sh" >/dev/null 2>&1
  RC=$?
}

mode() {
  # shellcheck disable=SC2012  # one known file; ls is the portable way to read a mode
  ls -l "$1" | cut -c1-10
}

keys_untouched() {
  cmp -s "$ak" "$tmp/expected" && [ "$(mode "$ak")" = "$(mode "$tmp/expected")" ]
}

# True when ~/.ssh holds nothing but the files setup and the case put there.
nothing_left_behind() {
  [ "$(ls -A "$home/.ssh")" = "${1:-}" ]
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
keeps_existing_keys_when_the_rule_fires() {
  existing_keys
  echo found >"$stub/scan"
  run
  [ "$RC" -eq 0 ] && keys_untouched && nothing_left_behind authorized_keys
}

keeps_existing_keys_when_the_scan_finds_nothing() {
  existing_keys
  run
  [ "$RC" -eq 1 ] && keys_untouched && nothing_left_behind authorized_keys
}

# The original fault: a backup that mktemp had created but a failed cp had
# not filled was copied back over the real file by cleanup.
keeps_existing_keys_when_any_tool_fails() {
  for tool in $tools; do
    for how in fail once; do
      setup
      existing_keys
      run "$stub/$how-$tool"
      keys_untouched || {
        echo "  authorized_keys changed after $tool failed ($how)"
        return 1
      }
    done
  done
}

keeps_existing_keys_when_the_append_fails() {
  existing_keys
  run "$stub/readonly-mktemp"
  [ "$RC" -ne 0 ] && keys_untouched && nothing_left_behind authorized_keys
}

creates_no_authorized_keys_where_there_was_none() {
  echo found >"$stub/scan"
  run
  [ "$RC" -eq 0 ] && nothing_left_behind
}

# The live rule matches a PATH record whose name contains "authorized_keys",
# so the canary has to carry that string or the test stops exercising it.
writes_a_canary_the_rule_matches_and_not_the_real_file() {
  existing_keys
  run
  [ "$(grep -c 'authorized_keys' "$stub/at-scan.names")" -eq 2 ] || return 1
  grep -q 'detectioncanary' "$stub/at-scan.content" || return 1
  keys_untouched
}

for c in \
  keeps_existing_keys_when_the_rule_fires \
  keeps_existing_keys_when_the_scan_finds_nothing \
  keeps_existing_keys_when_any_tool_fails \
  keeps_existing_keys_when_the_append_fails \
  creates_no_authorized_keys_where_there_was_none \
  writes_a_canary_the_rule_matches_and_not_the_real_file; do
  run_case "$c"
done

[ "$fails" -eq 0 ]
