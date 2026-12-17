#!/bin/sh
# ~/.agents/modules/memory/test.sh: self-test for memory.py.
#
# Every case runs in a temporary HOME with made-up profiles (~/.agents/profiles.json inside it), so the
# real profiles and the real ~/.agents/memory are never read or written. Prints "N of M memory cases
# passed" and exits 0 only when every case passed.
#   sh ~/.agents/modules/memory/test.sh

set -u
here=$(cd "$(dirname "$0")" && pwd)
MEM="$here/memory.py"
tmp=$(mktemp -d)
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)
n=0
fail=0
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t PYTHONDONTWRITEBYTECODE=1
unset CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR CODEX_HOME CODEX_THREAD_ID CODEX_SESSION_ID

eq() { # eq <label> <want> <got>
  n=$((n + 1))
  if [ "$2" != "$3" ]; then
    fail=$((fail + 1))
    printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"
  fi
}
ok() { # ok <label> <command...>: passes when the command succeeds
  l=$1
  shift
  n=$((n + 1))
  if ! "$@" >/dev/null 2>&1; then
    fail=$((fail + 1))
    printf 'FAIL %s\n' "$l"
  fi
}
has() { printf '%s\n' "$1" | grep -qF -- "$2"; }
hasnt() { ! has "$1" "$2"; }

slug() { printf '%s' "$1" | sed 's/[^A-Za-z0-9]/-/g'; }
mem() { env HOME="$H" python3 "$MEM" "$@" 2>&1; }
snap() { # a listing with types, mtimes and link targets
  python3 -c 'import os, sys
for r, ds, fs in os.walk(sys.argv[1]):
    for x in ds + fs:
        p = os.path.join(r, x)
        s = os.lstat(p)
        print(p, s.st_mode, s.st_mtime_ns, os.readlink(p) if os.path.islink(p) else "")' "$1" | sort
}
sum() { (cd "$1" && find . -type f | sort | while read -r f; do printf '%s ' "$f"; cksum <"$f"; done); }
ago() { python3 -c 'import os, sys, time; t = time.time() - float(sys.argv[2]) * 3600; os.utime(sys.argv[1], (t, t))' "$1" "$2"; }
ms() { python3 -c 'import subprocess, sys, time
t = time.time()
r = subprocess.run(sys.argv[1:], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
print(int((time.time() - t) * 1000), len(r.stdout))' "$@"; }

newhome() { # newhome <name>: a HOME with claude profiles a, b, c (never created), new (empty) and one codex home
  H="$tmp/$1"
  mkdir -p "$H/.agents" "$H/.claude-a" "$H/.claude-b" "$H/.claude-new" "$H/.codex-x"
  cat >"$H/.agents/profiles.json" <<'E'
{"profiles": [
 {"kind": "claude", "dir": "~/.claude-a"}, {"kind": "claude", "dir": "~/.claude-b"},
 {"kind": "claude", "dir": "~/.claude-c"}, {"kind": "claude", "dir": "~/.claude-new"},
 {"kind": "codex", "dir": "~/.codex-x"}, {"kind": "opencode", "dir": "~/.config/opencode"}]}
E
  HS=$(slug "$H")
}
put() { # put <profile> <slug> <file> <text>
  mkdir -p "$H/$1/projects/$2/memory/$(dirname "$3")"
  printf '%s\n' "$4" >"$H/$1/projects/$2/memory/$3"
}

# ---- link: a to j ----------------------------------------------------------------------------
newhome one
S="$HS-Projects-alpha"
put .claude-a "$S" one.md "from a"
put .claude-b "$S" two.md "from b"
put .claude-a "$S" sub/deep.md "deep a"
put .claude-a "$S" same.md "same text"
put .claude-b "$S" same.md "same text"
put .claude-a "$S" diff.md "text of a"
put .claude-b "$S" diff.md "text of b"
ago "$H/.claude-a/projects/$S/memory/diff.md" 5
put .claude-a "$S" MEMORY.md "- shared line
- only a"
put .claude-b "$S" MEMORY.md "- shared line
- only b"
printf -- '- tail without newline' >>"$H/.claude-b/projects/$S/memory/MEMORY.md"
before_a=$(sum "$H/.claude-a/projects/$S/memory")
before_b=$(sum "$H/.claude-b/projects/$S/memory")
# g: scratch and private slugs stay as they are
put .claude-a "$HS--t3-scratch-1" x.md "scratch"
put .claude-a "-private-tmp-foo" y.md "private"
# i: .claude-c does not exist; h: .claude-new never opened the project
out=$(mem link)
A="$H/.claude-a/projects/$S/memory"
B="$H/.claude-b/projects/$S/memory"
N="$H/.claude-new/projects/$S/memory"
ok "a: a's link is a link" test -L "$A"
ok "a: b's link is a link" test -L "$B"
eq "a: a sees the file of b" "from b" "$(cat "$A/two.md")"
eq "a: b sees the file of a" "from a" "$(cat "$B/one.md")"
eq "a: a nested file arrives" "deep a" "$(cat "$B/sub/deep.md")"
printf 'written through a\n' >"$A/new.md"
eq "a: a file written through one link is read through the other" "written through a" "$(cat "$B/new.md")"
eq "b: same name, same content: one copy" 1 "$(ls "$H/.agents/memory/$S" | grep -c '^same')"
ok "b: CONFLICT printed" has "$out" "CONFLICT"
eq "b: a re-merge after a conflict adds nothing" "2 1" "$(printf '%s\n' "$out" | grep -c '^merged') $(printf '%s\n' "$out" | grep -c CONFLICT)"
ok "b: the newer text keeps the name" grep -q "text of b" "$H/.agents/memory/$S/diff.md"
ok "b: the older text survives beside it" grep -q "text of a" "$H"/.agents/memory/"$S"/diff.older-claude-*.md
for line in "- shared line" "- only a" "- only b" "- tail without newline"; do
  eq "c: MEMORY.md has '$line' once" 1 "$(grep -cxF -- "$line" "$H/.agents/memory/$S/MEMORY.md")"
done
eq "d: a's original is kept byte for byte" "$before_a" "$(sum "$A.before-shared")"
eq "d: b's original is kept byte for byte" "$before_b" "$(sum "$B.before-shared")"
ok "g: scratch slug untouched" test -d "$H/.claude-a/projects/$HS--t3-scratch-1/memory" -a ! -L "$H/.claude-a/projects/$HS--t3-scratch-1/memory"
ok "g: private slug untouched" test -d "$H/.claude-a/projects/-private-tmp-foo/memory" -a ! -L "$H/.claude-a/projects/-private-tmp-foo/memory"
ok "g: no store folder for them" test ! -e "$H/.agents/memory/$HS--t3-scratch-1" -a ! -e "$H/.agents/memory/-private-tmp-foo"
eq "h: a profile that never opened the project gets a working link" "from a" "$(cat "$N/one.md")"
ok "i: a missing profile is not created" test ! -e "$H/.claude-c"
snap "$H" >"$tmp/snap1"
eq "e: the second run prints nothing" "" "$(mem link)"
snap "$H" >"$tmp/snap2"
ok "e: the second run changes nothing (listing with mtimes)" cmp -s "$tmp/snap1" "$tmp/snap2"
# j: a link replaced by a real folder with a new file
rm "$A"
mkdir "$A"
echo "late" >"$A/late.md"
out=$(mem link)
ok "j: the link is back" test -L "$A"
eq "j: the new file reached the store" "late" "$(cat "$H/.agents/memory/$S/late.md")"
ok "j: the folder is kept as memory.before-shared-2" test -f "$A.before-shared-2/late.md"
ok "j: a line was printed" test -n "$out"

# ---- f: alias between projects ---------------------------------------------------------------
newhome alias
T="$HS-Projects-target"
Y="$HS-Projects-pebble"
put .claude-a "$T" t.md "target file"
put .claude-b "$T" b.md "only b"
mkdir -p "$H/.claude-a/projects/$Y" "$H/.claude-b/projects/$Y"
ln -s "$H/.claude-a/projects/$T/memory" "$H/.claude-a/projects/$Y/memory"
ln -s "$H/.claude-b/projects/$T/memory" "$H/.claude-b/projects/$Y/memory"
mem link >/dev/null
eq "f: the store keeps the alias" "$T" "$(readlink "$H/.agents/memory/$Y")"
eq "f: the alias shows the target's files" "target file" "$(cat "$H/.claude-a/projects/$Y/memory/t.md")"
eq "f: both names show the same files" "$(ls "$H/.claude-b/projects/$T/memory")" "$(ls "$H/.claude-b/projects/$Y/memory")"
eq "f: the alias is again silent" "" "$(mem link)"

# ---- k: a file that cannot be copied ---------------------------------------------------------
if [ "$(id -u)" -ne 0 ]; then
  newhome bad
  K="$HS-Projects-bad"
  L="$HS-Projects-good"
  put .claude-a "$K" ok.md "fine"
  put .claude-a "$K" locked.md "secret"
  chmod 000 "$H/.claude-a/projects/$K/memory/locked.md"
  put .claude-a "$L" ok.md "fine too"
  out=$(mem link)
  ok "k: the problem is printed" has "$out" "PROBLEM"
  ok "k: the original folder is left as it was" test -d "$H/.claude-a/projects/$K/memory" -a ! -L "$H/.claude-a/projects/$K/memory" -a -f "$H/.claude-a/projects/$K/memory/ok.md"
  ok "k: the other project is linked" test -L "$H/.claude-a/projects/$L/memory"
  chmod 644 "$H/.claude-a/projects/$K/memory/locked.md"
fi

# ---- a: an alias of a project without files; d: one broken project does not stop the rest -----
newhome ali2
T2="$HS-Projects-empty"
Y2="$HS-Projects-aaa-alias"
Z2="$HS-Projects-zzz"
mkdir -p "$H/.claude-a/projects/$T2"
ln -s "$H/.claude-a/projects/$T2/memory" "$(mkdir -p "$H/.claude-a/projects/$Y2" && echo "$H/.claude-a/projects/$Y2/memory")"
put .claude-a "$Z2" z.md "zed"
out=$(mem link)
ok "a: no crash on an alias of an empty project" hasnt "$out" "Traceback"
eq "a: the store holds the alias" "$T2" "$(readlink "$H/.agents/memory/$Y2")"
ok "a: the alias target folder exists" test -d "$H/.agents/memory/$Y2/"
ok "a: the other project was linked" test -L "$H/.claude-a/projects/$Z2/memory"
newhome brk
K2="$HS-Projects-bbb"
Z2="$HS-Projects-zzz"
put .claude-a "$K2" k.md "k"
put .claude-a "$Z2" z.md "zed"
mkdir -p "$H/.agents/memory"
echo "not a folder" >"$H/.agents/memory/$K2"
out=$(mem link)
ok "d: a project that raises prints a PROBLEM line" has "$out" "PROBLEM $K2"
ok "d: the other project is still linked" test -L "$H/.claude-a/projects/$Z2/memory"

# ---- c: a symlink in a memory folder is named; b: a late write is merged ---------------------
newhome sym
S="$HS-Projects-sym"
put .claude-a "$S" one.md "one"
ln -s /etc/hosts "$H/.claude-a/projects/$S/memory/lnk.md"
out=$(mem link)
ok "c: the skipped symlink is named" has "$out" "lnk.md"
eq "c: named once" 1 "$(printf '%s\n' "$out" | grep -c 'lnk.md')"
newhome late
S="$HS-Projects-late"
put .claude-a "$S" one.md "one"
out=$(env HOME="$H" python3 - "$here" "$H/.claude-a/projects/$S/memory" <<'PY' 2>&1
import sys
sys.path.insert(0, sys.argv[1])
import memory
orig, done = memory.merge, []
def merge(src, dst, who, label, out):
    r = orig(src, dst, who, label, out)
    if not done and src == sys.argv[2]:
        done.append(1)
        open(src + "/late.md", "w").write("late\n")
    return r
memory.merge = merge
print("\n".join(memory.link()))
PY
)
eq "b: a file written between merge and rename reaches the store" "late" "$(cat "$H/.agents/memory/$S/late.md" 2>/dev/null)"
ok "b: the late file is reported" has "$out" "1 late file(s)"

# ---- l, m: hook and now, in a git repository -------------------------------------------------
newhome git
R="$H/Projects/repo"
RS=$(slug "$R")
mkdir -p "$R"
cd "$R" || exit 1
git init -q -b main
echo 1 >f
git add f
git commit -qm one
c1=$(git rev-parse HEAD)
git checkout -q -b feat/x
echo 2 >f && git commit -qam two
echo 3 >f && git commit -qam three
NOW="$H/.agents/memory/$RS/now"
mkdir -p "$NOW"
printf '# state\ncommit: %s\nthe plan is X\n' "$c1" >"$NOW/feat-x.md"
ago "$NOW/feat-x.md" 2
printf 'older branch note\n' >"$NOW/old-branch.md"
ago "$NOW/old-branch.md" 720
printf 'other branch note\n' >"$NOW/other.md"
ago "$NOW/other.md" 3
hk() { # hk <cwd> [flags] [source]
  printf '{"cwd":"%s","source":"%s","transcript_path":"%s"}' "$1" "${3:-startup}" "${4:-}" | env HOME="$H" python3 "$MEM" hook ${2:-}
}
out=$(hk "$R")
ok "l: shared folder line" has "$out" "Shared memory of this project, the same in every account: ~/.agents/memory/$RS/"
ok "l: claude loads MEMORY.md itself" hasnt "$out" "Read MEMORY.md there first"
ok "l: the note with age and commits since" has "$out" "NOW note for feat/x, written 2h ago, 2 commits since"
ok "l: the note text" has "$out" "the plan is X"
ok "l: other branches with a note" has "$out" "Other branches with a note: other (3h ago)"
ok "l: a note older than 14 days is left out" hasnt "$out" "old-branch"
ok "l: no earlier session, no session line" hasnt "$out" "Last session here"
ok "l: the link to the store was made for every account" test -L "$H/.claude-new/projects/$RS/memory"
ok "l: --codex asks to read MEMORY.md" has "$(hk "$R" --codex)" "$RS/. Read MEMORY.md there first."
agy=$(hk "$R" --agy | python3 -c 'import json, sys; print(json.load(sys.stdin)["injectSteps"][0]["systemMessage"]["systemMessage"])')
ok "l: --agy speaks its JSON" has "$agy" "NOW note for feat/x"
eq "l: compact prints one line" 1 "$(hk "$R" "" compact | wc -l | tr -d ' ')"
ok "l: resume prints the shared line only" hasnt "$(hk "$R" "" resume)" "NOW note"
mkdir -p "$tmp/outside"
eq "l: silent outside eligible projects" "" "$(hk "$tmp/outside")"
eq "l: silent for a scratch folder under the home" "" "$(mkdir -p "$H/.t3/x" && hk "$H/.t3/x")"
eq "l: silent on broken JSON" "" "$(printf '{nope' | env HOME="$H" python3 "$MEM" hook)"
printf '{nope' | env HOME="$H" python3 "$MEM" hook >/dev/null 2>&1
eq "l: exits 0 on broken JSON" 0 $?
git checkout -q -b big
python3 -c 'print("\n".join("line %d %s" % (i, "x" * 200) for i in range(1000)))' >"$NOW/big.md"
out=$(hk "$R")
eq "l: a huge note is cut to 4000 characters" "ok" "$(printf "%s" "$out" | python3 -c 'import sys; print("ok" if len(sys.stdin.read()) <= 4000 else "too long")')"
ok "l: the huge note still has its header" has "$out" "NOW note for big"
ok "l: the other-branches line survives the cut" has "$out" "Other branches with a note"
git checkout -q feat/x
# worktree: main checkout's slug, the worktree's own branch
git worktree add -q "$H/Projects/repo-wt" -b wt-branch
printf 'worktree note\n' >"$NOW/wt-branch.md"
out=$(hk "$H/Projects/repo-wt")
ok "l: a worktree uses the main checkout's memory" has "$out" "~/.agents/memory/$RS/"
ok "l: a worktree shows its own branch's note" has "$out" "NOW note for wt-branch"
ok "l: and not the other branch's note" hasnt "$out" "the plan is X"
# an earlier session of another account
SB="$H/.claude-b/projects/$RS"
mkdir -p "$SB"
echo '{}' >"$SB/s-other.jsonl"
out=$(hk "$R")
ok "l: a newer session of another account is named" has "$out" "Last session here: .claude-b, "
ok "l: with the command to read it" has "$out" "memory.py last"
ok "l: the current session does not count" hasnt "$(hk "$R" "" startup "$SB/s-other.jsonl")" "Last session here"
rm "$NOW/feat-x.md"
ok "l: no note: the last session is named" has "$(hk "$R")" "Last session here: .claude-b"
ok "l: no note, no session: only the shared line" hasnt "$(hk "$R" "" startup "$SB/s-other.jsonl")" "Last session"
i=0
while [ $i -lt 100 ]; do echo '{}' >"$SB/many-$i.jsonl"; i=$((i + 1)); done
set -- $(printf '{"cwd":"%s"}' "$R" | ms env HOME="$H" python3 "$MEM" hook)
ok "l: 100 transcripts, the hook finishes in under a second" test "$1" -lt 1000

# m: now
out=$(mem now)
git checkout -q -b "feat/a+b"
echo dirty >f
out=$(mem now)
eq "m: the path" "$NOW/feat-a-b.md" "$(printf '%s\n' "$out" | sed -n 1p)"
ok "m: the folder exists" test -d "$NOW"
ok "m: branch fact" has "$out" "branch: feat/a+b"
ok "m: commit fact" has "$out" "commit: $(git rev-parse --short HEAD)"
ok "m: date fact" has "$out" "date: $(date +%Y-%m-%d)"
ok "m: account fact, default" has "$out" "account: .claude"
ok "m: uncommitted fact" has "$out" "uncommitted: f"
ok "m: account from CLAUDE_CONFIG_DIR" has "$(env CLAUDE_CONFIG_DIR="$H/.claude-b/" HOME="$H" python3 "$MEM" now)" "account: .claude-b"
git checkout -q -- f
git checkout -q --detach
eq "m: detached" "$NOW/detached.md" "$(mem now | sed -n 1p)"
mkdir -p "$H/Projects/plain"
cd "$H/Projects/plain" || exit 1
out=$(mem now)
eq "m: outside git, the branch is main" "$H/.agents/memory/$(slug "$H/Projects/plain")/now/main.md" "$(printf '%s\n' "$out" | sed -n 1p)"
ok "m: outside git, no commit fact" hasnt "$out" "commit:"
cd "$tmp/outside" || exit 1
ok "m: outside the home, it refuses" test -n "$(env HOME="$H" python3 "$MEM" now 2>&1 >/dev/null)"

# ---- n: last ---------------------------------------------------------------------------------
cat >"$tmp/gen.py" <<'E'
import json, os, sys, time
path, kind, ago = sys.argv[1], sys.argv[2], float(sys.argv[3])
cwd = sys.argv[4] if len(sys.argv) > 4 else "/x"
tag = os.path.basename(path)
def line(d):
    return json.dumps(d, separators=(",", ":")) + "\n"
with open(path, "w") as f:
    if kind == "early":
        f.write(line({"type": "user", "isCompactSummary": True, "message": {"role": "user", "content": "COMPACT-SUMMARY-NOISE"}}))
        for i in range(8):
            f.write(line({"type": "user", "message": {"role": "user", "content": "EARLY-REQ-%d" % i}}))
            if i == 3:
                f.write(line({"type": "user", "message": {"role": "user", "content": [{"type": "image", "source": {}}]}}))
        for _ in range(300):
            f.write(line({"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "content": "y" * 100000}]}}))
        f.write(line({"type": "assistant", "message": {"role": "assistant", "content": [{"type": "text", "text": "EARLY-FINAL"}]}}))
    elif kind == "big":
        for _ in range(300):
            f.write(line({"type": "api-request-blob", "pad": "x" * 100000}))
    if kind == "codex":
        f.write(line({"type": "session_meta", "payload": {"cwd": cwd, "git": {"branch": "cx"}}}))
        f.write(line({"type": "response_item", "payload": {"type": "message", "role": "user", "content": [{"type": "input_text", "text": "<environment_context>NOISE</environment_context>"}]}}))
        f.write(line({"type": "response_item", "payload": {"type": "message", "role": "user", "content": [{"type": "input_text", "text": "CODEX-REQUEST please add a widget"}]}}))
        f.write(line({"type": "response_item", "payload": {"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": "CODEX-REPORT widget added"}]}}))
    elif kind != "early":
        first = "[T3 Code: the agent in T3 thread \"t\" sent this message, not the user.] do work" if kind == "worker" else "FIRST-" + tag
        f.write(line({"type": "custom-title", "customTitle": "Title of " + tag, "sessionId": "s"}))
        ep = {"entrypoint": os.environ["GEN_ENTRY"]} if os.environ.get("GEN_ENTRY") else {}
        f.write(line({"type": "user", "message": {"role": "user", "content": first}, "gitBranch": "feat/x", **ep}))
        f.write(line({"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "content": "TOOLRESULT-NOISE"}]}}))
        f.write(line({"type": "user", "isMeta": True, "message": {"role": "user", "content": "META-NOISE"}}))
        f.write(line({"type": "user", "message": {"role": "user", "content": "<system-reminder>REMINDER-NOISE</system-reminder>"}}))
        f.write(line({"type": "user", "message": {"role": "user", "content": "<system-reminder>REMINDER-NOISE</system-reminder>second request sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUV and ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123 and AKIAABCDEFGHIJKLMNOP and xoxb-1234567890-abcdef and eyJhbGciOiJIUzI1NiJ9.abcdefghijklmnop.sig -----BEGIN RSA PRIVATE KEY-----\nMIIEPRIVATEBODY\n-----END RSA PRIVATE KEY----- done"}, "gitBranch": "feat/x"}))
        f.write(line({"type": "assistant", "message": {"role": "assistant", "content": [{"type": "tool_use", "name": "Edit", "input": {"file_path": "/x/edited-" + tag + ".py"}}]}}))
        f.write(line({"type": "assistant", "message": {"role": "assistant", "content": [{"type": "text", "text": "FINAL-REPORT of " + tag + " token ghp_ZYXWVUTSRQPONMLKJIHGFEDCBA9876"}]}}))
t = time.time() - ago * 3600
os.utime(path, (t, t))
E
newhome sess
R="$H/Projects/repo"
RS=$(slug "$R")
mkdir -p "$R"
cd "$R" || exit 1
git init -q -b main
echo 1 >f && git add f && git commit -qm one
SB="$H/.claude-b/projects/$RS"
SA="$H/.claude-a/projects/$RS"
mkdir -p "$SA" "$SB"
python3 "$tmp/gen.py" "$SB/aaaa.jsonl" normal 3
python3 "$tmp/gen.py" "$SB/bbbb.jsonl" worker 2
python3 "$tmp/gen.py" "$SA/cccc.jsonl" normal 1
out=$(env HOME="$H" CLAUDE_CODE_SESSION_ID=cccc python3 "$MEM" last)
ok "n: the running session is skipped" hasnt "$out" "FIRST-cccc"
ok "n: the worker session is skipped" hasnt "$out" "do work"
ok "n: the earlier session is shown" has "$out" "FIRST-aaaa.jsonl"
ok "n: its account, branch and title" has "$out" ".claude-b (claude)"
ok "n: branch" has "$out" "branch feat/x"
ok "n: title" has "$out" "Title of aaaa.jsonl"
ok "n: the second request" has "$out" "second request"
for noise in TOOLRESULT-NOISE META-NOISE REMINDER-NOISE MIIEPRIVATEBODY sk-ant-api03 ghp_ABCDEF AKIAABCD xoxb-1234 eyJhbGci ghp_ZYXW; do
  ok "n: '$noise' is left out" hasnt "$out" "$noise"
done
ok "n: credentials are redacted" has "$out" "[redacted]"
ok "n: edited files" has "$out" "/x/edited-aaaa.jsonl.py"
ok "n: last assistant text" has "$out" "FINAL-REPORT of aaaa.jsonl"
ok "n: --all includes worker sessions" has "$(env HOME="$H" CLAUDE_CODE_SESSION_ID=cccc python3 "$MEM" last --all)" "T3 Code"
out=$(env HOME="$H" python3 "$MEM" last -n 2)
ok "n: -n 2 shows the two newest normal sessions" test "$(printf '%s\n' "$out" | grep -c '^== ')" -eq 2
ok "n: the newest comes first" test "$(printf '%s\n' "$out" | grep -n 'FIRST-cccc' | cut -d: -f1)" -lt "$(printf '%s\n' "$out" | grep -n 'FIRST-aaaa' | cut -d: -f1)"
ok "n: at most 9000 characters per session" test "${#out}" -le 18100
python3 "$tmp/gen.py" "$SA/dddd.jsonl" big 0.1
size=$(wc -c <"$SA/dddd.jsonl")
ok "n: the big transcript is over 30 MB" test "$size" -gt 30000000
set -- $(ms env HOME="$H" python3 "$MEM" last)
ok "n: a 30 MB transcript takes under 2 seconds" test "$1" -lt 2000
ok "n: and its end is read" has "$(env HOME="$H" python3 "$MEM" last)" "FIRST-dddd.jsonl"
# the last requests lie in the first half of a 30 MB transcript
python3 "$tmp/gen.py" "$SA/eeee.jsonl" early 0.05
ok "n: the early transcript is over 30 MB" test "$(wc -c <"$SA/eeee.jsonl")" -gt 30000000
set -- $(ms env HOME="$H" python3 "$MEM" last)
ok "n: requests far from the end: under 2 seconds" test "$1" -lt 2000
out=$(env HOME="$H" python3 "$MEM" last)
ok "n: requests far from the end: all in order" has "$(printf '%s' "$out" | grep '^- ' | tr '\n' ' ')" "- EARLY-REQ-1 - EARLY-REQ-2 - EARLY-REQ-3 - [image] - EARLY-REQ-4 - EARLY-REQ-5 - EARLY-REQ-6 - EARLY-REQ-7"
ok "n: a compact summary is no request" hasnt "$out" "COMPACT-SUMMARY-NOISE"
ok "n: the tail still gives the last text" has "$out" "EARLY-FINAL"
rm -f "$SA/eeee.jsonl"
# a Codex transcript
mkdir -p "$H/Projects/cx"
cd "$H/Projects/cx" || exit 1
day=$(date +%Y/%m/%d)
mkdir -p "$H/.codex-x/sessions/$day"
python3 "$tmp/gen.py" "$H/.codex-x/sessions/$day/rollout-2026-01-01T00-00-00-abc.jsonl" codex 0.5 "$H/Projects/cx"
out=$(mem last)
ok "n: a Codex request is read" has "$out" "CODEX-REQUEST please add a widget"
ok "n: a Codex report is read" has "$out" "CODEX-REPORT widget added"
ok "n: the Codex environment context is left out" hasnt "$out" "NOISE"
ok "n: the Codex account" has "$out" ".codex-x (codex)"
mkdir -p "$H/Projects/none"
cd "$H/Projects/none" || exit 1
ok "n: no session, a short message" has "$(mem last)" "No earlier session"

# ---- o: whose session ------------------------------------------------------------------------
gen() { env GEN_ENTRY="${5:-}" python3 "$tmp/gen.py" "$1" "$2" "$3" "$4"; }
newhome who
R="$H/Projects/repo"
RS=$(slug "$R")
mkdir -p "$R"
cd "$R" || exit 1
git init -q -b main
echo 1 >f && git add f && git commit -qm one
SB="$H/.claude-b/projects/$RS"
mkdir -p "$SB"
gen "$SB/old.jsonl" normal 5 /x t3-code
gen "$SB/headless.jsonl" normal 1 /x sdk-cli
out=$(env HOME="$H" python3 "$MEM" last)
ok "o: an sdk-cli session is skipped by last" hasnt "$out" "FIRST-headless"
ok "o: the older person's session is shown" has "$out" "FIRST-old.jsonl"
out=$(hk "$R")
ok "o: the hook names the older session" has "$out" "Last session here: .claude-b, 5h ago"
ok "o: last --all still shows the sdk-cli session" has "$(env HOME="$H" python3 "$MEM" last --all)" "FIRST-headless"
gen "$SB/worker.jsonl" worker 0.5 /x cli
ok "o: a worker session is skipped by the hook" has "$(hk "$R")" "Last session here: .claude-b, 5h ago"
gen "$SB/plain.jsonl" normal 0.2 /x
ok "o: no entrypoint counts as a person's" has "$(hk "$R")" "Last session here: .claude-b, 12m ago"
rm "$SB"/*.jsonl
gen "$SB/h1.jsonl" normal 1 /x sdk-cli
gen "$SB/h2.jsonl" normal 2 /x sdk-ts
ok "o: only sdk sessions: no line from the hook" hasnt "$(hk "$R")" "Last session"
ok "o: only sdk sessions: last says none" has "$(env HOME="$H" python3 "$MEM" last)" "No earlier session"
ok "o: only sdk sessions: last --all lists them" has "$(env HOME="$H" python3 "$MEM" last --all)" "FIRST-h1"

# ---- p: redaction of more credential shapes (built by concatenation) -------------------------
newhome red
RR="$H/Projects/redact"; RRS=$(slug "$RR"); mkdir -p "$RR"; cd "$RR" || exit 1
git init -q -b main; echo 1 >f && git add f && git commit -qm one
mkdir -p "$H/.claude-b/projects/$RRS"
python3 - "$H/.claude-b/projects/$RRS/zzzz.jsonl" <<'PY'
import json, sys
bits = ["postgres://admin:" + "Hunter2" + "Secret99@db.example.com/x",
        "sk_" + "live_" + "A1b2C3d4E5f6G7h8I9j0K1l2",
        "AIza" + "Sy" + "A" * 33,
        "Authorization: Bearer " + "abcdef" + "0123456789xyz",
        "VERCEL_" + "TOKEN=" + "Qw3rTy5uIo7pAs9dFg1hJk2l",
        '{"api_' + 'key": "' + "Zx8cVb6nMq4wEr2tYu0iOp" + '"}',
        "the token: how it works, tokens used: 1200, password reset flow"]
with open(sys.argv[1], "w") as f:
    f.write(json.dumps({"type": "user", "message": {"role": "user", "content": "FIRST-red"}, "gitBranch": "main"}) + "\n")
    f.write(json.dumps({"type": "user", "message": {"role": "user", "content": " ; ".join(bits)}, "gitBranch": "main"}) + "\n")
PY
out=$(env HOME="$H" python3 "$MEM" last)
for leak in Hunter2 A1b2C3d4E5f6 AAAAAAAAAAAAAAAAAAAA abcdef0123 Qw3rTy5uIo7p Zx8cVb6nMq4w; do
  ok "p: '$leak' is redacted" hasnt "$out" "$leak"
done
ok "p: the user name of a URL stays" has "$out" "admin:[redacted]@db.example.com"
ok "p: the variable name stays" has "$out" "VERCEL_TOKEN"
ok "p: prose 'tokens used: 1200' stays" has "$out" "tokens used: 1200"
ok "p: prose 'password reset flow' stays" has "$out" "password reset flow"

# ---- q: --agy output stays within 4000 characters --------------------------------------------
newhome agy
QR="$H/Projects/agy"; QS=$(slug "$QR"); mkdir -p "$QR"; cd "$QR" || exit 1
git init -q -b main; echo 1 >f && git add f && git commit -qm one
mkdir -p "$H/.agents/memory/$QS/now"
python3 -c 'print(("line \"quoted\" \\ back é日本語 " * 4 + "\n") * 60)' >"$H/.agents/memory/$QS/now/main.md"
line=$(printf '{"cwd":"%s","source":"startup"}' "$QR" | env HOME="$H" python3 "$MEM" hook --agy)
eq "q: one JSON line of at most 4000 characters" "ok" "$(printf '%s' "$line" | python3 -c 'import json, sys; s = sys.stdin.read(); json.loads(s); print("ok" if len(s) <= 4000 and "日本語" in s else "bad %d" % len(s))')"

# ---- r: now never turns a project into an alias; an orphaned before-shared folder is merged ---
newhome nowalias
XR="$H/Projects/other"; XS=$(slug "$XR"); PR="$H/Projects/mine"; PS=$(slug "$PR")
mkdir -p "$PR" "$H/.claude-a/projects/$PS"
put .claude-a "$XS" x.md "of other"
ln -s "$H/.claude-a/projects/$XS/memory" "$H/.claude-a/projects/$PS/memory"
(cd "$PR" && git init -q -b main && env HOME="$H" python3 "$MEM" now >/dev/null 2>&1)
ok "r: now links a project that points at another one as an alias" test -L "$H/.agents/memory/$PS"
newhome orphan
put .claude-a "$S" x.md "x"
OS="$HS-Projects-orph"
mkdir -p "$H/.agents/memory/$OS" "$H/.claude-a/projects/$OS/memory.before-shared"
echo "late" >"$H/.claude-a/projects/$OS/memory.before-shared/late.md"
mem link >/dev/null
eq "r: a before-shared folder left by a crash is merged" "late" "$(cat "$H/.agents/memory/$OS/late.md" 2>/dev/null)"
ok "r: and the profile is linked" test -L "$H/.claude-a/projects/$OS/memory"
before=$(sum "$H/.agents/memory/$OS")
mem link >/dev/null
eq "r: a second run adds nothing" "$before" "$(sum "$H/.agents/memory/$OS")"

echo "$((n - fail)) of $n memory cases passed"
[ "$fail" -eq 0 ]
