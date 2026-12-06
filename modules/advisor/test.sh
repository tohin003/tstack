#!/usr/bin/env bash
# ~/.agents/modules/advisor/test.sh: self-test for advisor-gate.py (bash 3.2 compatible).
#
# Feeds advisor-gate.py the JSON Claude Code would send for a file edit and compares the verdict:
# allow (exit 0, no output) or deny (exit 0, a deny JSON on stdout). Builds throwaway repositories
# under a temporary folder and points TMPDIR there, so the budget files never touch the real temp
# folder. Runs the whole suite under python3 and, when it exists and differs, /usr/bin/python3.
# Exit 0 when every case passes.
#   bash ~/.agents/modules/advisor/test.sh

set -u
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
fail=0
n=0
GP="$here/advisor-gate.py"
PY=python3
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# payload <session> <tool> <path> <lines> <cwd> [agent_id]: the hook JSON for an edit of <lines> lines
payload() {
  python3 - "$@" <<'EOF'
import json, sys
session, tool, path, n, cwd = sys.argv[1:6]
body = "\n".join("line %d" % i for i in range(int(n)))
inp = {"Edit": {"file_path": path, "old_string": "x", "new_string": body},
       "Write": {"file_path": path, "content": body},
       "MultiEdit": {"file_path": path, "edits": [{"old_string": "x", "new_string": body},
                                                  {"old_string": body, "new_string": "y"}]},
       "NotebookEdit": {"notebook_path": path, "new_source": body},
       "Bash": {"command": "echo hi"}}[tool]
d = {"session_id": session, "transcript_path": "/dev/null", "cwd": cwd, "tool_name": tool, "tool_input": inp}
if len(sys.argv) > 6:
    d["agent_id"], d["agent_type"] = sys.argv[6], "builder"
print(json.dumps(d))
EOF
}

verdict() {
  if [ "$RC" -ne 0 ]; then echo error
  elif [ ! -s "$tmp/out" ]; then echo allow
  elif grep -q '"permissionDecision": "deny"' "$tmp/out"; then echo deny
  else echo other
  fi
}

# gate <allow|deny> <session> <tool> <path> <lines> [cwd] [agent_id]
gate() {
  local want=$1 got
  payload "$2" "$3" "$4" "$5" "${6:-$tmp/repo}" ${7:+"$7"} |
    env TMPDIR="$tmp/state" AGENTS_ADVISOR="${ADV:-}" "$PY" "$GP" >"$tmp/out" 2>"$tmp/err"
  RC=$?
  got=$(verdict)
  n=$((n + 1))
  if [ "$got" != "$want" ]; then
    fail=$((fail + 1))
    echo "FAIL advisor ($PY): wanted $want, got $got: $3 $4 ($5 lines, session $2)"
  fi
}

# ok <description> <command that must succeed>
ok() {
  n=$((n + 1))
  if ! eval "$2" >/dev/null 2>&1; then
    fail=$((fail + 1))
    echo "FAIL advisor ($PY): $1"
  fi
}

mkdir -p "$tmp/state" "$tmp/nogit" "$tmp/nogit-off/.agents"
git init -q "$tmp/own" && mkdir -p "$tmp/own/scripts/agent" "$tmp/own/src" && : >"$tmp/own/scripts/agent/guard-bash.py"
git init -q "$tmp/unrel" && mkdir -p "$tmp/unrel/scripts/agent" "$tmp/unrel/src"
git init -q "$tmp/repo"
git init -q "$tmp/optout" && mkdir -p "$tmp/optout/.agents" "$tmp/optout/src" && : >"$tmp/optout/.agents/advisor-off"
: >"$tmp/nogit-off/.agents/advisor-off"
R="$tmp/repo"

suite() {
  rm -rf "$tmp/state" && mkdir -p "$tmp/state"
  local s=$PY  # sessions are per interpreter run, so each suite starts fresh
  s=$(echo "$s" | tr -c 'A-Za-z0-9\n' _)

  # a worker writes freely, and its edits do not use the advisor's budget
  gate allow "$s-a" Write "$R/big.py" 40 "$R" agent-1
  gate allow "$s-a" Write "$R/other.ts" 40 "$R" agent-1
  # docs never count
  gate allow "$s-a" Write "$R/README.md" 40
  gate allow "$s-a" Write "$R/docs/guide.py" 40
  # one small edit to one code file is fine
  gate allow "$s-a" Edit "$R/src/app.py" 3
  ok "an allowed edit is recorded in the temp state folder" "ls $tmp/state/agents-advisor/*.json"
  gate allow "$s-a" Edit "$R/src/app.py" 2
  # a second distinct code file is not
  gate deny "$s-a" Edit "$R/src/other.py" 1
  ok "the deny output is one JSON object with permissionDecision deny" \
    "python3 -c 'import json,sys; h=json.load(open(sys.argv[1]))[\"hookSpecificOutput\"]; assert h[\"hookEventName\"]==\"PreToolUse\" and h[\"permissionDecision\"]==\"deny\"' $tmp/out"
  ok "the reason names the file, the budget, the workers and the opt-outs" \
    "grep -q 'src/other.py' $tmp/out && grep -q '12 lines' $tmp/out && grep -q 'builder-light' $tmp/out && grep -q 'AGENTS_ADVISOR=off' $tmp/out && grep -q 'advisor-off' $tmp/out && grep -q 'setup disable advisor' $tmp/out"
  # the denied file was not recorded: the first one still has room
  gate allow "$s-a" Edit "$R/src/app.py" 2
  # separate sessions have separate budgets
  gate allow "$s-b" Edit "$R/src/other.py" 1
  # a single big Write is too much
  gate deny "$s-c" Write "$R/src/new.py" 40
  # a denied edit is not counted: a small edit to the same file afterwards is allowed
  gate allow "$s-c" Edit "$R/src/new.py" 3
  # cumulative: 5 + 5 + 2 = 12 is fine, the next line crosses
  gate allow "$s-d" Edit "$R/lib.go" 5
  gate allow "$s-d" Edit "$R/lib.go" 5
  gate allow "$s-d" Edit "$R/lib.go" 2
  gate deny "$s-d" Edit "$R/lib.go" 1
  gate deny "$s-e" Edit "$R/lib.go" 13
  # MultiEdit sums its edits (2 x 6 = 12), NotebookEdit counts new_source
  gate allow "$s-f" MultiEdit "$R/m.py" 6
  gate deny "$s-f" MultiEdit "$R/m.py" 1
  gate deny "$s-g" NotebookEdit "$R/n.ipynb" 20
  gate allow "$s-g" NotebookEdit "$R/n.ipynb" 4
  # generated and vendored folders are not code
  gate allow "$s-h" Write "$R/node_modules/pkg/index.js" 40
  gate allow "$s-h" Write "$R/web/node_modules/pkg/index.js" 40
  # a relative path resolves against the cwd
  gate allow "$s-i" Edit "src/rel.py" 3
  gate deny "$s-i" Edit "$R/src/other.py" 1
  # the switches: env for a session, a file for a project (git root, or the cwd outside git)
  ADV=off; gate allow "$s-j" Write "$R/src/big.py" 40; ADV=OFF; gate allow "$s-j" Write "$R/src/big.py" 40; ADV=
  gate allow "$s-k" Write "$tmp/optout/src/big.py" 40 "$tmp/optout/src"
  gate allow "$s-k" Write "$tmp/nogit-off/big.py" 40 "$tmp/nogit-off"
  # outside git: the file name decides, so a script counts and notes do not
  gate deny "$s-l" Write "$tmp/nogit/x.py" 40 "$tmp/nogit"
  gate allow "$s-l" Write "$tmp/nogit/notes.md" 40 "$tmp/nogit"
  gate allow "$s-l" Write "$tmp/nogit/.agents/tool.py" 5 "$tmp/nogit"
  gate deny "$s-l" Write "$tmp/nogit/.agents/tool2.py" 1 "$tmp/nogit"
  # outside git only a known source extension counts
  gate allow "$s-o" Write "$tmp/nogit/page.html" 40 "$tmp/nogit"
  gate allow "$s-o" Write "$tmp/nogit/settings.json" 40 "$tmp/nogit"
  gate allow "$s-o" Write "$tmp/nogit/data.csv" 40 "$tmp/nogit"
  gate deny "$s-o" Write "$tmp/nogit/x.py" 40 "$tmp/nogit"
  ok "the deny reason does not tell a single-model profile to pass a model" "! grep -q 'passing the model and effort' $tmp/out"
  # a project with its own guard steps aside; an unrelated scripts/agent/ folder does not
  gate allow "$s-p" Write "$tmp/own/src/big.py" 40 "$tmp/own"
  gate deny "$s-p2" Write "$tmp/unrel/src/big.py" 40 "$tmp/unrel"
  # a cwd in an opted-out repo covers a .py written outside git
  gate allow "$s-q" Write "$tmp/nogit/x.py" 40 "$tmp/optout"
  gate allow "$s-q" Write "$tmp/nogit/y.py" 40 "$tmp/own"
  # other tools and a missing session are left alone
  gate allow "$s-m" Bash "$R/x.py" 40
  gate allow "" Write "$R/src/big.py" 40
  # fails open on input it cannot read
  n=$((n + 1))
  echo 'not json' | env TMPDIR="$tmp/state" "$PY" "$GP" >"$tmp/out" 2>&1
  if [ $? -ne 0 ] || [ -s "$tmp/out" ]; then fail=$((fail + 1)); echo "FAIL advisor ($PY): bad input should allow"; fi
  n=$((n + 1))
  printf '%s\n' '{"session_id":"x","tool_name":"Write","tool_input":{"file_path":7,"content":[1]}}' |
    env TMPDIR="$tmp/state" "$PY" "$GP" >"$tmp/out" 2>&1
  if [ $? -ne 0 ] || [ -s "$tmp/out" ]; then fail=$((fail + 1)); echo "FAIL advisor ($PY): odd fields should allow"; fi
  # a corrupt budget file starts over instead of breaking
  printf 'garbage' >"$tmp/state/agents-advisor/$s-n.json"
  gate allow "$s-n" Edit "$R/src/app.py" 3
  ok "no __pycache__ left in the module folders" "[ ! -d $here/__pycache__ ] && [ ! -d $here/../verify/__pycache__ ]"
}

suite
alt=/usr/bin/python3
if [ -x "$alt" ] && [ "$(command -v python3)" != "$alt" ] && "$alt" -c 'import sys' 2>/dev/null; then
  echo "also running under $alt ($($alt -c 'import sys; print(sys.version.split()[0])'))"
  PY=$alt
  suite
fi

echo "$((n - fail)) of $n advisor cases passed"
[ "$fail" -eq 0 ]
