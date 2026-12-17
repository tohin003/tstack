#!/bin/sh
# modules/lessons/session-note.sh: one line at session start when lessons wait in the shared log.
#
# SessionStart hook for Claude Code (each profile's settings.json), Codex (hooks.json) and the
# Antigravity CLI (agy); what it prints is added to the agent's context. It prints nothing
# when the inbox of ~/.agents/modules/lessons/LESSONS.md is empty, never touches the network and
# always exits 0.
#
# The agent is chosen by one flag; an unknown flag, and --codex, are ignored. With none (Claude
# Code, Codex) the line is printed as plain text. --agy prints
# {"injectSteps": [{"systemMessage": {"systemMessage": "<line>"}}]}, built with python3; it prints
# nothing when python3 is missing.
# To switch it off, remove the SessionStart entry that names this file.

[ -t 0 ] || cat >/dev/null 2>&1 # drain the hook payload so the caller never blocks

# The agent is chosen by one flag (an unknown flag, and --codex, are ignored).
dialect=
for a in "$@"; do
  case $a in --agy) dialect=$a ;; esac
done

emit() { # emit <line>: the plain line, or the line inside the tool's JSON (nothing without python3)
  case $dialect in
    --agy)
      command -v python3 >/dev/null 2>&1 || return 0
      python3 -c 'import json, sys
print(json.dumps({"injectSteps": [{"systemMessage": {"systemMessage": sys.argv[1]}}]}))' "$1" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

f="$HOME/.agents/modules/lessons/LESSONS.md"
[ -f "$f" ] || exit 0
n=$(awk '/^## Inbox/{f=1;next} /^## /{f=0} f&&/^- /{n++} END{print n+0}' "$f" 2>/dev/null)
[ "${n:-0}" -gt 0 ] 2>/dev/null || exit 0
line="Lessons inbox (~/.agents/modules/lessons/LESSONS.md): $n waiting."
[ "$n" -ge 5 ] && line="$line Run the agent-retro skill."
emit "$line"
exit 0
