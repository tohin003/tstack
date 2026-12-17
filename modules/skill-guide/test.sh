#!/bin/sh
# ~/.agents/modules/skill-guide/test.sh: self-test for skill-guide.
#
# Runs a copy of the script in a temporary HOME with a made-up profile, so no real profile is read.
# Prints "N of M skill-guide cases passed" and exits 0 only when every case passed.
#   sh ~/.agents/modules/skill-guide/test.sh

set -u
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)
n=0
fail=0
unset CLAUDE_CONFIG_DIR CODEX_HOME

eq() { # eq <label> <want> <got>
  n=$((n + 1))
  if [ "$2" != "$3" ]; then
    fail=$((fail + 1))
    printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"
  fi
}
has() { printf '%s\n' "$2" | grep -qF -- "$3" && r=1 || r=0; eq "$1" 1 "$r"; }
hasnt() { printf '%s\n' "$2" | grep -qF -- "$3" && r=1 || r=0; eq "$1" 0 "$r"; }

# A private copy of the module (script, guide, pstack list) so rows can change.
M="$tmp/mod"
mkdir -p "$M/skill-guide/skills/skill-guide" "$M/pstack"
cp "$here/skill-guide" "$M/skill-guide/"
cat >"$M/skill-guide/skills/skill-guide/guide.md" <<'G'
# Guide
## Moments
- Plan is vague → `sharpen`, `autoone`
- Money is about to ship → `interrogate`, `ghost`
- Nothing fits → `autoone`
## Rows
| Skill | What | When | Price |
|---|---|---|---|
| `sharpen` | Sharpens | Vague | 1 |
| `autoone` | Auto | Always | 1 |
| `overme` | Overridden | Never | 1 |
G
cat >"$M/pstack/SKILLS.md" <<'S'
| Skill | What | When | Price |
|---|---|---|---|
| `interrogate` | Attacks | Risky | 3 |
| `tdd` **auto** | Tests | Bugs | 1 |
- `principle-x` **auto**: a principle.
S
SG="$M/skill-guide/skill-guide"

H="$tmp/home"
P="$H/.claude-a"
UUID=11111111-2222-3333-4444-555555555555
mkskill() { # mkskill <dir> <name> [frontmatter line]
  mkdir -p "$1/$2"
  printf -- '---\nname: %s\ndescription: >\n  Does %s well. Second sentence.\n%s\n---\nbody\n' "$2" "$2" "${3:-}" >"$1/$2/SKILL.md"
}
mkdir -p "$P/plugins" "$H/work"
mkskill "$P/skills" sharpen 'disable-model-invocation: true'
mkskill "$P/skills" autoone
mkskill "$P/skills" overme
mkskill "$P/skills" offone
mkskill "$P/skills" interrogate 'disable-model-invocation: true'
mkskill "$P/skills" brandnew 'disable-model-invocation: true'
mkskill "$P/skills/synced/aaa_$UUID" synced1 'disable-model-invocation: true'
mkskill "$P/skills/synced/aaa_99999999-0000-0000-0000-000000000000" oldlogin
mkskill "$H/plug1/skills" tdd
mkskill "$H/plug2/skills" deadplug
cat >"$P/plugins/installed_plugins.json" <<J
{"version":2,"plugins":{"pstack@m":[{"installPath":"$H/plug1"}],"dead@m":[{"installPath":"$H/plug2"}]}}
J
cat >"$P/settings.json" <<J
{"enabledPlugins":{"pstack@m":true,"dead@m":false},"skillOverrides":{"overme":"user-invocable-only","offone":"off"}}
J
mkskill "$H/work/.claude/skills" projskill 'disable-model-invocation: true'
now=$(python3 -c 'import time;print(int(time.time()*1000))')
acct() { # acct <fetchedAtMs> <uuid> <limits json>: write the account file
  cat >"$P/.claude.json" <<J
{"oauthAccount":{"accountUuid":"$UUID"},"cachedUsageUtilization":{"fetchedAtMs":$1,"accountUuid":"$2","utilization":{"limits":$3}}}
J
}
sg() { (cd "$H/work" && HOME="$H" CLAUDE_CONFIG_DIR="$P" sh "$SG" "$@" </dev/null 2>&1); }
sgrc() { (cd "$H/work" && HOME="$H" CLAUDE_CONFIG_DIR="$P" sh "$SG" "$@" </dev/null >/dev/null 2>&1; echo $?); }
acct "$now" "$UUID" '[]'

L=$(sg list)
has "ask by frontmatter" "$L" "sharpen | ask | 1 | Sharpens"
has "auto by default" "$L" "autoone | auto | 1 | Auto"
has "ask by override" "$L" "overme | ask | 1"
hasnt "off is left out" "$L" "offone"
has "enabled plugin skill, row from SKILLS.md" "$L" "tdd | auto | 1 | Tests"
hasnt "disabled plugin is absent" "$L" "deadplug"
has "synced skill of this login" "$L" "synced1 NEW | ask"
hasnt "old login is absent" "$L" "oldlogin"
has "project skill" "$L" "projskill NEW | ask | ? | Does projskill well."
has "no row is NEW with the first sentence" "$L" "brandnew NEW | ask | ? | Does brandnew well."
A=$(sg list --ask)
hasnt "--ask drops auto" "$A" "autoone"
has "--ask keeps ask" "$A" "sharpen"
D=$(sg list tdd)
has "one skill: file" "$D" "$H/plug1/skills/tdd/SKILL.md"
has "one skill: plugin command" "$D" "/pstack:tdd"
eq "unknown name exits 1" 1 "$(sgrc list nosuch)"
eq "plugin:name finds the skill" 0 "$(sgrc list pstack:tdd)"
mkdir -p "$H/nogit/deep"
mkskill "$H/.claude/skills" otheracct
hasnt "the home folder's .claude is not the project's" "$(cd "$H/nogit/deep" && HOME="$H" CLAUDE_CONFIG_DIR="$P" sh "$SG" list </dev/null 2>&1)" "otheracct"

H1=$(sg hook)
has "hook: paragraph" "$H1" "These skills wait for the user"
has "hook: look again before the last message" "$H1" "before your last message"
rem() { printf '%s' "$1" | (cd "$H/work" && HOME="$H" CLAUDE_CONFIG_DIR="$P" sh "$SG" remind 2>&1; echo "rc=$?"); }
has "remind: one line" "$(rem '{"prompt":"fix the refund"}')" "skill-guide:"
has "remind: the usage check for a run alone" "$(rem '{"prompt":"fix the refund"}')" "skill-guide usage"
has "hook: the usage check for a run alone" "$H1" "usage check"
eq "remind: one line only" 2 "$(rem '{"prompt":"fix the refund"}' | wc -l | tr -d ' ')"
eq "remind: nothing for a worker" "rc=0" "$(rem '{"prompt":"Act as the implementation sub-agent.\nRole: builder-fast\nDo it."}')"
has "remind: broken input is no error" "$(rem '{broken')" "rc=0"
for p in "Goal: fix it" "dont stop until its finished" "do not stop until it is done" "I am leaving now, do it" "i'm going to sleep, build it" "finish this alone" "keep going until all tests pass" "/loop fix the tests" "work on it while i am away"; do
  has "remind: a run alone: $p" "$(rem "{\"prompt\":\"$p\"}")" "Your final report needs a line"
done
for p in "fix the refund" "what is our goal here?" "do not deploy until it is reviewed" "the server does not stop"; do
  hasnt "remind: not a run alone: $p" "$(rem "{\"prompt\":\"$p\"}")" "Your final report needs a line"
done
eq "remind: a run alone is one line too" 2 "$(rem '{"prompt":"Goal: fix it"}' | wc -l | tr -d ' ')"
eq "remind: a worker with a goal gets nothing" "rc=0" "$(rem '{"prompt":"Role: builder\nGoal: fix it"}')"
has "hook: ask skill kept" "$H1" '`sharpen`'
hasnt "hook: auto skill dropped" "$H1" "autoone"
has "hook: price 3 marked" "$H1" '`interrogate` (3)'
hasnt "hook: missing skill dropped" "$H1" "ghost"
hasnt "hook: a line with none left is dropped" "$H1" "Nothing fits"
has "hook: New line" "$H1" "New, without a row in the guide: brandnew, synced1."
hasnt "hook: project skills are not New" "$H1" "projskill"
# a new folder shows up with no other change, and leaves the New line once it has a row
mkskill "$P/skills" fresh 'disable-model-invocation: true'
has "new folder in list" "$(sg list)" "fresh NEW"
has "new folder in the New line" "$(sg hook)" "brandnew, fresh, synced1."
printf '| `fresh` | Fresh | Now | 2 |\n' >>"$M/skill-guide/skills/skill-guide/guide.md"
hasnt "a row ends New" "$(sg hook)" "fresh"
has "list shows the row" "$(sg list)" "fresh | ask | 2 | Fresh"
for i in 1 2 3 4 5 6 7; do mkskill "$P/skills" "extra$i"; done
has "New line is capped" "$(sg hook)" "(+4 more)."
rm -rf "$P/skills/sharpen" "$P/skills/interrogate" "$P/skills/overme" "$P/skills/brandnew" "$P/skills/fresh" "$P/skills/synced"
eq "hook prints nothing when nothing to say" "" "$(rm -rf "$P/skills" "$P/plugins"; : >"$M/pstack/SKILLS.md"; printf '# g\n' >"$M/skill-guide/skills/skill-guide/guide.md"; rm "$P/settings.json"; rm -rf "$H/work/.claude"; sg hook)"

# usage
cp "$here/skill-guide" "$M/skill-guide/"
S='{"kind":"session","percent":%s,"resets_at":"2026-12-19T20:00:00+00:00"}'
W='{"kind":"weekly_all","percent":%s,"resets_at":"2026-12-19T20:00:00+00:00"}'
F='{"kind":"weekly_scoped","percent":%s,"resets_at":"2026-12-19T20:00:00+00:00","scope":{"model":{"display_name":"Fable"}}}'
u() { sg usage | tail -1 | cut -d: -f1; }
acct "$now" "$UUID" "[$(printf "$S" 10),$(printf "$W" 50),$(printf "$F" 50)]"
eq "usage: enough" enough "$(u)"
eq "usage: enough exits 0" 0 "$(sgrc usage)"
has "usage: a line per limit" "$(sg usage)" "week Fable: 50% used, resets"
acct "$now" "$UUID" "[$(printf "$S" 80),$(printf "$W" 50)]"
eq "usage: low by session" low "$(u)"
eq "usage: low exits 1" 1 "$(sgrc usage)"
acct "$now" "$UUID" "[$(printf "$S" 10),$(printf "$W" 80)]"
eq "usage: low by week" low "$(u)"
acct "$now" "$UUID" "[$(printf "$W" 10),$(printf "$F" 90)]"
eq "usage: low by a model's week" low "$(u)"
acct "$now" "$UUID" "[$(printf "$W" 10)]"
eq "usage: missing session counts as unused" enough "$(u)"
acct "$now" "$UUID" "[$(printf "$S" 5),{\"kind\":\"weekly_all\",\"percent\":97,\"resets_at\":null}]"
eq "usage: a limit without a reset time still counts" low "$(u)"
acct "$now" "$UUID" "[$(printf "$S" 5)]"
eq "usage: no weekly limit in the record" unknown "$(u)"
acct "$((now - 4000000))" "$UUID" "[$(printf "$W" 10)]"
eq "usage: stale" unknown "$(u)"
eq "usage: unknown exits 1" 1 "$(sgrc usage)"
acct "$now" "99999999-0000-0000-0000-000000000000" "[$(printf "$W" 10)]"
eq "usage: other account" unknown "$(u)"
echo '{"oauthAccount":{"accountUuid":"x"}}' >"$P/.claude.json"
eq "usage: no record" unknown "$(u)"
echo '{broken' >"$P/.claude.json"
eq "usage: broken JSON" unknown "$(u)"
acct "$now" "$UUID" "[$(printf "$W" 10)]"
hasnt "no account id in usage" "$(sg usage)" "$UUID"
hasnt "no account id in list" "$(sg list)" "$UUID"
hasnt "no account id in hook" "$(sg hook)" "$UUID"

# Codex
C="$H/.codex"
mkdir -p "$C/skills/cs1" "$C/skills/cs2/agents" "$C/skills/.system/hid" "$C/sessions/2026/12/18" "$H/work/.agents/skills"
mkskill "$C/skills" cs1 'disable-model-invocation: true'
mkskill "$C/skills" cs2
printf 'policy:\n  allow_implicit_invocation: false\n' >"$C/skills/cs2/agents/openai.yaml"
mkskill "$C/skills" cs3
mkskill "$C/skills/.system" hid
mkskill "$C/plugins/cache/mk/pl/1.0/skills" plskill
printf '[plugins."pl@mk"]\nenabled = true\n[plugins."off@mk"]\nenabled = false\n' >"$C/config.toml"
cg() { (cd "$H/work" && HOME="$H" CODEX_HOME="$C" sh "$SG" "$@" --codex </dev/null 2>&1); }
CL=$(cg list)
has "codex: frontmatter flag" "$CL" "cs1 NEW | ask"
has "codex: openai.yaml flag" "$CL" "cs2 NEW | ask"
has "codex: plain is auto" "$CL" "cs3 NEW | auto"
hasnt "codex: .system skipped" "$CL" "hid"
has "codex: enabled plugin" "$CL" "plskill"
R=$(date -u +%Y-%m-%dT%H:%M:%S.000Z)
printf '%s\n' "{\"timestamp\":\"$R\",\"payload\":{\"rate_limits\":{\"primary\":{\"used_percent\":10.0,\"window_minutes\":300,\"resets_at\":1797173667},\"secondary\":{\"used_percent\":20.0,\"window_minutes\":10080,\"resets_at\":1797173667}}}}" >"$C/sessions/2026/12/18/r.jsonl"
eq "codex: usage enough" enough "$(cg usage | tail -1 | cut -d: -f1)"
has "codex: session line" "$(cg usage)" "session: 10% used"
printf '%s\n' "{\"timestamp\":\"$R\",\"payload\":{\"rate_limits\":{\"primary\":{\"used_percent\":10.0,\"resets_at\":1797173667},\"secondary\":{\"used_percent\":90.0,\"resets_at\":1797173667}}}}" >>"$C/sessions/2026/12/18/r.jsonl"
eq "codex: the last record counts" low "$(cg usage | tail -1 | cut -d: -f1)"
printf '%s\n' "{\"timestamp\":\"$R\",\"payload\":{\"rate_limits\":{\"primary\":{\"used_percent\":10.0,\"resets_at\":null},\"secondary\":{\"used_percent\":5.0,\"resets_at\":null}}}}" >>"$C/sessions/2026/12/18/r.jsonl"
eq "codex: a record without reset times counts" enough "$(cg usage | tail -1 | cut -d: -f1)"

# the real guide and list parse: every row has a name and four cells, every Moments line has a skill
python3 - "$here" <<'PY'
import re, sys
bad = 0
for f in (sys.argv[1] + "/skills/skill-guide/guide.md", sys.argv[1] + "/../pstack/SKILLS.md"):
    for line in open(f, encoding="utf-8"):
        if line.startswith("| `"):
            c = [x.strip() for x in line.strip().strip("|").split("|")]
            if len(c) != 4 or not c[1] or not c[2] or not c[3]:
                bad += 1
                print("bad row:", line.strip())
        elif line.startswith("- ") and "\u2192" in line and not re.search(r"`[^`]+`", line.split("\u2192")[1]):
            bad += 1
            print("bad moment:", line.strip())
sys.exit(1 if bad else 0)
PY
eq "real guide.md and SKILLS.md rows parse" 0 "$?"

echo "$((n - fail)) of $n skill-guide cases passed"
[ "$fail" -eq 0 ]
