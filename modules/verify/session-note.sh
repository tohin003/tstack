#!/bin/sh
# ~/.agents/modules/verify/session-note.sh: tells the agent at session start which checks the project has.
#
# SessionStart hook for Claude Code, Codex, Gemini CLI and the Antigravity CLI (agy). It reads the
# hook JSON on stdin for `cwd`, the project folder, and works from there (Antigravity runs hooks from
# the folder of its hooks.json, not the project); without python3 or a usable `cwd` it stays in the
# current folder. In a git repository that has no scripts/agent/session-context.sh of its own (that script has its own
# status line), it asks `verify --list` for the project's checks and, when there are any, prints
# one line naming them. Otherwise it prints nothing. It only lists, never runs a check, and always
# exits 0.
#
# The agent is chosen by one flag; an unknown flag, and --codex, are ignored. With none (Claude
# Code, Codex) the line is printed as plain text, which those tools add to the context. --gemini
# prints {"hookSpecificOutput": {"additionalContext": "<line>"}}, since Gemini CLI wants JSON on
# stdout. --agy prints {"injectSteps": [{"systemMessage": {"systemMessage": "<line>"}}]}. Both JSON
# forms are built with python3 and print nothing when it is missing.
#
# To switch it off, run `~/.agents/setup disable verify`.

input=$(cat 2>/dev/null)

# The agent is chosen by one flag (an unknown flag, and --codex, are ignored).
dialect=
for a in "$@"; do
  case $a in --gemini | --agy) dialect=$a ;; esac
done

emit() { # emit <line>: the plain line, or the line inside the tool's JSON (nothing without python3)
  case $dialect in
    --gemini | --agy)
      command -v python3 >/dev/null 2>&1 || return 0
      python3 -c 'import json, sys
text, flag = sys.argv[1:3]
print(json.dumps({"hookSpecificOutput": {"additionalContext": text}} if flag == "--gemini"
                 else {"injectSteps": [{"systemMessage": {"systemMessage": text}}]}))' "$1" "$dialect" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

self=$0
while [ -L "$self" ]; do
  link=$(readlink "$self")
  case $link in /*) self=$link ;; *) self=$(dirname "$self")/$link ;; esac
done
here=$(cd "$(dirname "$self")" 2>/dev/null && pwd) || exit 0

if command -v python3 >/dev/null 2>&1; then
  dir=$(printf '%s' "$input" | python3 -c 'import json, sys
try:
    d = json.load(sys.stdin).get("cwd")
except Exception:
    d = None
print(d if isinstance(d, str) else "")' 2>/dev/null)
  [ -n "$dir" ] && cd "$dir" 2>/dev/null
fi

root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
[ -n "$root" ] || exit 0
[ -e "$root/scripts/agent/session-context.sh" ] && exit 0

names=$("$here/verify" --list 2>/dev/null | awk -F'\t' '{ printf "%s%s", (NR > 1 ? ", " : ""), $1 }')
[ -n "$names" ] || exit 0
emit "Checks for this project: $names. Run ~/.agents/modules/verify/verify before you report code as done."
exit 0
