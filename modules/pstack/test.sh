#!/bin/sh
# ~/.agents/modules/pstack/test.sh: self-test for session-note.sh.
#
# Gives the note throwaway profiles with a plugins/installed_plugins.json of known content and
# checks what it prints: the paragraph with the plugin's folder and version when the original pstack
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

expect() { # expect <label> <want> <got>
  n=$((n + 1))
  if [ "$2" != "$3" ]; then
    fail=$((fail + 1))
    printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"
  fi
}

want() { # want <path> <version>: the note for a plugin installed there
  printf "pstack (Lauren Tan's own build, %s) is installed at %s. Its skills, all but setup-pstack, do not load through the Skill tool. For a task that is not small (more than one file, a design choice, a bug whose cause is unknown, a performance problem), read %s/docs/harness/claude-code.md once in this session, then %s/skills/poteto-mode/SKILL.md, and follow it. Any other pstack skill is at %s/skills/<name>/SKILL.md. What the user asks and the working agreement come first." \
    "$2" "$1" "$1" "$1" "$1"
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
