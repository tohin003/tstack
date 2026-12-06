#!/bin/sh
# ~/.agents/modules/verify/session-note.sh: tells the agent at session start which checks the project has.
#
# SessionStart hook for Claude Code and Codex. It reads and drops the hook JSON on stdin. In a git
# repository that has no scripts/agent/session-context.sh of its own (that script has its own
# status line), it asks `verify --list` for the project's checks and, when there are any, prints
# one line naming them. Otherwise it prints nothing. It only lists, never runs a check, and always
# exits 0.
#
# To switch it off, run `~/.agents/setup disable verify`.

cat >/dev/null 2>&1

self=$0
while [ -L "$self" ]; do
  link=$(readlink "$self")
  case $link in /*) self=$link ;; *) self=$(dirname "$self")/$link ;; esac
done
here=$(cd "$(dirname "$self")" 2>/dev/null && pwd) || exit 0

root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
[ -n "$root" ] || exit 0
[ -e "$root/scripts/agent/session-context.sh" ] && exit 0

names=$("$here/verify" --list 2>/dev/null | awk -F'\t' '{ printf "%s%s", (NR > 1 ? ", " : ""), $1 }')
[ -n "$names" ] || exit 0
printf 'Checks for this project: %s. Run ~/.agents/modules/verify/verify before you report code as done.\n' "$names"
exit 0
