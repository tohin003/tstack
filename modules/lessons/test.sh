#!/bin/sh
# ~/.agents/modules/lessons/test.sh: self-test for session-note.sh.
#
# Gives the note a throwaway HOME with a LESSONS.md of known content (the note reads
# $HOME/.agents/modules/lessons/LESSONS.md) and checks what it prints in the three formats: plain
# (no flag, --codex, an unknown flag), --gemini and --agy. Touches nothing outside a temporary
# folder. Prints "N of M lessons cases passed" and exits 0 only when every case passed.
#   sh ~/.agents/modules/lessons/test.sh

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

# mkhome <name> <number of inbox lines>: a HOME whose log has that many lessons waiting
mkhome() {
  mkdir -p "$tmp/$1/.agents/modules/lessons"
  {
    printf '# Lessons\n\n## Inbox\n\n'
    i=0
    while [ "$i" -lt "$2" ]; do
      printf -- '- 2026-12-06 · area · lesson %s\n' "$i"
      i=$((i + 1))
    done
    printf '\n## Promoted\n\n- 2026-11-28 · old lesson, already handled\n'
  } >"$tmp/$1/.agents/modules/lessons/LESSONS.md"
}

note() { # note <home> [flags]: what the note prints with the hook JSON on stdin
  printf '{"hook":"SessionStart"}' | env HOME="$tmp/$1" sh "$NOTE" ${2:-} 2>&1
}

unwrap() { # unwrap <flag>: the line inside the tool's JSON on stdin, after checking the exact keys
  python3 -c '
import json, sys
d = json.load(sys.stdin)
if sys.argv[1] == "--gemini":
    assert list(d) == ["hookSpecificOutput"] and list(d["hookSpecificOutput"]) == ["additionalContext"], d
    print(d["hookSpecificOutput"]["additionalContext"])
else:
    assert list(d) == ["injectSteps"] and len(d["injectSteps"]) == 1, d
    assert list(d["injectSteps"][0]) == ["systemMessage"] and list(d["injectSteps"][0]["systemMessage"]) == ["systemMessage"], d
    print(d["injectSteps"][0]["systemMessage"]["systemMessage"])' "$1"
}

mkhome one 1
mkhome five 5
mkhome none 0
mkdir -p "$tmp/nolog"

one='Lessons inbox (~/.agents/modules/lessons/LESSONS.md): 1 waiting.'
five='Lessons inbox (~/.agents/modules/lessons/LESSONS.md): 5 waiting. Run the agent-retro skill.'

# plain: no flag, --codex and an unknown flag
expect "plain: one lesson waiting" "$one" "$(note one)"
expect "plain: five lessons add the retro hint" "$five" "$(note five)"
expect "--codex is plain" "$one" "$(note one --codex)"
expect "an unknown flag is plain" "$one" "$(note one --nonsense)"

# the tool's JSON
for f in --gemini --agy; do
  expect "$f: one lesson waiting" "$one" "$(note one $f | unwrap $f)"
  expect "$f: five lessons add the retro hint" "$five" "$(note five $f | unwrap $f)"
  expect "$f: the output is one line" 1 "$(note five $f | wc -l | tr -d ' ')"
  expect "$f: an unknown flag next to it changes nothing" "$one" "$(note one "--nonsense $f" | unwrap $f)"
done

# silence when nothing waits (the log of "none" has a promoted line, which never counts), in every format
for f in "" --codex --gemini --agy; do
  expect "empty inbox prints nothing ($f)" "" "$(note none $f)"
  expect "no log prints nothing ($f)" "" "$(note nolog $f)"
done

# exits 0 in every case
for f in "" --gemini --agy; do
  printf '{}' | env HOME="$tmp/five" sh "$NOTE" $f >/dev/null 2>&1
  expect "exits 0 ($f)" 0 $?
  printf '{}' | env HOME="$tmp/nolog" sh "$NOTE" $f >/dev/null 2>&1
  expect "exits 0 with no log ($f)" 0 $?
done

# without python3 the JSON forms print nothing and the plain form still works
mkdir "$tmp/nopy"
for tool in awk cat; do ln -s "$(command -v $tool)" "$tmp/nopy/$tool"; done
for f in --gemini --agy; do
  expect "$f without python3 prints nothing" "" "$(printf '{}' | env PATH="$tmp/nopy" HOME="$tmp/five" /bin/sh "$NOTE" $f 2>&1)"
done
expect "plain without python3 still prints" "$five" "$(printf '{}' | env PATH="$tmp/nopy" HOME="$tmp/five" /bin/sh "$NOTE" 2>&1)"

echo "$((n - fail)) of $n lessons cases passed"
[ "$fail" -eq 0 ]
