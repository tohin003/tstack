#!/bin/sh
# ~/.agents/modules/pstack/test.sh: self-test for session-note.sh.
#
# Gives the note throwaway profiles with a plugins/installed_plugins.json of known content and
# checks what it prints (and that it leaves the skill flags right): the paragraph with the plugin's folder and version when the original pstack
# is installed (in the profile named by CLAUDE_CONFIG_DIR, or ~/.claude under a temporary HOME), and
# nothing in every other case. Touches nothing outside a temporary folder. Prints "N of M pstack
# cases passed" and exits 0 only when every case passed.
#   sh ~/.agents/modules/pstack/test.sh

set -u
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
n=0
fail=0
NOTE="$here/session-note.sh"
FLAGS="$here/skill-flags"

expect() { # expect <label> <want> <got>
  n=$((n + 1))
  if [ "$2" != "$3" ]; then
    fail=$((fail + 1))
    printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"
  fi
}

want() { # want <path> <version>: the note for a plugin installed there
  printf "pstack (Lauren Tan's skills, %s) is at %s. Six of them start by themselves when a task fits; the user starts the others with a slash command (/pstack:<name>), her whole workflow with /pstack:poteto-mode. When the user asks for one by name, read %s/skills/<name>/SKILL.md. The working agreement comes first." \
    "$2" "$1" "$1"
}

plugin() { # plugin <folder>: an installed copy of the original, with its poteto-mode skill
  mkdir -p "$1/skills/poteto-mode"
  echo '# poteto-mode' >"$1/skills/poteto-mode/SKILL.md"
}

record() { # record <profile> <json>: the profile's installed_plugins.json
  mkdir -p "$1/plugins"
  printf '%s\n' "$2" >"$1/plugins/installed_plugins.json"
}

note() { # note <home> [CLAUDE_CONFIG_DIR]: what the note prints with the hook JSON on stdin
  if [ $# -ge 2 ]; then
    printf '{"hook":"SessionStart"}' | env HOME="$1" CLAUDE_CONFIG_DIR="$2" sh "$NOTE" 2>&1
  else
    printf '{"hook":"SessionStart"}' | env -u CLAUDE_CONFIG_DIR HOME="$1" sh "$NOTE" 2>&1
  fi
}

status() { # status <home> [CLAUDE_CONFIG_DIR]: the note's exit status
  if [ $# -ge 2 ]; then
    printf '{}' | env HOME="$1" CLAUDE_CONFIG_DIR="$2" sh "$NOTE" >/dev/null 2>&1
  else
    printf '{}' | env -u CLAUDE_CONFIG_DIR HOME="$1" sh "$NOTE" >/dev/null 2>&1
  fi
  echo $?
}

P="$tmp/cache/cursor-plugins/pstack/1.2.3"
plugin "$P"
installed="{\"version\": 2, \"plugins\": {\"pstack@cursor-plugins\": [{\"scope\": \"user\", \"installPath\": \"$P\", \"version\": \"1.2.3\"}]}}"

# the default profile, ~/.claude under HOME
record "$tmp/home/.claude" "$installed"
expect "~/.claude: the note names the folder and version" "$(want "$P" 1.2.3)" "$(note "$tmp/home")"
expect "~/.claude: the note is one paragraph" 1 "$(note "$tmp/home" | wc -l | tr -d ' ')"
expect "an empty CLAUDE_CONFIG_DIR means ~/.claude" "$(want "$P" 1.2.3)" "$(note "$tmp/home" "")"

# the profile named by CLAUDE_CONFIG_DIR wins over ~/.claude
Q="$tmp/cache/cursor-plugins/pstack/2.0.0"
plugin "$Q"
record "$tmp/work" "{\"plugins\": {\"pstack@cursor-plugins\": [{\"scope\": \"user\", \"installPath\": \"$Q\", \"version\": \"2.0.0\"}]}}"
expect "CLAUDE_CONFIG_DIR: that profile's folder and version" "$(want "$Q" 2.0.0)" "$(note "$tmp/home" "$tmp/work")"
expect "CLAUDE_CONFIG_DIR: an empty profile prints nothing, ~/.claude is not read" "" "$(note "$tmp/home" "$tmp/nowhere")"

# a user install is named before a project one
record "$tmp/both" "{\"plugins\": {\"pstack@cursor-plugins\": [{\"scope\": \"project\", \"projectPath\": \"/x\", \"installPath\": \"$Q\", \"version\": \"2.0.0\"}, {\"scope\": \"user\", \"installPath\": \"$P\", \"version\": \"1.2.3\"}]}}"
expect "the user install comes first" "$(want "$P" 1.2.3)" "$(note "$tmp/home" "$tmp/both")"
record "$tmp/gone-user" "{\"plugins\": {\"pstack@cursor-plugins\": [{\"scope\": \"user\", \"installPath\": \"$tmp/gone\", \"version\": \"9\"}, {\"scope\": \"project\", \"installPath\": \"$Q\", \"version\": \"2.0.0\"}]}}"
expect "a missing user folder falls back to an installed one" "$(want "$Q" 2.0.0)" "$(note "$tmp/home" "$tmp/gone-user")"

# skill-flags: a temporary home with a profile list, two profiles and a marketplace copy
fh="$tmp/fh"
F="$fh/.claude/plugins/cache/cursor-plugins/pstack/1"
M="$fh/.claude/plugins/marketplaces/cursor-plugins/pstack"
mkdir -p "$fh/.agents"
printf '%s\n' '{"profiles": [{"kind": "claude", "dir": "~/.claude"}, {"kind": "claude", "dir": "~/.nope"}, {"kind": "claude", "dir": "~/.nopstack"}, {"kind": "claude", "dir": "~/.broken"}, {"kind": "codex", "dir": "~/.codex"}]}' >"$fh/.agents/profiles.json"
for s in blast-radius tdd typescript-best-practices principle-fix-root-causes principle-prove-it-works principle-test-behavior-not-implementation why bro setup-pstack; do
  for d in "$F" "$M"; do
    mkdir -p "$d/skills/$s"
    if [ "$s" = setup-pstack ]; then
      printf -- '---\nname: %s\n---\n# x\n' "$s" >"$d/skills/$s/SKILL.md"
    else
      printf -- '---\nname: %s\ndisable-model-invocation: false\n---\n# x\ndisable-model-invocation: true\n' "$s" >"$d/skills/$s/SKILL.md"
    fi
  done
done
chmod 640 "$F/skills/why/SKILL.md"
record "$fh/.claude" "{\"plugins\": {\"pstack@cursor-plugins\": [{\"scope\": \"user\", \"installPath\": \"$F\", \"version\": \"1\"}]}}"
mkdir -p "$fh/.nopstack/plugins" "$fh/.broken/plugins"
record "$fh/.nopstack" '{"plugins": {}}'
echo '{ not json' >"$fh/.broken/plugins/installed_plugins.json"
flag() { sed -n 's/^disable-model-invocation: //p' "$F/skills/$1/SKILL.md" | head -1; }
flags() { env HOME="$fh" "$FLAGS" "$@" 2>&1; echo "exit $?"; }
mtimes() { find "$F" -name SKILL.md -exec stat -f '%N %m' {} \; 2>/dev/null || find "$F" -name SKILL.md -exec stat -c '%n %Y' {} \;; }
mkdir -p "$F/skills/poteto-mode"
echo '# poteto-mode' >"$F/skills/poteto-mode/SKILL.md"
sed -i.bak 's/^disable-model-invocation: false/disable-model-invocation: true/' "$F/skills/tdd/SKILL.md"
rm -f "$F/skills/tdd/SKILL.md.bak"

expect "--check finds the wrong flags" "~/.claude: 2 set to user-started, 1 to model-started
exit 1" "$(flags --check)"
expect "--check changes nothing" false "$(flag why)"
expect "a run sets the flags" "~/.claude: 2 set to user-started, 1 to model-started
exit 0" "$(flags)"
expect "the six start by themselves" "false false false false false false" "$(for s in blast-radius tdd typescript-best-practices principle-fix-root-causes principle-prove-it-works principle-test-behavior-not-implementation; do printf '%s ' "$(flag $s)"; done | sed 's/ $//')"
expect "the others wait for a slash command" "true true" "$(flag why) $(flag bro)"
expect "a flag line in the body is untouched" 1 "$(sed -n '/^# x/,$p' "$F/skills/bro/SKILL.md" | grep -c '^disable-model-invocation: true')"
expect "a skill without the line is left alone" "---
name: setup-pstack
---
# x" "$(cat "$F/skills/setup-pstack/SKILL.md")"
expect "the marketplace copy is untouched" "false" "$(sed -n 's/^disable-model-invocation: //p' "$M/skills/why/SKILL.md" | head -1)"
expect "the file mode is kept" 640 "$(stat -f %Lp "$F/skills/why/SKILL.md" 2>/dev/null || stat -c %a "$F/skills/why/SKILL.md")"
before=$(mtimes)
sleep 1
expect "a second run prints nothing" "exit 0" "$(flags)"
expect "a second run changes no mtime" "$before" "$(mtimes)"
expect "--check on a right tree is silent" "exit 0" "$(flags --check)"
awk '!d && /^disable-model-invocation: true/ {print "disable-model-invocation: false"; d=1; next} {print}' "$F/skills/bro/SKILL.md" >"$tmp/bro" && cat "$tmp/bro" >"$F/skills/bro/SKILL.md"
expect "--check finds one wrong flag" "~/.claude: 1 set to user-started, 0 to model-started
exit 1" "$(flags --check)"
expect "a missing profile folder is skipped" "exit 0" "$(flags --profile "$fh/.nope")"
expect "a profile without pstack is skipped" "exit 0" "$(flags --profile "$fh/.nopstack")"
expect "a broken installed_plugins.json is skipped" "exit 0" "$(flags --profile "$fh/.broken")"

# session-note heals the flags and prints the new text
expect "session-note prints the new text" "$(want "$F" 1)" "$(note "$fh" "$fh/.claude")"
expect "session-note leaves the flags right" "true true" "$(flag why) $(flag bro)"

# silence in every other case, and exit 0 in every case
mkdir -p "$tmp/noskill/skills"
record "$tmp/s-other" '{"plugins": {"pstack@pstack-claude": [{"scope": "user", "installPath": "'"$P"'", "version": "1"}]}}'
record "$tmp/s-badjson" '{ not json'
record "$tmp/s-shape" '{"plugins": ["pstack@cursor-plugins"]}'
record "$tmp/s-gone" '{"plugins": {"pstack@cursor-plugins": [{"scope": "user", "installPath": "'"$tmp/gone"'", "version": "1"}]}}'
record "$tmp/s-noskill" '{"plugins": {"pstack@cursor-plugins": [{"scope": "user", "installPath": "'"$tmp/noskill"'", "version": "1"}]}}'
mkdir -p "$tmp/s-norecord"
for s in s-other s-badjson s-shape s-gone s-noskill s-norecord; do
  expect "silent: $s" "" "$(note "$tmp/home" "$tmp/$s")"
  expect "exits 0: $s" 0 "$(status "$tmp/home" "$tmp/$s")"
done
expect "silent: no ~/.claude at all" "" "$(note "$tmp/empty-home")"
expect "exits 0: no ~/.claude at all" 0 "$(status "$tmp/empty-home")"
expect "exits 0: installed" 0 "$(status "$tmp/home")"

# without python3 it prints nothing and still exits 0
mkdir "$tmp/nopy"
ln -s "$(command -v cat)" "$tmp/nopy/cat"
expect "silent without python3" "" "$(printf '{}' | env -u CLAUDE_CONFIG_DIR PATH="$tmp/nopy" HOME="$tmp/home" /bin/sh "$NOTE" 2>&1)"
printf '{}' | env -u CLAUDE_CONFIG_DIR PATH="$tmp/nopy" HOME="$tmp/home" /bin/sh "$NOTE" >/dev/null 2>&1
expect "exits 0 without python3" 0 $?

echo "$((n - fail)) of $n pstack cases passed"
[ "$fail" -eq 0 ]
