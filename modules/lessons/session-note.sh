#!/bin/sh
# modules/lessons/session-note.sh: one line at session start when lessons wait in the shared log.
#
# SessionStart hook for Claude Code (each profile's settings.json) and Codex (hooks.json); what it
# prints is added to the agent's context. It prints nothing when the inbox of ~/.agents/modules/lessons/LESSONS.md
# is empty, never touches the network and always exits 0.
# To switch it off, remove the SessionStart entry that names this file.

[ -t 0 ] || cat >/dev/null 2>&1 # drain the hook payload so the caller never blocks
f="$HOME/.agents/modules/lessons/LESSONS.md"
[ -f "$f" ] || exit 0
n=$(awk '/^## Inbox/{f=1;next} /^## /{f=0} f&&/^- /{n++} END{print n+0}' "$f" 2>/dev/null)
[ "${n:-0}" -gt 0 ] 2>/dev/null || exit 0
line="Lessons inbox (~/.agents/modules/lessons/LESSONS.md): $n waiting."
[ "$n" -ge 5 ] && line="$line Run the agent-retro skill."
echo "$line"
exit 0
