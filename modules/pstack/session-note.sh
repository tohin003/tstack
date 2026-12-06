#!/bin/sh
# modules/pstack/session-note.sh: one paragraph at session start that says where pstack's files are.
#
# SessionStart hook for Claude Code (each profile's settings.json); what it prints is added to the
# agent's context. The original pstack (pstack@cursor-plugins) refuses the Skill tool for every
# skill but setup-pstack, so the agent reads its skills from disk, and their folder holds a version
# that changes with each install. The folder comes from the profile's plugins/installed_plugins.json
# (the profile is $CLAUDE_CONFIG_DIR, or ~/.claude when that is unset), user scope first, read with
# python3.
# It prints nothing when the plugin is not installed, the record is missing or not valid JSON, the
# folder has no skills/poteto-mode/SKILL.md, or python3 is missing. It never touches the network
# and always exits 0.
# To switch it off, remove the SessionStart entry that names this file.

[ -t 0 ] || cat >/dev/null 2>&1 # drain the hook payload so the caller never blocks

command -v python3 >/dev/null 2>&1 || exit 0
python3 -I -c 'import json, os, sys
try:
    records = json.load(open(sys.argv[1], encoding="utf-8"))["plugins"]["pstack@cursor-plugins"]
    for r in sorted(records, key=lambda r: r.get("scope") != "user"):
        path, version = r.get("installPath"), r.get("version")
        if isinstance(path, str) and isinstance(version, str) \
                and os.path.isfile(os.path.join(path, "skills", "poteto-mode", "SKILL.md")):
            print("pstack (Lauren Tan'"'"'s own build, %s) is installed at %s. Its skills, all but setup-pstack, do not load"
                  " through the Skill tool. For a task that is not small (more than one file, a design"
                  " choice, a bug whose cause is unknown, a performance problem), read"
                  " %s/docs/harness/claude-code.md once in this session, then"
                  " %s/skills/poteto-mode/SKILL.md, and follow it. Any other pstack skill is at"
                  " %s/skills/<name>/SKILL.md. What the user asks and the working agreement come first."
                  % (version, path, path, path, path))
            break
except Exception:
    pass' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/installed_plugins.json" 2>/dev/null
exit 0
