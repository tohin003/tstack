#!/bin/sh
# modules/pstack/session-note.sh: one paragraph at session start that says where pstack's files are.
#
# SessionStart hook for Claude Code (each profile's settings.json); what it prints is added to the
# agent's context. It names the folder of the original pstack (pstack@cursor-plugins), so the agent
# can read its skills from disk; that folder holds a version
# that changes with each install. The folder comes from the profile's plugins/installed_plugins.json
# (the profile is $CLAUDE_CONFIG_DIR, or ~/.claude when that is unset), user scope first, read with
# python3.
# It prints nothing when the plugin is not installed, the record is missing or not valid JSON, the
# folder has no skills/poteto-mode/SKILL.md, or python3 is missing. It never touches the network
# and always exits 0.
# Before it prints, it runs skill-flags for this profile, so a plugin update gets its skill flags
# (six start by themselves, the rest by slash command) put right for the next session; whatever
# that prints or does wrong is ignored.
# To switch it off, remove the SessionStart entry that names this file.

[ -t 0 ] || cat >/dev/null 2>&1 # drain the hook payload so the caller never blocks

command -v python3 >/dev/null 2>&1 || exit 0
profile=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
"$(dirname "$0")/skill-flags" --profile "$profile" >/dev/null 2>&1 || :
python3 -I -c 'import json, os, sys
try:
    records = json.load(open(sys.argv[1], encoding="utf-8"))["plugins"]["pstack@cursor-plugins"]
    for r in sorted(records, key=lambda r: r.get("scope") != "user"):
        path, version = r.get("installPath"), r.get("version")
        if isinstance(path, str) and isinstance(version, str) \
                and os.path.isfile(os.path.join(path, "skills", "poteto-mode", "SKILL.md")):
            print("pstack (Lauren Tan'"'"'s skills, %s) is at %s. Six of them start by themselves when a task"
                  " fits; the user starts the others with a slash command (/pstack:<name>), her whole"
                  " workflow with /pstack:poteto-mode. When the user asks for one by name, read"
                  " %s/skills/<name>/SKILL.md. The working agreement comes first."
                  % (version, path, path))
            break
except Exception:
    pass' "$profile/plugins/installed_plugins.json" 2>/dev/null
exit 0
