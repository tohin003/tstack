#!/usr/bin/env bash
# tests/test-setup.sh: self-test for ~/.agents/setup. Builds throwaway homes under mktemp -d, copies
# the real modules/ folder into each, and runs `setup --home <temp>`; the real home is never touched.
# Runs once per interpreter (python3, and /usr/bin/python3 when that is another one), or once for
# the interpreter named in $PYTHON. Bash 3.2 compatible.
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/.." && pwd)

if [ -z "${PYTHON:-}" ]; then
  rc=0
  pys="python3"
  if [ -x /usr/bin/python3 ] && [ "$(command -v python3)" != /usr/bin/python3 ]; then pys="$pys /usr/bin/python3"; fi
  for py in $pys; do
    echo "== interpreter: $py ($("$py" -c 'import sys; print(sys.version.split()[0])')) =="
    PYTHON=$py bash "$HERE/$(basename "$0")" || rc=1
  done
  exit $rc
fi

PYTHON=$(command -v "$PYTHON")
SETUP="$SRC/setup"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
PASS=0
TOTAL=0

t() { # t <description> <command...>: one case; passes when the command succeeds
  local desc=$1
  shift
  TOTAL=$((TOTAL + 1))
  if "$@" >/dev/null 2>&1; then PASS=$((PASS + 1)); else echo "FAIL: $desc"; fi
}
has() { printf '%s\n' "$1" | grep -qF -- "$2"; }
hasnt() { ! has "$1" "$2"; }
hasline() { printf '%s\n' "$1" | grep -qxF -- "$2"; }
islink() { [ -L "$1" ] && [ "$(readlink "$1")" = "$2" ]; }
jsel() { # jsel <file> <python expression over d (the JSON), os, E (environ), H (the home)>
  "$PYTHON" -c 'import json, os, sys
E = os.environ
H = E["H"]
d = json.load(open(sys.argv[1]))
sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2"
}
runo() { OUT=$("$PYTHON" "$SETUP" --home "$H" "$@" 2>&1); RC=$?; }
tree_sum() {
  (cd "$1" && find . | LC_ALL=C sort | while IFS= read -r f; do
    if [ -L "$f" ]; then echo "L $f $(readlink "$f")"; elif [ -f "$f" ]; then echo "F $f $(cksum <"$f")"; else echo "D $f"; fi
  done)
}

# inventory of everything setup may own under a home, one line each, sorted
cat >"$WORK/inv.py" <<'PY'
import json, os, re, sys
H, out = sys.argv[1], []
for root, dirs, files in os.walk(H):
    rel = os.path.relpath(root, H)
    if rel == ".agents/modules":
        dirs[:] = []
        continue
    for n in dirs + files:
        p = os.path.join(root, n)
        if os.path.islink(p):
            out.append("link %s -> %s" % (os.path.relpath(p, H), os.readlink(p)))
    for n in files:
        p = os.path.join(root, n)
        if os.path.islink(p) or n.endswith(".before-agents-setup"):
            continue
        if n == "settings.json":
            d = json.load(open(p))
            for ev, groups in d.get("hooks", {}).items():
                for g in groups:
                    for h in g["hooks"]:
                        out.append("hook %s %s %s %s" % (rel, ev, g.get("matcher", "-"), h["command"]))
            for v in d.get("claudeMdExcludes", []) + d.get("context", {}).get("fileName", []):
                out.append("list %s %s" % (rel, v))
            for k, v in d.get("enabledPlugins", {}).items():
                out.append("plugin %s %s %s" % (rel, k, v))
        elif n == "CLAUDE.md":
            for l in open(p).read().split("\n"):
                if l.startswith("@~/.agents/modules/"):
                    out.append("md %s %s" % (rel, l))
        elif n == "config.toml":
            head = ""
            for l in open(p).read().split("\n"):
                if l.startswith("["):
                    head = l
                elif head.startswith("[plugins") and l.strip():
                    out.append("toml %s %s %s" % (rel, head, l))
        elif n == "hooks.json" and ".generated" in rel:
            d = json.load(open(p))
            for ev, groups in d.get("hooks", d.get("tstack", {})).items():  # codex, antigravity
                for g in groups:
                    for h in g.get("hooks", [g]):
                        out.append("gen %s %s %s %s" % (rel, ev, g.get("matcher", "-"), h["command"]))
print("\n".join(sorted(set(out))))
PY
inv() { "$PYTHON" "$WORK/inv.py" "$H"; }

N=0
mkhome() { # mkhome: a fresh home with the real modules (their tests stubbed), profiles and fixtures
  N=$((N + 1))
  H="$WORK/h$N"
  M="$H/.agents/modules"
  export H
  mkdir -p "$H/.agents"
  cp -R "$SRC/modules" "$H/.agents/modules"
  rm -f "$H"/.agents/modules/*/.disabled # every module starts on, whatever the copied tree switched off
  local f name
  for f in "$H"/.agents/modules/*/module.json; do # module tests are their own business: stub them
    name=$("$PYTHON" -c 'import json, sys; print(json.load(open(sys.argv[1])).get("test", ""))' "$f")
    if [ -n "$name" ]; then printf '#!/bin/sh\necho stub ok\nexit 0\n' >"$(dirname "$f")/$name"; fi
  done
  cat >"$H/.agents/profiles.json" <<'JSON'
{"profiles": [
  {"kind": "claude", "dir": "~/.claude", "variant": "pinned", "default": true, "skip": ["code-graph"]},
  {"kind": "claude", "dir": "~/.claude-b", "variant": "inherit"},
  {"kind": "codex", "dir": "~/.codex"},
  {"kind": "codex", "dir": "~/.codex-clean"},
  {"kind": "antigravity", "dir": "~/.gemini/config"},
  {"kind": "kiro", "dir": "~/.kiro/steering"},
  {"kind": "opencode", "dir": "~/.config/opencode"},
  {"kind": "gemini", "dir": "~/.gemini"},
  {"kind": "other", "dir": "~/.amp"},
  {"kind": "other", "dir": "~/.copilot", "file": "copilot-instructions.md"}
]}
JSON
  mkdir -p "$H/.claude/plugins" "$H/.claude-b/plugins" "$H/.codex" "$H/.codex-clean" "$H/.gemini/config" "$H/.kiro/steering" \
    "$H/.amp" "$H/.copilot"
  for f in "$H/.claude" "$H/.claude-b"; do
    cat >"$f/plugins/installed_plugins.json" <<'JSON'
{"version": 2, "plugins": {"pstack@cursor-plugins": [{"scope": "user"}], "truthstone@truthstone": [{"scope": "user"}]}}
JSON
  done
  printf 'my own codex rules\n' >"$H/.codex/AGENTS.md"
  for f in "$H/.codex" "$H/.codex-clean"; do
    cat >"$f/config.toml" <<'TOML'
model = "gpt"  # keep me
[plugins."pstack@pstack-claude"]
enabled = false  # a comment
[other]
x = 1
[plugins."truthstone@truthstone"]
enabled = false
TOML
  done
  cp "$H/.codex/config.toml" "$WORK/config.toml.orig"
}

GUARD_CMD='f="$HOME/.agents/modules/guard/guard.py"; [ -f "$f" ] && command -v python3 >/dev/null 2>&1 && exec python3 "$f"; cat >/dev/null; exit 0'
GUARD_CODEX_CMD='f="$HOME/.agents/modules/guard/guard.py"; [ -f "$f" ] && command -v python3 >/dev/null 2>&1 && exec python3 "$f" --codex; cat >/dev/null; exit 0'
STOP_CMD='f="$HOME/.agents/modules/verify/stop-gate.py"; [ -f "$f" ] && command -v python3 >/dev/null 2>&1 && exec python3 "$f"; cat >/dev/null; exit 0'
NOTE_CMD='f="$HOME/.agents/modules/lessons/session-note.sh"; [ -f "$f" ] && exec sh "$f"; cat >/dev/null; exit 0'
PNOTE_CMD='f="$HOME/.agents/modules/pstack/session-note.sh"; [ -f "$f" ] && exec sh "$f"; cat >/dev/null; exit 0'
GRAPH_CMD='f="$HOME/.agents/modules/code-graph/update.sh"; [ -f "$f" ] && exec sh "$f"; cat >/dev/null; exit 0'
export GUARD_CMD GUARD_CODEX_CMD STOP_CMD NOTE_CMD PNOTE_CMD GRAPH_CMD

# ---------------------------------------------------------------------------------------------
echo "-- usage and exit codes"
mkhome
runo bogus
t "unknown command exits 2" test "$RC" -eq 2
t "unknown command prints usage on stderr" has "$OUT" "usage:"
runo
t "no command exits 2" test "$RC" -eq 2
runo apply extra
t "apply with a stray argument exits 2" test "$RC" -eq 2
runo enable nosuch
t "enable of an unknown module exits 2" test "$RC" -eq 2
runo disable nosuch
t "disable of an unknown module exits 2" test "$RC" -eq 2
runo enable
t "enable without a name exits 2" test "$RC" -eq 2
t "unknown module left no .disabled file" test ! -e "$H/.agents/modules/nosuch"

# ---------------------------------------------------------------------------------------------
echo "-- apply: everything the real manifests ask for"
runo apply
t "first apply exits 0" test "$RC" -eq 0
t "first apply ends with Everything matches." has "$OUT" "Everything matches."
runo apply
t "second apply exits 0" test "$RC" -eq 0
t "second apply prints no changes" test "$OUT" = "Everything matches."
M="$H/.agents/modules"
for r in builder builder-fast builder-light reviewer verifier coordinator; do
  t "claude role $r (pinned)" islink "$H/.claude/agents/$r.md" "$M/roles/claude-pinned/$r.md"
  t "claude-b role $r (inherit)" islink "$H/.claude-b/agents/$r.md" "$M/roles/claude-inherit/$r.md"
done
for r in builder reviewer verifier; do
  t "codex role $r" islink "$H/.codex/agents/$r.toml" "$M/roles/codex/$r.toml"
  t "codex-clean role $r" islink "$H/.codex-clean/agents/$r.toml" "$M/roles/codex/$r.toml"
done
for c in .codex .codex-clean; do
  t "agent-retro skill ($c)" islink "$H/$c/skills/agent-retro" "$M/lessons/skills/agent-retro"
  t "agent-project-setup skill ($c)" islink "$H/$c/skills/agent-project-setup" "$M/project-setup/skills/agent-project-setup"
done
t "other kind: the agreement under the default name" islink "$H/.amp/AGENTS.md" "$M/agreement/AGENTS.md"
t "other kind: the agreement under the profile's file name" islink "$H/.copilot/copilot-instructions.md" "$M/agreement/AGENTS.md"
t "other kind with a file name: no AGENTS.md" test ! -e "$H/.copilot/AGENTS.md" -a ! -L "$H/.copilot/AGENTS.md"
t "gemini AGENTS.md beside the antigravity profile inside it" islink "$H/.gemini/AGENTS.md" "$M/agreement/AGENTS.md"
t "antigravity hooks.json kept although ~/.gemini is swept" islink "$H/.gemini/config/hooks.json" "$H/.agents/.generated/antigravity/.gemini/config/hooks.json"
t "agent-retro skill (claude)" islink "$H/.claude/skills/agent-retro" "$M/lessons/skills/agent-retro"
t "agent-project-setup skill (claude-b)" islink "$H/.claude-b/skills/agent-project-setup" "$M/project-setup/skills/agent-project-setup"
t "pstack models pinned, in rules/" islink "$H/.claude/rules/pstack-models.md" "$M/pstack/models.pinned.md"
t "pstack models inherit, in rules/" islink "$H/.claude-b/rules/pstack-models.md" "$M/pstack/models.inherit.md"
t "no pstack models link in the profile root" test ! -L "$H/.claude/pstack-models.md" -a ! -L "$H/.claude-b/pstack-models.md"
t "CLAUDE.md agreement line" grep -qxF '@~/.agents/modules/agreement/CLAUDE.md' "$H/.claude/CLAUDE.md"
t "CLAUDE.md has no pstack line" bash -c "! grep -q 'modules/pstack/' '$H/.claude/CLAUDE.md' '$H/.claude-b/CLAUDE.md'"
t "pstack session hook, exact command" jsel "$H/.claude/settings.json" '{"hooks": [{"type": "command", "command": E["PNOTE_CMD"], "timeout": 10}]} in d["hooks"]["SessionStart"]'
t "default claude has no claudeMdExcludes" jsel "$H/.claude/settings.json" '"claudeMdExcludes" not in d'
t "claude-b excludes the default CLAUDE.md and the default pstack sheet" jsel "$H/.claude-b/settings.json" 'd["claudeMdExcludes"] == [H + "/.claude/CLAUDE.md", H + "/.claude/rules/pstack-models.md"]'
t "guard hook, exact command, Bash|Read matcher" jsel "$H/.claude/settings.json" '{"matcher": "Bash|Read", "hooks": [{"type": "command", "command": E["GUARD_CMD"], "timeout": 10}]} in d["hooks"]["PreToolUse"]'
t "stop hook, exact command" jsel "$H/.claude/settings.json" '{"hooks": [{"type": "command", "command": E["STOP_CMD"], "timeout": 15}]} in d["hooks"]["Stop"]'
t "lessons session hook, exact command" jsel "$H/.claude/settings.json" '{"hooks": [{"type": "command", "command": E["NOTE_CMD"], "timeout": 10}]} in d["hooks"]["SessionStart"]'
t "three SessionStart groups (lessons, pstack, verify)" jsel "$H/.claude/settings.json" 'len(d["hooks"]["SessionStart"]) == 3'
t "code-graph hook skipped on the default profile" jsel "$H/.claude/settings.json" '"PostToolUse" not in d["hooks"]'
t "code-graph hook on claude-b" jsel "$H/.claude-b/settings.json" '{"matcher": "Edit|Write|MultiEdit", "hooks": [{"type": "command", "command": E["GRAPH_CMD"], "timeout": 30}]} in d["hooks"]["PostToolUse"]'
t "pstack and truthstone enabled (claude)" jsel "$H/.claude/settings.json" 'd["enabledPlugins"] == {"pstack@cursor-plugins": True, "truthstone@truthstone": True}'
t "codex AGENTS.md left alone" test "$(cat "$H/.codex/AGENTS.md")" = "my own codex rules"
t "codex AGENTS.override.md fallback link" islink "$H/.codex/AGENTS.override.md" "$M/agreement/AGENTS.md"
t "clean codex gets AGENTS.md" islink "$H/.codex-clean/AGENTS.md" "$M/agreement/AGENTS.md"
t "clean codex has no override" test ! -e "$H/.codex-clean/AGENTS.override.md"
t "codex hooks.json links to .generated/codex" islink "$H/.codex/hooks.json" "$H/.agents/.generated/codex/hooks.json"
t "clean codex hooks.json links to .generated/codex-clean" islink "$H/.codex-clean/hooks.json" "$H/.agents/.generated/codex-clean/hooks.json"
t "codex guard group (matcher, args, status)" jsel "$H/.agents/.generated/codex/hooks.json" '{"matcher": "^Bash$", "hooks": [{"type": "command", "command": E["GUARD_CODEX_CMD"], "timeout": 10, "statusMessage": "Checking the command against the working agreement"}]} in d["hooks"]["PreToolUse"]'
t "codex generated file has verify and lessons hooks" jsel "$H/.agents/.generated/codex/hooks.json" 'sorted(d["hooks"]) == ["PreToolUse", "SessionStart", "Stop"] and len(d["hooks"]["SessionStart"]) == 2'
t "codex config.toml: only the enabled lines change" cmp -s "$H/.codex/config.toml" <(sed 's/enabled = false/enabled = true/' "$WORK/config.toml.orig")
t "antigravity AGENTS.md" islink "$H/.gemini/config/AGENTS.md" "$M/agreement/AGENTS.md"
t "kiro working-agreement.md" islink "$H/.kiro/steering/working-agreement.md" "$M/agreement/AGENTS.md"
t "a profile folder that does not exist is ignored" test ! -e "$H/.config"
t "prepare ran (claude-inherit exists)" test -f "$M/roles/claude-inherit/builder.md"
runo status
t "status exits 0" test "$RC" -eq 0
t "status lists agreement as on" grep -q 'agreement  *on' <<<"$OUT"
t "status says claude profile is ok" grep -q "claude $H/.claude: ok" <<<"$OUT"
AGENTS_SETUP_HOME="$H" t "AGENTS_SETUP_HOME works as a fallback" test "$(AGENTS_SETUP_HOME="$H" "$PYTHON" "$SETUP" apply)" = "Everything matches."

# ---------------------------------------------------------------------------------------------
echo "-- disable and enable, one module at a time"
for m in $(ls "$H/.agents/modules"); do
  before=$(inv)
  runo disable "$m"
  t "disable $m exits 0" test "$RC" -eq 0
  t "disable $m creates .disabled" test -f "$M/$m/.disabled"
  after=$(inv)
  case $m in
    agreement) allow='modules/agreement/|^list ' ;;
    pstack) allow='modules/pstack/|pstack@cursor-plugins|pstack@pstack-claude|^list .*pstack-models' ;;
    truthstone) allow='truthstone@truthstone' ;;
    *) allow="modules/$m/" ;;
  esac
  gone=$(diff <(printf '%s\n' "$before") <(printf '%s\n' "$after") | sed -n 's/^< //p')
  added=$(diff <(printf '%s\n' "$before") <(printf '%s\n' "$after") | sed -n 's/^> //p')
  t "disable $m removed something" test -n "$gone"
  t "disable $m removed only its parts" test -z "$(printf '%s\n' "$gone" | grep -vE "$allow")"
  t "disable $m added only plugin-off flags" test -z "$(printf '%s\n' "$added" | grep -v '^$' | grep -vE ' False$| enabled = false')"
  runo apply
  t "apply after disable $m prints no changes" test "$OUT" = "Everything matches."
  runo enable "$m"
  t "enable $m exits 0" test "$RC" -eq 0
  t "enable $m removes .disabled" test ! -e "$M/$m/.disabled"
  t "enable $m restores everything" test "$(inv)" = "$before"
done
runo disable pstack
t "pstack off: only its exclude goes, the agreement's stays" jsel "$H/.claude-b/settings.json" 'd["claudeMdExcludes"] == [H + "/.claude/CLAUDE.md"]'
runo enable pstack
runo apply
t "pstack on again: its exclude is back" jsel "$H/.claude-b/settings.json" 'd["claudeMdExcludes"] == [H + "/.claude/CLAUDE.md", H + "/.claude/rules/pstack-models.md"]'

# ---------------------------------------------------------------------------------------------
echo "-- check: no writes, drift, tests"
before=$(tree_sum "$H")
runo check
t "check on a matching home exits 0" test "$RC" -eq 0
t "check runs the module tests" has "$OUT" "PASS agreement"
t "check changed no file in the whole home" test "$(tree_sum "$H")" = "$before"
rm "$H/.claude/agents/builder.md"
before=$(tree_sum "$H")
runo check
t "check reports drift and exits 1" test "$RC" -eq 1
t "check names the missing link as drift" has "$OUT" "drift: link $H/.claude/agents/builder.md"
t "check changed no file when there was drift" test "$(tree_sum "$H")" = "$before"
runo apply
t "apply repairs the drift" test "$RC" -eq 0
mkdir "$M/fxfail" "$M/fxmiss"
printf '{"description": "x", "test": "test.sh"}\n' >"$M/fxfail/module.json"
printf '{"description": "x", "test": "nope.sh"}\n' >"$M/fxmiss/module.json"
{ i=1; while [ $i -le 20 ]; do echo "echo out$i"; i=$((i + 1)); done; echo "exit 1"; } >"$M/fxfail/test.sh"
runo check
t "a failing module test exits 1" test "$RC" -eq 1
t "FAIL line for the failing module" has "$OUT" "FAIL fxfail"
t "FAIL shows the last 15 lines (out6)" hasline "$OUT" "    out6"
t "FAIL cuts earlier lines (out5)" hasnt "$OUT" "out5"
t "a missing test file is a FAIL" has "$OUT" "FAIL fxmiss"
rm -rf "$M/fxfail" "$M/fxmiss"
runo check
t "check is clean again once the fixtures are gone" test "$RC" -eq 0

# ---------------------------------------------------------------------------------------------
echo "-- foreign things survive apply, disable and deletion"
mkhome
mkdir -p "$H/.agents/skills/x" "$H/.claude/skills" "$H/.claude/agents" "$H/.codex/agents"
cat >"$H/.claude/settings.json" <<'JSON'
{
  "theme": "dark",
  "hooks": {
    "PreToolUse": [{"matcher": "Write", "hooks": [{"type": "command", "command": "echo foreign"}]}],
    "SessionStart": [{"hooks": [{"type": "command", "command": "f=\"$HOME/.agents/hooks/session-context.sh\"; [ -x \"$f\" ] && exec \"$f\"; cat >/dev/null; exit 0", "timeout": 10}]}]
  },
  "env": {"A": "1"},
  "permissions": {"allow": ["Bash(ls)"]},
  "claudeMdExcludes": ["/foreign/x.md"],
  "enabledPlugins": {"foreign@x": true, "other@y": false}
}
JSON
ln -s "$H/.agents/skills/x" "$H/.claude/skills/x"
ln -s "$H/.agents/skills/x" "$H/.claude/agents/mine.md"
ln -s "$H/.agents/skills/x" "$H/.codex/agents/mine.toml"
printf 'keep\n' >"$H/.claude/agents/own.md"
printf '# my notes\n@~/.agents/CLAUDE.md\nlast line' >"$H/.claude/CLAUDE.md"
foreign_ok() {
  local L=$1 s="$H/.claude/settings.json"
  t "$L: foreign PreToolUse hook" jsel "$s" '{"matcher": "Write", "hooks": [{"type": "command", "command": "echo foreign"}]} in d["hooks"]["PreToolUse"]'
  t "$L: old-style SessionStart hook" jsel "$s" 'any("hooks/session-context.sh" in h["command"] for g in d["hooks"]["SessionStart"] for h in g["hooks"])'
  t "$L: unknown settings keys" jsel "$s" 'd["theme"] == "dark" and d["env"] == {"A": "1"} and d["permissions"] == {"allow": ["Bash(ls)"]}'
  t "$L: key order" jsel "$s" '[k for k in d if k in ("theme", "hooks", "env", "permissions", "claudeMdExcludes", "enabledPlugins")] == ["theme", "hooks", "env", "permissions", "claudeMdExcludes", "enabledPlugins"]'
  t "$L: foreign list value" jsel "$s" '"/foreign/x.md" in d["claudeMdExcludes"]'
  t "$L: foreign plugin flags" jsel "$s" 'd["enabledPlugins"]["foreign@x"] is True and d["enabledPlugins"]["other@y"] is False'
  t "$L: foreign symlink in skills" islink "$H/.claude/skills/x" "$H/.agents/skills/x"
  t "$L: foreign symlink in agents" islink "$H/.claude/agents/mine.md" "$H/.agents/skills/x"
  t "$L: foreign symlink in codex agents" islink "$H/.codex/agents/mine.toml" "$H/.agents/skills/x"
  t "$L: foreign file" test "$(cat "$H/.claude/agents/own.md")" = keep
  t "$L: foreign CLAUDE.md lines" bash -c "grep -qxF '# my notes' '$H/.claude/CLAUDE.md' && grep -qxF '@~/.agents/CLAUDE.md' '$H/.claude/CLAUDE.md' && grep -qxF 'last line' '$H/.claude/CLAUDE.md'"
}
runo apply
t "apply with foreign content exits 0" test "$RC" -eq 0
t "the CLAUDE.md line after a file without a newline is on its own line" grep -qxF '@~/.agents/modules/agreement/CLAUDE.md' "$H/.claude/CLAUDE.md"
foreign_ok "after apply"
for m in $(ls "$H/.agents/modules"); do runo disable "$m"; done
foreign_ok "after disable all"
t "disable all leaves no link into modules" test -z "$(inv | grep -E '^link .*modules/')"
t "disable all leaves no module line in CLAUDE.md" test -z "$(inv | grep '^md ')"
t "disable all leaves only the foreign hooks" test "$(inv | grep -c '^hook ')" -eq "$(inv | grep '^hook ' | grep -c 'echo foreign\|session-context.sh')"
t "disable all switches our plugins off" jsel "$H/.claude/settings.json" 'd["enabledPlugins"]["pstack@cursor-plugins"] is False and d["enabledPlugins"]["truthstone@truthstone"] is False'
t "disable all removes the generated codex hooks" test ! -e "$H/.agents/.generated/codex/hooks.json"
t "disable all removes the codex hooks.json link" test ! -L "$H/.codex/hooks.json"
t "disable all removes the generated antigravity hooks" test ! -e "$H/.agents/.generated/antigravity/.gemini/config/hooks.json"
t "disable all removes the antigravity hooks.json link" test ! -L "$H/.gemini/config/hooks.json"
for m in $(ls "$H/.agents/modules"); do runo enable "$m"; done
foreign_ok "after enable all"
rm -rf "$M/lessons" "$M/guard"
runo apply
t "apply after deleting modules exits 0" test "$RC" -eq 0
t "a dangling link into a deleted module is removed" test ! -L "$H/.claude/skills/agent-retro"
t "deleted modules' hooks are gone" test -z "$(inv | grep -E 'modules/(lessons|guard)/')"
t "other modules' parts stay" islink "$H/.claude/skills/agent-project-setup" "$M/project-setup/skills/agent-project-setup"
foreign_ok "after deleting modules"
runo apply
t "second apply after deletion prints no changes" test "$OUT" = "Everything matches."

# ---------------------------------------------------------------------------------------------
echo "-- a fixture module with the edge cases"
mkhome
FX="$H/.agents/modules/fx"
mkdir -p "$FX/data"
echo a >"$FX/data/a.txt"
echo b >"$FX/data/b.txt"
echo s >"$FX/solo.md"
echo v >"$FX/v-pinned.md"
echo py >"$FX/h.py"
echo sh >"$FX/h.sh"
cat >"$FX/prep" <<'SH'
#!/bin/sh
mkdir -p gen && echo g >gen/g1.md && pwd >prepared
SH
chmod +x "$FX/prep"
cat >"$FX/module.json" <<'JSON'
{"description": "fixture", "prepare": "prep", "test": "t.sh", "targets": {"claude": {
  "links": [{"from": "data/*.txt", "to": "fxdir/"}, {"from": "gen/*.md", "to": "fxgen/"},
            {"from": "solo.md", "to": "solo.md", "fallback_to": "solo.alt.md"}],
  "lines": [{"file": "CLAUDE.md", "text": "@~/.agents/modules/fx/v-{variant}.md"}],
  "hooks": [{"event": "Notification", "matcher": "m", "run": "h.py", "args": "--x", "timeout": 7, "status": "hi"},
            {"event": "Notification", "run": "h.sh", "timeout": 8, "status": ""}],
  "settings_lists": [{"key": "fxList", "value": "~/fx"}]}}}
JSON
printf '#!/bin/sh\nexit 0\n' >"$FX/t.sh"
echo "my solo" >"$H/.claude/solo.md"
runo status
t "status does not run prepare" test ! -e "$FX/prepared"
runo check
t "check does not run prepare" test ! -e "$FX/prepared"
runo apply
t "apply runs prepare in the module folder" test "$(cat "$FX/prepared")" = "$(cd "$FX" && pwd -P)"
t "prepare output is linked in the same apply" islink "$H/.claude/fxgen/g1.md" "$FX/gen/g1.md"
t "glob makes one link per match" bash -c "[ \"\$(readlink '$H/.claude/fxdir/a.txt')\" = '$FX/data/a.txt' ] && [ \"\$(readlink '$H/.claude/fxdir/b.txt')\" = '$FX/data/b.txt' ]"
t "foreign file in the way is kept" test "$(cat "$H/.claude/solo.md")" = "my solo"
t "fallback_to name is linked" islink "$H/.claude/solo.alt.md" "$FX/solo.md"
t "fallback is not a problem" test "$RC" -eq 0
t "{variant} in a line" grep -qxF '@~/.agents/modules/fx/v-pinned.md' "$H/.claude/CLAUDE.md"
t "hook .py: exact command, matcher, timeout, status" jsel "$H/.claude/settings.json" '{"matcher": "m", "hooks": [{"type": "command", "command": "f=\"$HOME/.agents/modules/fx/h.py\"; [ -f \"$f\" ] && command -v python3 >/dev/null 2>&1 && exec python3 \"$f\" --x; cat >/dev/null; exit 0", "timeout": 7, "statusMessage": "hi"}]} in d["hooks"]["Notification"]'
t "hook .sh: no matcher, no statusMessage" jsel "$H/.claude/settings.json" '{"hooks": [{"type": "command", "command": "f=\"$HOME/.agents/modules/fx/h.sh\"; [ -f \"$f\" ] && exec sh \"$f\"; cat >/dev/null; exit 0", "timeout": 8}]} in d["hooks"]["Notification"]'
t "settings list value with ~ expanded" jsel "$H/.claude/settings.json" 'd["fxList"] == [H + "/fx"]'
runo apply
t "apply again prints no changes" test "$OUT" = "Everything matches."
rm "$H/.claude/solo.alt.md"
echo "foreign alt" >"$H/.claude/solo.alt.md"
runo apply
t "fallback name taken by a foreign file is a problem" has "$OUT" "$H/.claude/solo.alt.md exists and is not our link"
t "...and exits 1" test "$RC" -eq 1
t "...and the foreign file is untouched" test "$(cat "$H/.claude/solo.alt.md")" = "foreign alt"
rm "$H/.claude/solo.alt.md"
runo apply
t "fallback link is restored" islink "$H/.claude/solo.alt.md" "$FX/solo.md"
runo disable fx
t "disable fx drops the Notification event" jsel "$H/.claude/settings.json" '"Notification" not in d["hooks"]'
t "disable fx drops the emptied list key" jsel "$H/.claude/settings.json" '"fxList" not in d'
t "disable fx removes its links" test ! -e "$H/.claude/fxdir/a.txt" -a ! -L "$H/.claude/fxdir/a.txt" -a ! -L "$H/.claude/solo.alt.md"
t "disable fx removes its line" bash -c "! grep -q 'modules/fx' '$H/.claude/CLAUDE.md'"
t "disable fx keeps the foreign solo.md" test "$(cat "$H/.claude/solo.md")" = "my solo"

# ---------------------------------------------------------------------------------------------
echo "-- a foreign file in the way"
mkhome
echo mine >"$H/.kiro/steering/working-agreement.md"
runo apply
t "foreign file in the way exits 1" test "$RC" -eq 1
t "foreign file is reported" has "$OUT" "$H/.kiro/steering/working-agreement.md exists and is not our link (left alone)"
t "foreign file is untouched" test "$(cat "$H/.kiro/steering/working-agreement.md")" = mine
t "the rest still applied" islink "$H/.gemini/config/AGENTS.md" "$H/.agents/modules/agreement/AGENTS.md"
t "heading names the profile" has "$OUT" "kiro: $H/.kiro/steering"
t "summary counts the problem" has "$OUT" "1 thing(s) need attention."
rm "$H/.codex-clean/AGENTS.md"
echo mine >"$H/.codex-clean/AGENTS.md"
echo mine2 >"$H/.codex-clean/AGENTS.override.md"
runo apply
t "fallback also taken: reported" has "$OUT" "$H/.codex-clean/AGENTS.override.md exists and is not our link"
t "fallback also taken: both files untouched" test "$(cat "$H/.codex-clean/AGENTS.md")$(cat "$H/.codex-clean/AGENTS.override.md")" = mine"mine2"
rm "$H/.codex-clean/hooks.json"
echo mine >"$H/.codex-clean/hooks.json"
runo apply
t "a hooks.json that is not our link is reported" has "$OUT" "$H/.codex-clean/hooks.json exists and is not our link"
t "...and left alone" test "$(cat "$H/.codex-clean/hooks.json")" = mine

# ---------------------------------------------------------------------------------------------
echo "-- symlinked settings.json and the one-time backup"
mkhome
mkdir -p "$H/dotfiles"
printf '{\n  "theme": "dark"\n}\n' >"$H/dotfiles/claude-settings.json"
chmod 640 "$H/dotfiles/claude-settings.json"
cp "$H/dotfiles/claude-settings.json" "$WORK/settings.orig"
ln -s "$H/dotfiles/claude-settings.json" "$H/.claude/settings.json"
runo apply
t "settings.json is still a symlink" islink "$H/.claude/settings.json" "$H/dotfiles/claude-settings.json"
t "the real file got the hooks" jsel "$H/dotfiles/claude-settings.json" 'd["theme"] == "dark" and "PreToolUse" in d["hooks"]'
t "backup sits beside the real file" cmp -s "$H/dotfiles/claude-settings.json.before-agents-setup" "$WORK/settings.orig"
t "no backup next to the link" test ! -e "$H/.claude/settings.json.before-agents-setup"
t "file mode kept" test "$(ls -l "$H/dotfiles/claude-settings.json" | cut -c1-10)" = "-rw-r-----"
runo disable guard
t "disabling changed the file again" jsel "$H/dotfiles/claude-settings.json" 'not any("/modules/guard/" in h["command"] for g in d["hooks"].get("PreToolUse", []) for h in g["hooks"])'
t "the backup is still the original" cmp -s "$H/dotfiles/claude-settings.json.before-agents-setup" "$WORK/settings.orig"
t "a normal write: ends with a newline, indent 2" bash -c "tail -c1 '$H/dotfiles/claude-settings.json' | od -c | grep -q '\\\\n' && grep -q '^  \"theme\"' '$H/dotfiles/claude-settings.json'"
t "no temp file left" test -z "$(ls "$H"/dotfiles | grep tmp)"

# ---------------------------------------------------------------------------------------------
echo "-- plugins: toggling and missing"
mkhome
cat >"$H/.claude/plugins/installed_plugins.json" <<'JSON'
{"version": 2, "plugins": {"pstack@cursor-plugins": []}}
JSON
rm "$H/.claude-b/plugins/installed_plugins.json"
cat >"$H/.codex/config.toml" <<'TOML'
model = "gpt"  # keep me
[plugins."pstack@pstack-claude"]
enabled = false  # a comment
[other]
x = 1
TOML
cp "$H/.codex/config.toml" "$WORK/codex.orig"
runo apply
t "missing plugin makes apply exit 1" test "$RC" -eq 1
t "claude: exact problem line" hasline "$OUT" "  problem: plugin truthstone@truthstone is not installed in $H/.claude (run: setup install-plugins)"
t "claude-b: no installed_plugins.json means not installed" has "$OUT" "plugin pstack@cursor-plugins is not installed in $H/.claude-b"
t "codex: missing table is the same problem" has "$OUT" "plugin truthstone@truthstone is not installed in $H/.codex (run: setup install-plugins)"
t "claude: installed plugin enabled, missing one not created" jsel "$H/.claude/settings.json" 'd["enabledPlugins"] == {"pstack@cursor-plugins": True}'
t "codex: enabled toggled, comment kept" cmp -s "$H/.codex/config.toml" <(sed 's/enabled = false/enabled = true/' "$WORK/codex.orig")
runo disable pstack
t "claude: disabled module sets the flag false" jsel "$H/.claude/settings.json" 'd["enabledPlugins"]["pstack@cursor-plugins"] is False'
t "codex: disabled module toggles back, every other byte kept" cmp -s "$H/.codex/config.toml" "$WORK/codex.orig"
runo disable truthstone
t "off module with no key: no key created" jsel "$H/.claude/settings.json" '"truthstone@truthstone" not in d["enabledPlugins"]'
runo enable pstack
t "enabling again sets true" jsel "$H/.claude/settings.json" 'd["enabledPlugins"]["pstack@cursor-plugins"] is True'
t "enabling again toggles codex back" cmp -s "$H/.codex/config.toml" <(sed 's/enabled = false/enabled = true/' "$WORK/codex.orig")

# ---------------------------------------------------------------------------------------------
echo "-- pstack: Claude profiles move from the port to the original, Codex keeps the port"
mkhome
for c in .claude:pinned .claude-b:inherit; do # the old state: link in the root, line in CLAUDE.md
  ln -s "$M/pstack/models.${c#*:}.md" "$H/${c%:*}/pstack-models.md"
  printf '# mine\n@~/.agents/modules/pstack/models.%s.md\n' "${c#*:}" >"$H/${c%:*}/CLAUDE.md"
done
cat >"$H/.claude/plugins/installed_plugins.json" <<'JSON'
{"version": 2, "plugins": {"pstack@pstack-claude": [{"scope": "user"}], "pstack@cursor-plugins": [{"scope": "user"}], "truthstone@truthstone": [{"scope": "user"}]}}
JSON
printf '{"enabledPlugins": {"pstack@pstack-claude": true}}\n' >"$H/.claude/settings.json"
mkdir -p "$H/.claude/rules"
echo mine >"$H/.claude/rules/own.md"
sed -i.bak 's/enabled = false  # a comment/enabled = true  # a comment/' "$H/.codex/config.toml" && rm "$H/.codex/config.toml.bak"
cp "$H/.codex/config.toml" "$WORK/codex-port.orig"
before=$(tree_sum "$H")
runo check
t "old state: check exits 1" test "$RC" -eq 1
t "old state: check reports the port to switch off" hasline "$OUT" "  drift: disable plugin pstack@pstack-claude"
t "old state: check reports the old link" hasline "$OUT" "  drift: remove link $H/.claude/pstack-models.md"
t "old state: check reports the old line" hasline "$OUT" "  drift: remove line from $H/.claude-b/CLAUDE.md: @~/.agents/modules/pstack/models.inherit.md"
t "old state: check changed no file" test "$(tree_sum "$H")" = "$before"
runo apply
t "old state: apply exits 0" test "$RC" -eq 0
t "old state: apply switches the port off once" test "$(printf '%s\n' "$OUT" | grep -c 'disable plugin pstack@pstack-claude')" -eq 1
t "old state: the retired port is never called not installed" hasnt "$OUT" "pstack@pstack-claude is not installed"
t "old state: port off, original on" jsel "$H/.claude/settings.json" 'd["enabledPlugins"] == {"pstack@pstack-claude": False, "pstack@cursor-plugins": True, "truthstone@truthstone": True}'
t "old state: a profile without the port gets no flag for it" jsel "$H/.claude-b/settings.json" '"pstack@pstack-claude" not in d["enabledPlugins"]'
for c in .claude:pinned .claude-b:inherit; do
  t "old state: old link gone (${c%:*})" test ! -L "$H/${c%:*}/pstack-models.md"
  t "old state: old line gone (${c%:*})" bash -c "! grep -q 'modules/pstack/' '$H/${c%:*}/CLAUDE.md'"
  t "old state: the user's CLAUDE.md line kept (${c%:*})" grep -qxF '# mine' "$H/${c%:*}/CLAUDE.md"
  t "old state: rules/pstack-models.md made (${c%:*})" islink "$H/${c%:*}/rules/pstack-models.md" "$M/pstack/models.${c#*:}.md"
done
t "old state: a file already in rules/ is kept" test "$(cat "$H/.claude/rules/own.md")" = mine
t "codex: the port stays on and config.toml keeps every other byte" cmp -s "$H/.codex/config.toml" <(sed 's/^enabled = false$/enabled = true/' "$WORK/codex-port.orig")
t "codex: no pstack link and no pstack hook" test -z "$(inv | grep -E '\.codex.*(pstack-models|modules/pstack/)')"
runo apply
t "old state: second apply prints no changes" test "$OUT" = "Everything matches."
t "old state: claude-b excludes the default pstack sheet" jsel "$H/.claude-b/settings.json" 'H + "/.claude/rules/pstack-models.md" in d["claudeMdExcludes"]'
t "old state: the default profile has no claudeMdExcludes" jsel "$H/.claude/settings.json" '"claudeMdExcludes" not in d'
printf '{"enabledPlugins": {"pstack@pstack-claude": true, "pstack@cursor-plugins": true, "truthstone@truthstone": true}}\n' >"$H/.claude/settings.json"
runo apply
t "the port switched on by hand is switched off again" jsel "$H/.claude/settings.json" 'd["enabledPlugins"]["pstack@pstack-claude"] is False'
"$PYTHON" -c 'import re, sys; p = sys.argv[1]; t = open(p).read(); open(p, "w").write(re.sub(r"\[plugins\.\"pstack@pstack-claude\"\]\n[^\[]*", "", t))' "$H/.codex-clean/config.toml"
t "codex-clean: the port table is gone" bash -c "! grep -q pstack-claude '$H/.codex-clean/config.toml'"
runo apply
t "codex still asks for the port" has "$OUT" "plugin pstack@pstack-claude is not installed in $H/.codex-clean (run: setup install-plugins)"
t "...and no Claude profile does" hasnt "$OUT" "plugin pstack@pstack-claude is not installed in $H/.claude"

# ---------------------------------------------------------------------------------------------
echo "-- install-plugins with stub binaries"
mkhome
rm "$H/.claude/plugins/installed_plugins.json" "$H/.claude-b/plugins/installed_plugins.json"
rm "$H/.codex/config.toml" "$H/.codex-clean/config.toml"
mkdir -p "$WORK/bin"
cat >"$WORK/bin/claude-stub" <<'SH'
#!/bin/sh
echo "ARGS $(basename "$0") $*" >>"$STUB_LOG"
case $(basename "$0") in
  claude-stub) echo "ENV claude CLAUDE_CONFIG_DIR=${CLAUDE_CONFIG_DIR-UNSET}" >>"$STUB_LOG" ;;
  *) echo "ENV codex CODEX_HOME=${CODEX_HOME-UNSET}" >>"$STUB_LOG" ;;
esac
[ "${STUB_FAIL_MARKET:-}" = 1 ] && [ "$2" = marketplace ] && exit 1
exit 0
SH
chmod +x "$WORK/bin/claude-stub"
cp "$WORK/bin/claude-stub" "$WORK/bin/codex-stub"
ref() { # ref <module> <kind> <plugin id>: the ref that module's target holds the plugin at
  "$PYTHON" -c 'import json, sys
d = json.load(open(sys.argv[1]))
print([e["ref"] for e in d["targets"][sys.argv[2]]["plugins"] if e["id"] == sys.argv[3]][0])' "$H/.agents/modules/$1/module.json" "$2" "$3"
}
PREF=$(ref pstack claude pstack@cursor-plugins)
CREF=$(ref pstack codex pstack@pstack-claude)
TREF=$(ref truthstone claude truthstone@truthstone)
LOG="$WORK/stub.log"
: >"$LOG"
OUT=$(STUB_LOG="$LOG" AGENTS_CLAUDE_BIN="$WORK/bin/claude-stub" AGENTS_CODEX_BIN="$WORK/bin/codex-stub" CLAUDE_CONFIG_DIR=/leak "$PYTHON" "$SETUP" --home "$H" install-plugins 2>&1)
RC=$?
t "claude marketplace add with source#ref" grep -qxF "ARGS claude-stub plugin marketplace add cursor/plugins#$PREF" "$LOG"
t "claude install with --scope user" grep -qxF "ARGS claude-stub plugin install pstack@cursor-plugins --scope user" "$LOG"
t "claude: the retired port is never installed" bash -c "! grep -q 'claude-stub.*pstack-claude' '$LOG'"
t "truthstone is installed too" grep -qxF "ARGS claude-stub plugin install truthstone@truthstone --scope user" "$LOG"
t "truthstone ref used" grep -qxF "ARGS claude-stub plugin marketplace add tohin003/Truthstone#$TREF" "$LOG"
t "codex marketplace add with --ref" grep -qxF "ARGS codex-stub plugin marketplace add michael-denyer/pstack-claude --ref $CREF" "$LOG"
t "codex plugin add" grep -qxF "ARGS codex-stub plugin add pstack@pstack-claude" "$LOG"
t "CLAUDE_CONFIG_DIR is unset for the default profile" test "$(grep -cxF 'ENV claude CLAUDE_CONFIG_DIR=UNSET' "$LOG")" -eq 4
t "CLAUDE_CONFIG_DIR is the profile dir for the others" test "$(grep -cxF "ENV claude CLAUDE_CONFIG_DIR=$H/.claude-b" "$LOG")" -eq 4
t "the leaked value never reaches a claude run" test "$(grep -c 'CLAUDE_CONFIG_DIR=/leak' "$LOG")" -eq 0
t "CODEX_HOME is set for each codex home" test "$(grep -cxF "ENV codex CODEX_HOME=$H/.codex" "$LOG")" -eq 4 -a "$(grep -cxF "ENV codex CODEX_HOME=$H/.codex-clean" "$LOG")" -eq 4
t "commands are echoed" has "$OUT" "plugin marketplace add 'cursor/plugins#$PREF'"
t "apply runs after the install (and reports the still-missing plugin)" has "$OUT" "is not installed in $H/.claude"
t "exit 1 while plugins remain missing" test "$RC" -eq 1
: >"$LOG"
OUT=$(STUB_LOG="$LOG" STUB_FAIL_MARKET=1 AGENTS_CLAUDE_BIN="$WORK/bin/claude-stub" AGENTS_CODEX_BIN="$WORK/bin/codex-stub" "$PYTHON" "$SETUP" --home "$H" install-plugins 2>&1)
t "a failing marketplace add does not stop the install" grep -qxF "ARGS claude-stub plugin install pstack@cursor-plugins --scope user" "$LOG"
t "a failing marketplace add does not stop codex either" grep -qxF "ARGS codex-stub plugin add pstack@pstack-claude" "$LOG"
OUT=$(env -u AGENTS_CLAUDE_BIN -u AGENTS_CODEX_BIN PATH=/usr/bin:/bin "$PYTHON" "$SETUP" --home "$H" install-plugins 2>&1)
RC=$?
t "missing claude binary is a problem line" has "$OUT" "claude not found"
t "missing codex binary is a problem line" has "$OUT" "codex not found"
t "missing binaries do not crash" hasnt "$OUT" "Traceback"
t "missing binaries exit 1" test "$RC" -eq 1
OUT=$(STUB_LOG="$LOG" AGENTS_CLAUDE_BIN="$WORK/no/such/claude" AGENTS_CODEX_BIN="$WORK/no/such/codex" "$PYTHON" "$SETUP" --home "$H" install-plugins 2>&1)
t "an unrunnable binary does not crash" hasnt "$OUT" "Traceback"
# with everything installed there is nothing to do
mkhome
: >"$LOG"
OUT=$(STUB_LOG="$LOG" AGENTS_CLAUDE_BIN="$WORK/bin/claude-stub" AGENTS_CODEX_BIN="$WORK/bin/codex-stub" "$PYTHON" "$SETUP" --home "$H" install-plugins 2>&1)
RC=$?
t "nothing missing: no binary is run" test ! -s "$LOG"
t "nothing missing: exit 0" test "$RC" -eq 0

# ---------------------------------------------------------------------------------------------
echo "-- bad inputs"
mkhome
printf '{ nope' >"$H/.claude/settings.json"
mkdir "$H/.agents/modules/fxjson" "$H/.agents/modules/fxbad"
printf '{ not json' >"$H/.agents/modules/fxjson/module.json"
printf '{"description": "x", "targets": {"claude": {"links": [{"from": "missing/*.md", "to": "x/"}]}}}\n' >"$H/.agents/modules/fxbad/module.json"
runo apply
t "bad input exits 1" test "$RC" -eq 1
t "invalid settings.json is reported" has "$OUT" "$H/.claude/settings.json is not valid JSON"
t "invalid settings.json is left alone" test "$(cat "$H/.claude/settings.json")" = "{ nope"
t "invalid settings.json: other parts still applied" islink "$H/.claude/agents/builder.md" "$H/.agents/modules/roles/claude-pinned/builder.md"
t "other profile's settings still written" jsel "$H/.claude-b/settings.json" '"PreToolUse" in d["hooks"]'
t "invalid manifest is reported for its module" has "$OUT" "module fxjson"
t "a from that matches nothing is reported" has "$OUT" "from 'missing/*.md' matches nothing"
t "no crash" hasnt "$OUT" "Traceback"
runo apply
t "second apply repeats the problems but changes nothing" test "$(printf '%s\n' "$OUT" | grep -c 'drift\|^  link\|^  add')" -eq 0

# ---------------------------------------------------------------------------------------------
echo "-- other kind and {file}"
mkhome
FX="$H/.agents/modules/fxo"
mkdir -p "$FX"
echo x >"$FX/x.md"
printf '{"description": "x", "targets": {"other": {"links": [{"from": "x.md", "to": "x-{file}", "fallback_to": "y-{file}"}]}}}\n' >"$FX/module.json"
echo foreign >"$H/.copilot/x-copilot-instructions.md"
echo mine >"$H/.amp/AGENTS.md"
runo apply
t "{file} in to: the default name" islink "$H/.amp/x-AGENTS.md" "$FX/x.md"
t "{file} in fallback_to: used when to is taken" islink "$H/.copilot/y-copilot-instructions.md" "$FX/x.md"
t "the foreign file at to is untouched" test "$(cat "$H/.copilot/x-copilot-instructions.md")" = foreign
t "other kind: a foreign agreement file is reported" has "$OUT" "$H/.amp/AGENTS.md exists and is not our link (left alone)"
t "other kind: ...and left alone" test "$(cat "$H/.amp/AGENTS.md")" = mine
t "other kind: ...and apply exits 1" test "$RC" -eq 1
runo disable fxo
t "disable fxo removes its {file} links" test ! -L "$H/.amp/x-AGENTS.md" -a ! -L "$H/.copilot/y-copilot-instructions.md"
t "disable fxo keeps the agreement link" islink "$H/.copilot/copilot-instructions.md" "$M/agreement/AGENTS.md"

# ---------------------------------------------------------------------------------------------
echo "-- gemini"
py_cmd() { printf 'f="$HOME/.agents/modules/%s"; [ -f "$f" ] && command -v python3 >/dev/null 2>&1 && exec python3 "$f" %s; cat >/dev/null; exit 0' "$1" "$2"; }
sh_cmd() { printf 'f="$HOME/.agents/modules/%s"; [ -f "$f" ] && exec sh "$f" %s; cat >/dev/null; exit 0' "$1" "$2"; }
for k in gemini agy; do
  eval "GUARD_$k=\$(py_cmd guard/guard.py --$k) STOP_$k=\$(py_cmd verify/stop-gate.py --$k)"
  eval "NOTE_$k=\$(sh_cmd lessons/session-note.sh --$k) VNOTE_$k=\$(sh_cmd verify/session-note.sh --$k)"
  export "GUARD_$k" "STOP_$k" "NOTE_$k" "VNOTE_$k"
done
mkhome
S="$H/.gemini/settings.json"
cat >"$S" <<'JSON'
{
  "security": {"auth": {"selectedType": "x"}},
  "hooks": {"BeforeTool": [{"matcher": "write_file", "hooks": [{"type": "command", "command": "echo foreign"}]}]}
}
JSON
echo "# mine" >"$H/.gemini/GEMINI.md"
FOREIGN='{"matcher": "write_file", "hooks": [{"type": "command", "command": "echo foreign"}]}'
export FOREIGN
runo apply
t "gemini: apply exits 0" test "$RC" -eq 0
t "gemini: AGENTS.md link" islink "$H/.gemini/AGENTS.md" "$M/agreement/AGENTS.md"
t "gemini: GEMINI.md untouched" test "$(cat "$H/.gemini/GEMINI.md")" = "# mine"
t "gemini: a missing fileName starts from the default" jsel "$S" 'd["context"] == {"fileName": ["GEMINI.md", "AGENTS.md"]}'
t "gemini: other keys kept" jsel "$S" 'd["security"] == {"auth": {"selectedType": "x"}}'
t "gemini: guard on BeforeTool, milliseconds" jsel "$S" '{"matcher": "^(run_shell_command|read_file)$", "hooks": [{"type": "command", "command": E["GUARD_gemini"], "timeout": 10000}]} in d["hooks"]["BeforeTool"]'
t "gemini: foreign BeforeTool hook kept" jsel "$S" 'json.loads(E["FOREIGN"]) in d["hooks"]["BeforeTool"] and len(d["hooks"]["BeforeTool"]) == 2'
t "gemini: stop gate on AfterAgent, milliseconds" jsel "$S" 'd["hooks"]["AfterAgent"] == [{"hooks": [{"type": "command", "command": E["STOP_gemini"], "timeout": 15000}]}]'
t "gemini: both session notes" jsel "$S" 'd["hooks"]["SessionStart"] == [{"hooks": [{"type": "command", "command": E["NOTE_gemini"], "timeout": 10000}]}, {"hooks": [{"type": "command", "command": E["VNOTE_gemini"], "timeout": 10000}]}]'
t "gemini: agent-retro skill" islink "$H/.gemini/skills/agent-retro" "$M/lessons/skills/agent-retro"
t "gemini: agent-project-setup skill" islink "$H/.gemini/skills/agent-project-setup" "$M/project-setup/skills/agent-project-setup"
runo apply
t "gemini: second apply prints no changes" test "$OUT" = "Everything matches."
runo disable agreement
t "gemini: removal takes the key and its emptied parent out" jsel "$S" 'dict((k, v) for k, v in d.items() if k != "hooks") == {"security": {"auth": {"selectedType": "x"}}}'
t "gemini: removal drops the AGENTS.md link" test ! -L "$H/.gemini/AGENTS.md"
runo enable agreement
runo disable guard
t "gemini: disable guard leaves the foreign hook alone" jsel "$S" 'd["hooks"]["BeforeTool"] == [json.loads(E["FOREIGN"])]'
runo disable verify
runo disable lessons
t "gemini: with the hook modules off only the foreign hook is left" jsel "$S" 'd["hooks"] == {"BeforeTool": [json.loads(E["FOREIGN"])]}'
t "gemini: disable lessons drops its skill link" test ! -L "$H/.gemini/skills/agent-retro"
mkhome
S="$H/.gemini/settings.json"
printf '{"context": {"fileName": ["GEMINI.md", "CONTEXT.md"], "includeDirectories": ["/x"]}}\n' >"$S"
runo apply
t "gemini: our name is added after the user's entries" jsel "$S" 'd["context"] == {"fileName": ["GEMINI.md", "CONTEXT.md", "AGENTS.md"], "includeDirectories": ["/x"]}'
runo disable agreement
t "gemini: removal keeps the user's extra entry and sibling keys" jsel "$S" 'd["context"] == {"fileName": ["GEMINI.md", "CONTEXT.md"], "includeDirectories": ["/x"]}'
mkhome
S="$H/.gemini/settings.json"
printf '{"context": "x"}\n' >"$S"
runo apply
t "gemini: a context that is not an object is a problem" has "$OUT" "settings.json context.fileName is not a list; left alone"
t "gemini: ...and is left as it was" jsel "$S" 'd["context"] == "x"'
t "gemini: ...without a crash" hasnt "$OUT" "Traceback"

# ---------------------------------------------------------------------------------------------
echo "-- antigravity hooks"
mkhome
GEN="$H/.agents/.generated/antigravity/.gemini/config/hooks.json"
runo apply
t "antigravity: hooks.json links to the generated file" islink "$H/.gemini/config/hooks.json" "$GEN"
t "antigravity: generated file in the exact schema" jsel "$GEN" 'd == {"tstack": {
  "PreToolUse": [{"matcher": "^(run_command|view_file|read_file)$", "hooks": [{"type": "command", "command": E["GUARD_agy"], "timeout": 10}]}],
  "SessionStart": [{"type": "command", "command": E["NOTE_agy"], "timeout": 10}, {"type": "command", "command": E["VNOTE_agy"], "timeout": 10}],
  "Stop": [{"type": "command", "command": E["STOP_agy"], "timeout": 15}]}}'
runo disable guard
t "antigravity: disable guard drops PreToolUse only" jsel "$GEN" 'sorted(d["tstack"]) == ["SessionStart", "Stop"]'
runo disable verify
runo disable lessons
t "antigravity: no hook modules on, no generated file" test ! -e "$GEN"
t "antigravity: ...and no hooks.json link" test ! -L "$H/.gemini/config/hooks.json"
t "antigravity: the agreement link stays" islink "$H/.gemini/config/AGENTS.md" "$M/agreement/AGENTS.md"
for m in guard verify lessons; do runo enable "$m"; done
t "antigravity: enable brings the link back" islink "$H/.gemini/config/hooks.json" "$GEN"
mkhome
printf '{"pstack-routing": {}}\n' >"$H/.gemini/config/hooks.json"
runo apply
t "antigravity: a foreign hooks.json is reported" has "$OUT" "$H/.gemini/config/hooks.json exists and is not our link (left alone)"
t "antigravity: ...and left alone" test "$(cat "$H/.gemini/config/hooks.json")" = '{"pstack-routing": {}}'

# ---- found in review -----------------------------------------------------------------------
mkhome
runo apply
# a changed matcher or timeout in a manifest reaches the profile
"$PYTHON" - "$M/guard/module.json" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
d["targets"]["claude"]["hooks"][0].update(matcher="Bash|Shell", timeout=30)
json.dump(d, open(sys.argv[1], "w"))
PYEOF
runo check
t "check sees a changed hook matcher as drift" test "$RC" -eq 1
runo apply
t "apply updates the hook group" jsel "$H/.claude/settings.json" '[g for g in d["hooks"]["PreToolUse"] if "/.agents/modules/guard/" in g["hooks"][0]["command"]] == [{"matcher": "Bash|Shell", "hooks": [{"type": "command", "command": E["GUARD_CMD"], "timeout": 30}]}]'
runo apply
t "and then it is stable" test "$OUT" = "Everything matches."
# a Codex config.toml gets a one-time copy and is replaced, not rewritten in place
cfg=$(ls "$H"/.codex*/config.toml 2>/dev/null | head -n 1)
if [ -n "$cfg" ]; then
  rm -f "$cfg.before-agents-setup"
  cp "$cfg" "$WORK/cfg.orig"
  runo disable pstack
  t "config.toml backup made on first change" cmp -s "$cfg.before-agents-setup" "$WORK/cfg.orig"
  t "no temp file left beside config.toml" test ! -e "$cfg.tmp-agents-setup"
  runo enable pstack
fi
# a CLAUDE.md that cannot be read is a problem, never an empty file
printf 'precious\n' >"$H/.claude-b/CLAUDE.md"
chmod 000 "$H/.claude-b/CLAUDE.md"
runo apply
chmod 644 "$H/.claude-b/CLAUDE.md"
t "an unreadable CLAUDE.md is reported" has "$OUT" "cannot read $H/.claude-b/CLAUDE.md"
t "an unreadable CLAUDE.md keeps its content" test "$(cat "$H/.claude-b/CLAUDE.md")" = "precious"
t "no crash on an unreadable file" hasnt "$OUT" "Traceback"
# deleting a module whose folder nobody else uses still removes its links
runo apply
t "roles are linked before the delete" test -L "$H/.claude/agents/builder.md"
rm -rf "$M/roles"
runo apply
t "deleted roles module: its links are gone" test ! -L "$H/.claude/agents/builder.md"
t "deleted roles module: codex links are gone" test "$(find "$H"/.codex* -maxdepth 2 -name 'builder.toml' | wc -l | tr -d ' ')" -eq 0

# ---------------------------------------------------------------------------------------------
echo "-- no profile folder yet"
mkhome
rmdir "$H/.claude/plugins" 2>/dev/null; rm -rf "$H/.claude" "$H/.claude-b" "$H/.codex" "$H/.codex-clean" "$H/.gemini" "$H/.kiro" "$H/.amp" "$H/.copilot"
NOPROF="No tool folder from profiles.json exists yet. Start each tool once, then run \`setup apply\` again."
runo apply
t "no profile folder: apply says so" has "$OUT" "$NOPROF"
t "no profile folder: apply exits 1" test "$RC" -eq 1
t "no profile folder: apply counts one thing" has "$OUT" "1 thing(s) need attention."
runo check
t "no profile folder: check says so" has "$OUT" "$NOPROF"
t "no profile folder: check exits 1" test "$RC" -eq 1
runo status
t "no profile folder: status says so" has "$OUT" "$NOPROF"
mkdir -p "$H/.amp"
runo apply
t "one profile folder: no such line" hasnt "$OUT" "No tool folder"
t "one profile folder: apply exits 0" test "$RC" -eq 0

# ---------------------------------------------------------------------------------------------
echo "-- roles module test"
mkhome
cp -R "$SRC/modules/roles" "$WORK/roles$N"
t "roles test passes on the real copies" sh "$WORK/roles$N/test.sh"
printf 'extra\n' >>"$WORK/roles$N/claude-pinned/builder.md"
out=$(sh "$WORK/roles$N/test.sh" 2>&1); rc=$?
t "roles test fails on a changed pinned role" test "$rc" -ne 0
t "roles test names the stale copy" has "$out" "claude-inherit/builder.md differs"
t "roles test says to run apply" has "$out" "run ~/.agents/setup apply"
rm "$WORK/roles$N/claude-pinned/verifier.md"; touch "$WORK/roles$N/claude-pinned/new.md"
out=$(sh "$WORK/roles$N/test.sh" 2>&1)
t "roles test names a copy with no pinned role" has "$out" "claude-inherit/verifier.md has no claude-pinned role"
t "roles test names a pinned role with no copy" has "$out" "claude-inherit/new.md is missing"

echo
echo "$PASS of $TOTAL setup cases passed"
[ "$PASS" -eq "$TOTAL" ]
