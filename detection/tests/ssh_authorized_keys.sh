#!/usr/bin/env bash
# ATT&CK T1098.004 — SSH authorized_keys persistence.
# ART atomic 342cc723-127c-4d3a-8292-9c0c6b4ecadc ("Modify SSH Authorized
# Keys") appends a key to the real ~/.ssh/authorized_keys. This test never
# touches that file: backing it up and restoring it meant a failed backup
# could be copied back over the original. It appends the canary key to a
# file of its own beside it instead. sshd does not read that file, but its
# name still contains "authorized_keys", which is all the first rule matches
# on. Writing through bash means comm=bash — not in the ssh rule's
# allowlist — so both ssh-tamper rules fire.
# shellcheck source=detection/tests/_lib.sh
# shellcheck disable=SC2034,SC2329  # metadata vars + trigger/cleanup are consumed/invoked by _lib.sh
# shellcheck disable=SC1091  # the pre-commit hook runs without -x, so it cannot follow _lib.sh unless that file is in the same commit
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

TEST_NAME="ssh-authorized-keys"
TEST_SOURCE="auditd"
ART_TECHNIQUE="T1098.004"
ART_ATOMIC="342cc723-127c-4d3a-8292-9c0c6b4ecadc (Modify SSH Authorized Keys)"
REQUIRES_SUDO=0
EXPECT_RULES=(
  "SSH authorized_keys Written Or Deleted"
  "SSH Directory Modified By Unexpected Process"
)

_CANARY=""

trigger() {
  mkdir -p "${HOME}/.ssh"
  # Stays empty unless mktemp succeeded, so cleanup can only ever remove a
  # file this run created.
  _CANARY="$(mktemp "${HOME}/.ssh/authorized_keys.detection-canary.XXXXXX")"
  echo 'ssh-ed25519 AAAAC3TESTdetectioncanary art@T1098.004' >>"${_CANARY}"
}

cleanup() {
  if [ -n "${_CANARY}" ]; then
    rm -f "${_CANARY}"
  fi
}

run_atomic_test
