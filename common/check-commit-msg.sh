#!/bin/sh
# Rejects a commit whose subject is not a conventional commit:
#
#   type(scope): lower-case summary
#
# The scope is optional and a `!` may follow it. Only the subject is checked;
# the body and the trailers are left alone.
#
# Run by pre-commit at the commit-msg stage, which passes the path of the
# message file. A script of our own, not commitizen's `cz check`: commitizen
# is installed on the Mac only, and pre-commit's copy of it would be one more
# pinned dependency to trust for what is one pattern match. sh and grep are
# on every machine already.
#
# Exit status: 0 accepted, 1 rejected, 2 the message could not be read. All
# three that are not 0 stop the commit: a check that cannot run must not pass.
#
# Usage: check-commit-msg.sh <message-file>
set -u

# The types commitizen's cz_conventional_commits rule allows (.cz.toml names
# that rule), so `cz commit` and `cz bump` write subjects this accepts.
types='build|bump|chore|ci|docs|feat|fix|perf|refactor|revert|style|test'

if [ "$#" -ne 1 ] || [ ! -f "$1" ] || [ ! -r "$1" ]; then
  echo "check-commit-msg: expected the path of a readable commit message file" >&2
  exit 2
fi

# The subject is the first line that is neither blank nor a comment. Comment
# lines are skipped because the editor's file is checked before Git removes
# them, and a commit template may open with some. Only the default comment
# character is known here; nothing in this repository sets another.
subject=""
while IFS= read -r line || [ -n "$line" ]; do
  case $line in
    '#'*) ;;
    *[![:space:]]*)
      subject=$line
      break
      ;;
  esac
done <"$1"

# No subject is rejected, not waved through. From the editor Git would abort
# such a commit anyway, but with `-m '#wip'` it keeps the line, so passing a
# message of nothing but comments would let that one in.
if [ -z "$subject" ]; then
  echo "Commit message has no subject line." >&2
  exit 1
fi

# Subjects Git writes itself, which no one should have to reword: merges,
# `git revert` (and the "Reapply" it writes when reverting a revert), and the
# markers `git commit --fixup`, `--squash` and `--fixup=amend:` put in front
# for a later `rebase --autosquash`. A squash merge on GitHub needs no entry:
# it only adds " (#12)" to the end of a subject that already passes.
case $subject in
  'Merge '* | 'Revert "'* | 'Reapply "'* | 'fixup! '* | 'squash! '* | 'amend! '*)
    exit 0
    ;;
esac

# LC_ALL=C so the classes mean the same bytes on macOS and Linux. The subject
# goes to grep on stdin and is never part of a command line or a pattern.
if printf '%s\n' "$subject" |
  LC_ALL=C grep -Eq "^($types)(\([^()]+\))?!?: [^[:upper:][:space:]]"; then
  exit 0
fi

cat >&2 <<EOF
Commit subject is not a conventional commit:

  $subject

Expected: type(scope): lower-case summary
  type     one of: $(printf '%s' "$types" | sed 's/|/, /g')
  (scope)  optional; a ! may follow it for a breaking change
  summary  one space after the colon, then not a capital letter

Example: fix(tmux): keep the status bar on one line
EOF
exit 1
