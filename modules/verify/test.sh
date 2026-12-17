#!/usr/bin/env bash
# ~/.agents/modules/verify/test.sh: self-test for verify, treestate.py, stop-gate.py and session-note.sh.
# The stop gate and the note also speak the Antigravity CLI's format (--agy).
#
# Builds throwaway repositories under a temporary folder and runs the scripts against them with fake
# commands (true, false, sleep, sh -c); it never runs a real package manager and touches nothing
# outside the temporary folder. It runs the Python files under /usr/bin/python3 as well when that
# exists. Prints "N of M verify cases passed" and exits 0 only when every case passed.
# Bash 3.2 compatible. Run it after editing any file in this folder.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
n=0
fail=0

# A PATH with only python3 and git (as wrappers, so any install layout works), plus the system folders.
mkdir "$tmp/bin" "$tmp/fake"
for tool in python3 git; do
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$(command -v $tool)" >"$tmp/bin/$tool"
  chmod +x "$tmp/bin/$tool"
done
for tool in ruff uv; do printf '#!/bin/sh\nexit 0\n' >"$tmp/fake/$tool"; chmod +x "$tmp/fake/$tool"; done
export PATH="$tmp/bin:/usr/bin:/bin"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

V="$here/verify"
NOTE="$here/session-note.sh"

expect() { # expect <label> <want> <got>
  n=$((n + 1))
  if [ "$2" != "$3" ]; then
    fail=$((fail + 1))
    printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"
  fi
}
has() { # has <label> <text> <needle>
  n=$((n + 1))
  case $2 in *"$3"*) ;; *) fail=$((fail + 1)); printf 'FAIL %s: missing "%s" in:\n%s\n' "$1" "$3" "$2" ;; esac
}
lacks() { # lacks <label> <text> <needle>
  n=$((n + 1))
  case $2 in *"$3"*) fail=$((fail + 1)); printf 'FAIL %s: found "%s" in:\n%s\n' "$1" "$3" "$2" ;; esac
}

mkrepo() { git init -q -b main "$1" && git -C "$1" commit -q --allow-empty -m init; }
mkproj() { mkdir -p "$1" && git init -q -b main "$1"; }
vin() { local d=$1; shift; (cd "$d" && "$V" "$@"); }
gitdir_of() { git -C "$1" rev-parse --absolute-git-dir; }
jget() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$1" "$2"; }
ident() { python3 -B -c 'import sys; sys.path.insert(0, sys.argv[1]); import treestate; print(treestate.tree_identity(sys.argv[2]))' "$here" "$1"; }
tool() { printf '{"message":{"content":[{"type":"tool_use","name":"%s","input":%s}]}}\n' "$1" "$2"; }
tab() { printf '%b' "$1"; }  # expand \t and \n in a literal

# ---- stop gate: every case of the old gate, then the verify record --------------------------------

py=python3
repo=
tag=
last_out=
gate() { # gate <block|allow> <label> <stdin json>
  local want=$1 label=$2 json=$3 got=allow out
  out=$(printf '%s' "$json" | "$py" "$here/stop-gate.py" 2>/dev/null)
  case "$out" in *'"decision": "block"'*) got=block ;; esac
  last_out=$out
  expect "stop gate ($tag) $label" "$want" "$got"
}

gate_suite() { # gate_suite <python> <tag>
  py=$1 tag=$2 repo="$tmp/repo-$2"
  mkrepo "$repo"

  gate allow "clean tree" "{\"cwd\":\"$repo\"}"
  echo "notes" >"$repo/README.md"
  gate allow "docs only" "{\"cwd\":\"$repo\"}"
  echo "x = 1" >"$repo/app.py"
  gate allow "stop hook already active" "{\"cwd\":\"$repo\",\"stop_hook_active\":true}"

  tool Read '{"file_path":"app.py"}' >"$tmp/$tag-readonly.jsonl"
  gate allow "session wrote nothing" "{\"cwd\":\"$repo\",\"transcript_path\":\"$tmp/$tag-readonly.jsonl\"}"

  echo '{"message":{"content":[{"type":"text","text":"a plain answer"}]}}' >"$tmp/$tag-talk.jsonl"
  gate allow "session called no tool" "{\"cwd\":\"$repo\",\"transcript_path\":\"$tmp/$tag-talk.jsonl\"}"

  { tool Write '{"file_path":"PLAN.md"}'; tool Edit "{\"file_path\":\"$tmp/elsewhere.py\"}"; } >"$tmp/$tag-notcode.jsonl"
  gate allow "wrote only a doc and a file outside the repo" "{\"cwd\":\"$repo\",\"transcript_path\":\"$tmp/$tag-notcode.jsonl\"}"

  { tool Edit '{"file_path":"app.py"}'; tool Bash '{"command":"pytest -q"}'; } >"$tmp/$tag-checked.jsonl"
  gate allow "check after the last edit" "{\"cwd\":\"$repo\",\"transcript_path\":\"$tmp/$tag-checked.jsonl\"}"

  { tool Bash '{"command":"pytest -q"}'; tool Edit '{"file_path":"app.py"}'; } >"$tmp/$tag-unchecked.jsonl"
  gate block "edit after the last check" "{\"cwd\":\"$repo\",\"transcript_path\":\"$tmp/$tag-unchecked.jsonl\"}"
  has "stop gate ($tag) block reason names the command" "$last_out" "~/.agents/modules/verify/verify"
  [ -s "$(gitdir_of "$repo")/agent-global/stop-asked" ]
  expect "stop gate ($tag) asked-once file is in agent-global" 0 $?
  gate allow "asked once for this tree" "{\"cwd\":\"$repo\",\"transcript_path\":\"$tmp/$tag-unchecked.jsonl\"}"

  echo "x = 2" >"$repo/app.py"
  tool Agent '{"subagent_type":"builder"}' >"$tmp/$tag-delegated.jsonl"
  gate block "a builder ran and nothing checked" "{\"cwd\":\"$repo\",\"transcript_path\":\"$tmp/$tag-delegated.jsonl\"}"

  echo "x = 3" >"$repo/app.py"
  gate block "no transcript, new tree" "{\"cwd\":\"$repo\"}"

  mkdir -p "$repo/scripts/agent" && : >"$repo/scripts/agent/stop-gate.sh"
  gate allow "project has its own gate" "{\"cwd\":\"$repo\"}"
  gate allow "not a repository" "{\"cwd\":\"$tmp\"}"

  # Generated folders are not code.
  local gen="$tmp/gen-$tag"
  mkrepo "$gen"
  mkdir -p "$gen/node_modules/p" "$gen/pkg/__pycache__" "$gen/.venv/lib"
  echo "x" >"$gen/node_modules/p/i.js"
  echo "x" >"$gen/pkg/__pycache__/m.pyc"
  echo "x" >"$gen/.venv/lib/s.py"
  gate allow "only generated folders changed" "{\"cwd\":\"$gen\"}"

  # The verify record.
  local vg="$tmp/vg-$tag"
  mkrepo "$vg"
  mkdir "$vg/.agents"
  printf 'true\n' >"$vg/.agents/checks"
  echo "x = 1" >"$vg/app.py"
  { tool Bash '{"command":"pytest -q"}'; tool Edit '{"file_path":"app.py"}'; } >"$tmp/$tag-unchecked2.jsonl"
  vin "$vg" >/dev/null
  gate allow "verify passed on this tree (transcript says unchecked)" "{\"cwd\":\"$vg\",\"transcript_path\":\"$tmp/$tag-unchecked2.jsonl\"}"
  gate allow "verify passed on this tree, no transcript at all" "{\"cwd\":\"$vg\"}"
  echo "x = 2" >>"$vg/app.py"
  gate block "one more edit after a passing run" "{\"cwd\":\"$vg\"}"
  printf 'false\n' >"$vg/.agents/checks"
  vin "$vg" >/dev/null
  gate allow "verify failed on this tree: the agent has seen it" "{\"cwd\":\"$vg\"}"
  echo "x = 3" >>"$vg/app.py"
  gate block "edit after a failing run" "{\"cwd\":\"$vg\"}"
}

# The same gate in the other agents' formats. dgate <flag> <want> <label> <json>: want is "allow"
# (no output) or "<decision word> <sorted keys of the answer>".
dgate() {
  local out got
  out=$(printf '%s' "$4" | "$py" "$here/stop-gate.py" $1 2>/dev/null)
  got=$(printf '%s' "$out" | python3 -c 'import json,sys; t=sys.stdin.read(); d=json.loads(t) if t.strip() else None; print("allow" if d is None else d["decision"] + " " + ",".join(sorted(d)))')
  last_out=$out
  expect "stop gate ($tag $1) $3" "$2" "$got"
}

dialect_gate_suite() { # dialect_gate_suite <python> <tag>
  py=$1 tag=$2
  local f key want repo r
  tool Read '{"file_path":"app.py"}' >"$tmp/$tag-dro.jsonl"   # a Claude transcript with no write: Claude would let this stop
  for f in --agy; do
    key=stop_hook_active want="block decision,reason"
    [ "$f" = --agy ] && key=continuationActive want="continue decision,reason"
    repo="$tmp/dg-$tag$f"; mkrepo "$repo"
    echo "x = 1" >"$repo/app.py"
    dgate $f allow "$key true allows" "{\"cwd\":\"$repo\",\"$key\":true}"
    dgate $f allow "clean tree" "{\"cwd\":\"$tmp\"}"
    dgate $f "$want" "a Claude transcript that shows no write is not read" "{\"cwd\":\"$repo\",\"transcript_path\":\"$tmp/$tag-dro.jsonl\",\"transcriptPath\":\"$tmp/$tag-dro.jsonl\"}"
    has "stop gate ($tag $f) the reason names the command" "$last_out" "~/.agents/modules/verify/verify"
    [ -s "$(gitdir_of "$repo")/agent-global/stop-asked" ]
    expect "stop gate ($tag $f) asked-once file is in agent-global" 0 $?
    dgate $f allow "asked once for this tree" "{\"cwd\":\"$repo\"}"
    echo "x = 2" >"$repo/app.py"
    dgate $f "$want" "a new tree asks again" "{\"cwd\":\"$repo\"}"
    r="$tmp/dg-$tag$f-u"; mkrepo "$r"; echo "x = 1" >"$r/app.py"
    out=$(cd "$tmp" && printf '{"cwd":"%s"}' "$r" | "$py" "$here/stop-gate.py" $f 2>/dev/null)
    has "stop gate ($tag $f) answers about the repo in cwd, run from an unrelated folder" "$out" "app.py"
    r="$tmp/dg-$tag$f-k"; mkrepo "$r"; echo "x = 1" >"$r/app.py"
    dgate $f "$want" "the other tool's active key does not allow" "{\"cwd\":\"$r\",\"$([ "$f" = --agy ] && echo stop_hook_active || echo continuationActive)\":true}"
  done
  # no flag, --codex and an unknown flag keep Claude's format and still read its transcript
  for f in "" --codex --nonsense; do
    r="$tmp/dg-$tag-c$f"; mkrepo "$r"; echo "x = 1" >"$r/app.py"
    dgate "$f" allow "no write in a Claude transcript allows" "{\"cwd\":\"$r\",\"transcript_path\":\"$tmp/$tag-dro.jsonl\"}"
    dgate "$f" "block decision,reason" "no transcript asks in Claude's format" "{\"cwd\":\"$r\"}"
    dgate "$f" allow "stop_hook_active allows" "{\"cwd\":\"$r\",\"stop_hook_active\":true}"
    r="$tmp/dg-$tag-u$f"; mkrepo "$r"; echo "x = 1" >"$r/app.py"
    out=$(cd "$tmp" && printf '{"cwd":"%s"}' "$r" | "$py" "$here/stop-gate.py" $f 2>/dev/null)
    has "stop gate ($tag ${f:-plain}) answers about the repo in cwd, run from an unrelated folder" "$out" "app.py"
  done
}

gate_suite python3 py
dialect_gate_suite python3 py

# ---- verify: running ------------------------------------------------------------------------------

r="$tmp/run"
mkrepo "$r"
mkdir "$r/.agents"
printf '# a comment\n\ntrue\necho boom-line; exit 1\n' >"$r/.agents/checks"
echo "x = 1" >"$r/app.py"
rec="$(gitdir_of "$r")/agent-global/verify.json"
out=$(vin "$r"); rc=$?
expect "verify: a failing check exits 1" 1 $rc
has "verify: start line" "$out" "[1/2] true: true"
has "verify: PASS row" "$out" "PASS"
has "verify: FAIL row" "$out" "FAIL"
has "verify: output tail of the failing check" "$out" "boom-line"
expect "verify: record result" fail "$(jget "$rec" 'd["result"]')"
expect "verify: record checks" "PASS,FAIL" "$(jget "$rec" '",".join(c["result"] for c in d["checks"])')"
expect "verify: record check names" "true|echo boom-line; exit 1" "$(jget "$rec" '"|".join(c["name"] for c in d["checks"])')"
expect "verify: record tree is the tree identity" "$(ident "$r")" "$(jget "$rec" 'd["tree"]')"
has "verify: record has a timestamp" "$(jget "$rec" 'd["time"]')" "T"

printf 'true\n' >"$r/.agents/checks"
out=$(vin "$r"); rc=$?
expect "verify: a passing run exits 0" 0 $rc
expect "verify: record result after a pass" pass "$(jget "$rec" 'd["result"]')"
expect "verify: no temp file left beside the record" 0 "$(ls "$(dirname "$rec")" | grep -c tmp)"

# the tail is the last 20 lines
printf 'i=0; while [ $i -lt 30 ]; do echo line-$i; i=$((i+1)); done; exit 1\n' >"$r/.agents/checks"
out=$(vin "$r")
has "verify: last line of the tail" "$out" "line-29"
has "verify: first line of the 20" "$out" "line-10"
lacks "verify: older lines are cut" "$out" "line-9
"

# CI=1, stdin closed
printf 'test "$CI" = 1 && ! read x\n' >"$r/.agents/checks"
vin "$r" >/dev/null </dev/zero; rc=$?
expect "verify: CI=1 and stdin closed" 0 $rc

# a run that leaves caches behind keeps the identity
c="$tmp/cache"
mkrepo "$c"
mkdir "$c/.agents"
echo "x = 1" >"$c/app.py"
printf 'mkdir -p node_modules .pytest_cache pkg/__pycache__ && echo x >node_modules/x && echo y >.pytest_cache/y && echo z >pkg/__pycache__/m.pyc\n' >"$c/.agents/checks"
before=$(ident "$c")
vin "$c" >/dev/null
after=$(ident "$c")
expect "identity: same before and after a run that leaves caches" "$before" "$after"
expect "identity: the record holds that identity" "$before" "$(jget "$(gitdir_of "$c")/agent-global/verify.json" 'd["tree"]')"
echo "y = 2" >"$c/other.py"
[ "$(ident "$c")" != "$before" ]
expect "identity: a new code file changes it" 0 $?
rm "$c/other.py"
echo "more" >>"$c/app.py"
[ "$(ident "$c")" != "$before" ]
expect "identity: an edit to a code file changes it" 0 $?

# --timeout
t="$tmp/slow"
mkrepo "$t"
mkdir "$t/.agents"
printf 'sleep 28.7; true\n' >"$t/.agents/checks"
t0=$(date +%s)
out=$(vin "$t" --timeout 1); rc=$?
expect "verify: a timed-out check exits 1" 1 $rc
has "verify: TIMEOUT row" "$out" "TIMEOUT"
[ $(($(date +%s) - t0)) -lt 15 ]
expect "verify: the sleeping check was cut short" 0 $?
if command -v pgrep >/dev/null 2>&1; then
  pgrep -f 'sleep 28.7' >/dev/null
  expect "verify: the whole process group was killed" 1 $?
fi
expect "verify: record result after a timeout" fail "$(jget "$(gitdir_of "$t")/agent-global/verify.json" 'd["result"]')"
expect "verify: record names the timeout" TIMEOUT "$(jget "$(gitdir_of "$t")/agent-global/verify.json" 'd["checks"][0]["result"]')"

# no checks
e="$tmp/empty"
mkrepo "$e"
out=$(vin "$e"); rc=$?
expect "verify: no checks exits 3" 3 $rc
has "verify: no checks says nothing was verified" "$out" "nothing was verified"
has "verify: no checks says to add the file only when asked" "$out" "add that file only when the user asks"
lacks "verify: no checks does not tell the agent to declare them" "$out" "Declare"
[ ! -e "$(gitdir_of "$e")/agent-global/verify.json" ]
expect "verify: no checks writes no record" 0 $?
out=$(vin "$e" --list); rc=$?
expect "verify --list: none exits 3" 3 $rc
expect "verify --list: none prints nothing" "" "$out"

# outside a repository
o="$tmp/norepo"
mkdir -p "$o/.agents"
printf 'true\n' >"$o/.agents/checks"
out=$(vin "$o"); rc=$?
expect "verify: outside a repository still runs" 0 $rc
has "verify: outside a repository prints PASS" "$out" "PASS"
expect "verify: outside a repository writes nothing" ".agents" "$(ls -A "$o")"

# from a subfolder the root's checks are used
mkdir "$r/sub"
printf 'pwd; exit 1\n' >"$r/.agents/checks"
out=$(vin "$r/sub")
has "verify: runs from the repository root" "$out" "$r"

# scripts/agent/verify.sh as the check
s="$tmp/own"
mkrepo "$s"
mkdir -p "$s/scripts/agent" "$s/.agents"
printf '#!/bin/sh\necho own-ran\nexit 1\n' >"$s/scripts/agent/verify.sh"
chmod +x "$s/scripts/agent/verify.sh"
printf 'true\n' >"$s/.agents/checks"
printf '{"scripts":{"lint":"x"}}' >"$s/package.json"
expect "detect: verify.sh wins over checks and detection" "$(tab 'scripts/agent/verify.sh\tscripts/agent/verify.sh')" "$(vin "$s" --list)"
out=$(vin "$s"); rc=$?
expect "verify: verify.sh failure exits 1" 1 $rc
has "verify: verify.sh output tail" "$out" "own-ran"
chmod -x "$s/scripts/agent/verify.sh"
expect "detect: a verify.sh that is not executable is skipped" "$(tab 'true\ttrue')" "$(vin "$s" --list)"

# ---- verify: choosing the checks ---------------------------------------------------------------------

listin() { vin "$1" --list; }

c="$tmp/decl"
mkproj "$c"
mkdir "$c/.agents"
printf '# note\n\n  make lint  \n\necho a, b\n' >"$c/.agents/checks"
printf '{"scripts":{"lint":"x"}}' >"$c/package.json"
expect "detect: .agents/checks beats detection, skips comments and blanks" "$(tab 'make lint\tmake lint\necho a, b\techo a, b')" "$(listin "$c")"

node_case() { # node_case <label> <lockfile or -> <package manager>
  local d="$tmp/node-$2-$3"
  mkproj "$d"
  printf '{"scripts":{"test":"vitest","typecheck":"tsc --noEmit","lint":"eslint ."}}' >"$d/package.json"
  [ "$2" = - ] || : >"$d/$2"
  expect "detect: $1" "$(tab "lint\\t$3 run lint\\ntypecheck\\t$3 run typecheck\\ntest\\t$3 run test")" "$(listin "$d")"
}
node_case "package.json with npm" - npm
node_case "package.json with pnpm-lock.yaml" pnpm-lock.yaml pnpm
node_case "package.json with yarn.lock" yarn.lock yarn
node_case "package.json with bun.lock" bun.lock bun
node_case "package.json with bun.lockb" bun.lockb bun

d="$tmp/node-pick"
mkproj "$d"
printf '{"scripts":{"tsc":"a","check-types":"b","test":"echo \\"Error: no test specified\\" && exit 1"}}' >"$d/package.json"
expect "detect: first typecheck script wins, placeholder test skipped" "$(tab 'check-types\tnpm run check-types')" "$(listin "$d")"
d="$tmp/node-none"
mkproj "$d"
printf '{"name":"x"}' >"$d/package.json"
listin "$d" >/dev/null; expect "detect: package.json without scripts finds nothing" 3 $?
printf '{broken' >"$d/package.json"
listin "$d" >/dev/null; expect "detect: a broken package.json finds nothing" 3 $?

py_proj() { # py_proj <dir> <pyproject text> [extra files...]
  local d="$tmp/$1"
  mkproj "$d"
  printf '%s\n' "$2" >"$d/pyproject.toml"
  shift 2
  for f in "$@"; do case $f in */) mkdir -p "$d/$f" ;; *) : >"$d/$f" ;; esac; done
}
cfg='[tool.ruff]
line-length = 100
[tool.mypy]
strict = true'
py_proj py1 "$cfg" tests/
expect "detect: Python with ruff on PATH" "$(tab 'ruff\truff check .\nmypy\tmypy .\npytest\tpython3 -m pytest -q')" "$(cd "$tmp/py1" && PATH="$tmp/fake:$PATH" "$V" --list)"
expect "detect: Python without ruff on PATH skips ruff" "$(tab 'mypy\tmypy .\npytest\tpython3 -m pytest -q')" "$(listin "$tmp/py1")"
py_proj py2 "$cfg" tests/ uv.lock
expect "detect: uv.lock with uv on PATH" "$(tab 'ruff\truff check .\nmypy\tmypy .\npytest\tuv run pytest -q')" "$(cd "$tmp/py2" && PATH="$tmp/fake:$PATH" "$V" --list)"
expect "detect: uv.lock without uv on PATH" "$(tab 'mypy\tmypy .\npytest\tpython3 -m pytest -q')" "$(listin "$tmp/py2")"
py_proj py3 "[project]
name = 'x'" test/
expect "detect: ruff on PATH but not configured, test/ folder" "$(tab 'pytest\tpython3 -m pytest -q')" "$(cd "$tmp/py3" && PATH="$tmp/fake:$PATH" "$V" --list)"
py_proj py4 "[project]
name = 'x'" setup.py ruff.toml
expect "detect: setup.py with ruff.toml, no tests" "$(tab 'ruff\truff check .')" "$(cd "$tmp/py4" && PATH="$tmp/fake:$PATH" "$V" --list)"
py_proj py5 "[tool.pytest.ini_options]
addopts = '-q'"
expect "detect: pytest config without a tests folder" "$(tab 'pytest\tpython3 -m pytest -q')" "$(listin "$tmp/py5")"
py_proj py6 "[project]
name = 'x'" mypy.ini
expect "detect: mypy.ini" "$(tab 'mypy\tmypy .')" "$(listin "$tmp/py6")"
py_proj py7 "[project]
name = 'x'"
listin "$tmp/py7" >/dev/null; expect "detect: Python with nothing configured finds nothing" 3 $?

d="$tmp/cargo"; mkproj "$d"; : >"$d/Cargo.toml"
expect "detect: Cargo.toml" "$(tab 'cargo check\tcargo check --quiet\ncargo test\tcargo test --quiet')" "$(listin "$d")"
d="$tmp/go"; mkproj "$d"; : >"$d/go.mod"
expect "detect: go.mod" "$(tab 'go vet\tgo vet ./...\ngo test\tgo test ./...')" "$(listin "$d")"

mk_make() { # mk_make <dir> <Makefile text>
  mkproj "$tmp/$1"
  printf '%b' "$2" >"$tmp/$1/Makefile"
}
mk_make mk1 'check:\n\ttrue\n'
expect "detect: Makefile check target" "$(tab 'make check\tmake check')" "$(listin "$tmp/mk1")"
mk_make mk2 'test:\n\ttrue\n'
expect "detect: Makefile test target alone" "$(tab 'make test\tmake test')" "$(listin "$tmp/mk2")"
mk_make mk3 'test:\n\ttrue\ncheck: test\n\ttrue\n'
expect "detect: Makefile with check and test uses check" "$(tab 'make check\tmake check')" "$(listin "$tmp/mk3")"
mk_make mk4 'test:\n\ttrue\n'
printf '{"scripts":{"lint":"x"}}' >"$tmp/mk4/package.json"
expect "detect: make test is not used when something else was detected" "$(tab 'lint\tnpm run lint')" "$(listin "$tmp/mk4")"
mk_make mk5 'check:\n\ttrue\n'
printf '{"scripts":{"lint":"x"}}' >"$tmp/mk5/package.json"
expect "detect: make check is added to detected checks" "$(tab 'lint\tnpm run lint\nmake check\tmake check')" "$(listin "$tmp/mk5")"
mk_make mk6 'check := 1\n'
listin "$tmp/mk6" >/dev/null; expect "detect: a make variable is not a target" 3 $?

# more kinds of project
kind() { # kind <dir> <files or folders (trailing /)...>
  local d="$tmp/$1"; shift
  mkproj "$d"
  for f in "$@"; do case $f in */) mkdir -p "$d/$f" ;; *) : >"$d/$f" ;; esac; done
}
kind sw1 Package.swift
expect "detect: Package.swift" "$(tab 'swift build\tswift build')" "$(listin "$tmp/sw1")"
kind sw2 Package.swift Tests/
expect "detect: Package.swift with Tests" "$(tab 'swift build\tswift build\nswift test\tswift test')" "$(listin "$tmp/sw2")"
kind gr1 gradlew build.gradle
expect "detect: gradlew" "$(tab 'gradle check\t./gradlew check')" "$(listin "$tmp/gr1")"
kind gr2 settings.gradle.kts
expect "detect: settings.gradle.kts without gradlew" "$(tab 'gradle check\tgradle check')" "$(listin "$tmp/gr2")"
kind mv1 mvnw pom.xml
expect "detect: mvnw" "$(tab 'mvn test\t./mvnw -q test')" "$(listin "$tmp/mv1")"
kind mv2 pom.xml
expect "detect: pom.xml without mvnw" "$(tab 'mvn test\tmvn -q test')" "$(listin "$tmp/mv2")"
kind net1 App.csproj
expect "detect: a glob marker (*.csproj)" "$(tab 'dotnet build\tdotnet build\ndotnet test\tdotnet test')" "$(listin "$tmp/net1")"
kind net2 a.sln
expect "detect: *.sln" "$(tab 'dotnet build\tdotnet build\ndotnet test\tdotnet test')" "$(listin "$tmp/net2")"
kind dt1 pubspec.yaml
printf 'name: x\ndependencies:\n  flutter:\n    sdk: flutter\n' >"$tmp/dt1/pubspec.yaml"; mkdir "$tmp/dt1/test"
expect "detect: Flutter with test folder" "$(tab 'flutter analyze\tflutter analyze\nflutter test\tflutter test')" "$(listin "$tmp/dt1")"
kind dt2 pubspec.yaml
expect "detect: Dart without test folder" "$(tab 'dart analyze\tdart analyze')" "$(listin "$tmp/dt2")"
kind dt3 pubspec.yaml test/
expect "detect: Dart with test folder" "$(tab 'dart analyze\tdart analyze\ndart test\tdart test')" "$(listin "$tmp/dt3")"
kind rb1 Gemfile .rubocop.yml spec/
expect "detect: Ruby with rubocop and spec" "$(tab 'rubocop\tbundle exec rubocop\nrspec\tbundle exec rspec')" "$(listin "$tmp/rb1")"
kind rb2 Gemfile Rakefile test/
expect "detect: Ruby with Rakefile and test" "$(tab 'rake test\tbundle exec rake test')" "$(listin "$tmp/rb2")"
kind rb3 Gemfile
listin "$tmp/rb3" >/dev/null; expect "detect: a bare Gemfile finds nothing" 3 $?
kind ph1 composer.json
printf '{"scripts":{"lint":"x","test":"y"}}' >"$tmp/ph1/composer.json"
expect "detect: composer lint and test scripts" "$(tab 'lint\tcomposer run-script lint\ntest\tcomposer run-script test')" "$(listin "$tmp/ph1")"
kind ph2 composer.json phpunit.xml.dist
printf '{"name":"x"}' >"$tmp/ph2/composer.json"
expect "detect: composer without scripts, phpunit.xml.dist" "$(tab 'phpunit\tvendor/bin/phpunit')" "$(listin "$tmp/ph2")"
kind ex1 mix.exs
expect "detect: mix.exs" "$(tab 'mix test\tmix test')" "$(listin "$tmp/ex1")"
kind nd1 package.json Package.swift
printf '{"scripts":{"lint":"x"}}' >"$tmp/nd1/package.json"
expect "detect: Node is unchanged beside a new kind" "$(tab 'lint\tnpm run lint\nswift build\tswift build')" "$(listin "$tmp/nd1")"

# a project in a subfolder
sp="$tmp/mono"
mkproj "$sp"
mkdir -p "$sp/app/src/deep" "$sp/app/.agents" "$sp/other"
: >"$sp/app/go.mod"
git -C "$sp" add -A && git -C "$sp" commit -q -m init   # nothing changed: the current folder decides
expect "subfolder: found from a nested folder" "$(tab 'app: go vet\tgo vet ./...\napp: go test\tgo test ./...')" "$(listin "$sp/app/src/deep")"
expect "subfolder: not found from a sibling folder" "" "$(listin "$sp/other")"
printf 'pwd; true\n' >"$sp/app/.agents/checks"
git -C "$sp" add -A && git -C "$sp" commit -q -m checks
expect "subfolder: .agents/checks wins over detection there" "$(tab 'app: pwd; true\tpwd; true')" "$(listin "$sp/app/src")"
out=$(vin "$sp/app/src/deep"); rc=$?
expect "subfolder: a run exits 0" 0 $rc
has "subfolder: the run names the folder" "$out" "Checks from subfolder app."
has "subfolder: checks run from that folder" "$out" "PASS"
printf 'pwd >"$PWD/where"\n' >"$sp/app/.agents/checks"
vin "$sp/app/src" >/dev/null
expect "subfolder: the check ran in the subfolder" 0 "$([ -f "$sp/app/where" ]; echo $?)"
mkdir -p "$sp/.agents"
printf 'true\n' >"$sp/.agents/checks"
expect "subfolder: a root with checks wins" "$(tab 'true\ttrue')" "$(listin "$sp/app/src")"
out=$(vin "$sp/app/src"); lacks "subfolder: no subfolder line when the root wins" "$out" "subfolder"
mkproj "$tmp/nothing"; mkdir -p "$tmp/nothing/a/b"
listin "$tmp/nothing/a/b" >/dev/null; expect "subfolder: nothing found stays exit 3" 3 $?

# monorepo: the changed files decide
m="$tmp/mono2"
mkrepo "$m"
mkdir -p "$m/web/src/deep" "$m/web/.agents" "$m/api/.agents" "$m/lib"
printf 'pwd >ran.txt\n' >"$m/web/.agents/checks"
printf 'pwd >ran.txt\n' >"$m/api/.agents/checks"
: >"$m/web/src/a.py" && : >"$m/api/b.py"
git -C "$m" add -A && git -C "$m" commit -q -m init
W="$(tab 'web: pwd >ran.txt\tpwd >ran.txt')" A="$(tab 'api: pwd >ran.txt\tpwd >ran.txt')"
expect "monorepo: root session, nothing changed, nothing found" "" "$(listin "$m")"
echo 1 >>"$m/web/src/deep/new.py"
expect "monorepo: root session, change in web gives web's checks" "$W" "$(listin "$m")"
git -C "$m" add -A && git -C "$m" commit -q -m web
echo 1 >>"$m/api/b.py"
expect "monorepo: session in web, change only in api gives api's checks" "$A" "$(listin "$m/web/src")"
expect "monorepo: root session, change in api gives api's checks" "$A" "$(listin "$m")"
echo 1 >>"$m/lib/x.py"
expect "monorepo: a change in a folder without checks leads nowhere, api still decides" "$A" "$(listin "$m/web")"
out=$(vin "$m" --list); lacks "monorepo: --list prints only the list" "$out" "No checks cover"
echo 1 >>"$m/web/src/a.py"
expect "monorepo: changes in both give both, sorted" "$A
$W" "$(listin "$m")"
out=$(vin "$m/lib"); rc=$?
expect "monorepo: both folders' checks pass" 0 $rc
has "monorepo: a changed folder without checks is named" "$out" "No checks cover the changes in lib."
has "monorepo: the line names every folder" "$out" "Checks from subfolders api, web."
has "monorepo: progress lines carry the folder" "$out" "[2/2] web: pwd >ran.txt"
has "monorepo: the table carries the folder" "$out" "api: pwd >ran.txt"
expect "monorepo: api's check ran in api" "$m/api" "$(cat "$m/api/ran.txt")"
expect "monorepo: web's check ran in web" "$m/web" "$(cat "$m/web/ran.txt")"
expect "monorepo: the record names the folders" "api: pwd >ran.txt|web: pwd >ran.txt" "$(jget "$(gitdir_of "$m")/agent-global/verify.json" '"|".join(c["name"] for c in d["checks"])')"
expect "monorepo: the record passes when every check passed" pass "$(jget "$(gitdir_of "$m")/agent-global/verify.json" 'd["result"]')"
printf 'false\n' >"$m/api/.agents/checks"
vin "$m" >/dev/null; rc=$?
expect "monorepo: one failing folder fails the run" 1 $rc
expect "monorepo: and the record" fail "$(jget "$(gitdir_of "$m")/agent-global/verify.json" 'd["result"]')"
git -C "$m" checkout -q -- . && git -C "$m" clean -q -fd
echo 1 >>"$m/README.py"
expect "monorepo: a change at the root leads nowhere, the current folder decides" "$W" "$(listin "$m/web/src")"
mkdir "$m/.agents" && printf 'true\n' >"$m/.agents/checks"
expect "monorepo: a root with checks ignores subfolders" "$(tab 'true\ttrue')" "$(listin "$m")"

rm -rf "$m/.agents"
git -C "$m" checkout -q -- . && git -C "$m" clean -q -fd
echo 1 >>"$m/web/src/a.py"; echo 1 >>"$m/api/b.py"
out=$(vin "$m"); lacks "monorepo: no uncovered line when every changed folder has checks" "$out" "No checks cover"
mkdir -p "$m/tools/a/b" "$m/tools/c"
echo 1 >>"$m/tools/a/x.py"; echo 1 >>"$m/tools/a/b/y.py"; echo 1 >>"$m/tools/c/z.py"
out=$(vin "$m")
has "monorepo: uncovered folders are the top-most ones, sorted" "$out" "No checks cover the changes in tools/a, tools/c."
for d in 1 2 3 4 5 6; do mkdir "$m/u$d"; echo 1 >>"$m/u$d/x.py"; done
out=$(vin "$m"); has "monorepo: at most five uncovered folders, then a count" "$out" "No checks cover the changes in tools/a, tools/c, u1, u2, u3 and 3 more."
mkdir "$m/.agents" && printf 'true\n' >"$m/.agents/checks"
out=$(vin "$m"); lacks "monorepo: no uncovered line when the root has checks" "$out" "No checks cover"

# many changed files in a few folders: each folder is examined once, so this is quick
big="$tmp/big"
mkrepo "$big"
for d in 1 2 3 4; do
  mkdir -p "$big/d$d/sub"
  python3 -c 'import sys; [open("%s/f%d.ts" % (sys.argv[1], i), "w").close() for i in range(1500)]' "$big/d$d/sub"
done
t0=$(date +%s)
listin "$big" >/dev/null
[ $(($(date +%s) - t0)) -le 6 ]
expect "monorepo: 6000 changed files in 4 folders are chosen quickly" 0 $?

# ---- the Python files under the system Python 3.9 as well --------------------------------------------

if [ -x /usr/bin/python3 ] && [ "$(command -v python3)" != /usr/bin/python3 ]; then
  gate_suite /usr/bin/python3 sys
  dialect_gate_suite /usr/bin/python3 sys
  expect "system python: --list" "$(tab 'true\ttrue')" "$(cd "$tmp/norepo" && /usr/bin/python3 "$V" --list)"
  out=$(cd "$r" && printf 'true\n' >.agents/checks && /usr/bin/python3 "$V"); rc=$?
  expect "system python: verify runs" 0 $rc
  expect "system python: verify writes a record" pass "$(jget "$rec" 'd["result"]')"
fi

# ---- session note -----------------------------------------------------------------------------------

note() { (cd "$1" && printf '%s' '{"hook":"SessionStart"}' | sh "$NOTE" 2>&1); }
nr="$tmp/note"
mkrepo "$nr"
mkdir "$nr/.agents"
printf 'true\nfalse\n' >"$nr/.agents/checks"
want='Checks for this project: true, false. Run ~/.agents/modules/verify/verify before you report code as done.'
t0=$(date +%s)
expect "note: one line naming the checks" "$want" "$(note "$nr")"
[ $(($(date +%s) - t0)) -le 2 ]
expect "note: finishes within two seconds" 0 $?
ln -s "$NOTE" "$tmp/linked-note.sh"
expect "note: works through a symlink" "$want" "$(cd "$nr" && sh "$tmp/linked-note.sh" </dev/null 2>&1)"
(cd "$nr" && sh "$NOTE" </dev/null >/dev/null 2>&1); expect "note: exits 0" 0 $?
expect "note: nothing when the project has no checks" "" "$(note "$e")"
expect "note: nothing outside a repository" "" "$(note "$tmp")"
mkrepo "$nr-own"; mkdir -p "$nr-own/.agents" "$nr-own/scripts/agent"; printf 'true\n' >"$nr-own/.agents/checks"; : >"$nr-own/scripts/agent/session-context.sh"

# The note in the other agents' formats: --agy wraps the same line in that tool's JSON;
# --codex and an unknown flag leave it plain.
dnote() { (cd "$1" && printf '%s' '{"hook":"SessionStart"}' | sh "$NOTE" $2 2>&1); }
unwrap() { # unwrap <flag>: the line inside the JSON on stdin, after checking the exact keys
  python3 -c '
import json, sys
d = json.load(sys.stdin)
assert list(d) == ["injectSteps"] and len(d["injectSteps"]) == 1, d
assert list(d["injectSteps"][0]) == ["systemMessage"] and list(d["injectSteps"][0]["systemMessage"]) == ["systemMessage"], d
print(d["injectSteps"][0]["systemMessage"]["systemMessage"])' "$1"
}
for f in --agy; do
  expect "note $f: the line inside the tool's JSON" "$want" "$(dnote "$nr" $f | unwrap $f)"
  expect "note $f: one line of output" 1 "$(dnote "$nr" $f | wc -l | tr -d ' ')"
  expect "note $f: nothing when the project has no checks" "" "$(dnote "$e" $f)"
  expect "note $f: nothing outside a repository" "" "$(dnote "$tmp" $f)"
  expect "note $f: nothing when the project has its own session script" "" "$(dnote "$nr-own" $f)"
  (cd "$nr" && sh "$NOTE" $f </dev/null >/dev/null 2>&1); expect "note $f: exits 0" 0 $?
done
expect "note --codex: plain line" "$want" "$(dnote "$nr" --codex)"
expect "note: an unknown flag leaves the line plain" "$want" "$(dnote "$nr" --nonsense)"
expect "note --agy --nonsense: still JSON" "$want" "$(dnote "$nr" "--nonsense --agy" | unwrap --agy)"
# Antigravity runs hooks from another folder and sends the project folder as cwd on stdin.
for f in "" --codex --agy; do
  got=$(cd "$tmp" && printf '{"cwd":"%s"}' "$nr" | sh "$NOTE" $f 2>&1)
  case $f in --agy) got=$(printf '%s' "$got" | unwrap $f) ;; esac
  expect "note ${f:-plain}: cwd on stdin names that project's checks, from an unrelated folder" "$want" "$got"
done
expect "note: an unusable cwd stays in the current folder" "$want" "$(cd "$nr" && printf '{"cwd":"%s/nope"}' "$tmp" | sh "$NOTE" 2>&1)"
expect "note: a cwd that is not a string stays in the current folder" "$want" "$(cd "$nr" && printf '{"cwd":3}' | sh "$NOTE" 2>&1)"
mkdir -p "$nr/scripts/agent"
: >"$nr/scripts/agent/session-context.sh"
expect "note: nothing when the project has its own session script" "" "$(note "$nr")"

# A check that writes a code file leaves a new tree: the record covers it, so the gate stays quiet.
w="$tmp/writes"; mkrepo "$w"; mkdir -p "$w/.agents"
echo "x = 1" >"$w/app.py"
printf 'echo generated >next-env.d.ts\n' >"$w/.agents/checks"
vin "$w" >/dev/null 2>&1
py=python3 tag=writes
gate allow "a check wrote a code file during the run" "{\"cwd\":\"$w\"}"
echo "notes" >"$w/README.md"
gate allow "a doc edited after the run" "{\"cwd\":\"$w\"}"
echo "x = 2" >"$w/app.py"
gate block "code edited after the run" "{\"cwd\":\"$w\"}"

# Stopping verify stops the check it is running. The check is found by its parent, not by name.
k="$tmp/killed"; mkrepo "$k"; mkdir -p "$k/.agents"
printf 'sleep 45\n' >"$k/.agents/checks"
(cd "$k" && exec "$V" >/dev/null 2>&1) &
vpid=$!
i=0; child=
while [ $i -lt 50 ] && [ -z "$child" ]; do
  child=$(pgrep -P "$vpid" 2>/dev/null | head -n 1)
  [ -n "$child" ] || sleep 0.2
  i=$((i + 1))
done
kill -TERM "$vpid" 2>/dev/null
wait "$vpid" 2>/dev/null
sleep 0.3
if [ -n "$child" ]; then
  kill -0 "$child" 2>/dev/null && left=running || left=gone
  expect "verify: a stopped run leaves no check behind" gone "$left"
fi

# A tree that already passed is not checked again. Each check appends a line to a log outside the repository.
rr="$tmp/reuse"; mkrepo "$rr"; mkdir -p "$rr/.agents"
echo "x = 1" >"$rr/app.py"
rlog="$tmp/reuse.log"
rrec="$(gitdir_of "$rr")/agent-global/verify.json"
runs() { wc -l <"$rlog" 2>/dev/null | tr -d ' ' || echo 0; }
fresh() { printf 'echo ran >>%s\n' "$rlog" >"$rr/.agents/checks"; rm -f "$rlog" "$rrec"; vin "$rr" >/dev/null; }  # one passing run
retime() { python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); exec(sys.argv[2]); json.dump(d, open(p, "w"))' "$rrec" "$1"; }
fresh
expect "reuse: the first run runs the check" 1 "$(runs)"
out=$(vin "$rr"); rc=$?
expect "reuse: the same tree again exits 0" 0 $rc
expect "reuse: the same tree again runs nothing" 1 "$(runs)"
has "reuse: the line says the checks already passed" "$out" "already passed on this exact tree"
has "reuse: the line names --force" "$out" "--force"
py=python3 tag=reuse
gate allow "the stop gate accepts the record a reused run left" "{\"cwd\":\"$rr\"}"
vin "$rr" --force >/dev/null
expect "reuse: --force runs again" 2 "$(runs)"
fresh; echo "x = 2" >>"$rr/app.py"; vin "$rr" >/dev/null
expect "reuse: a changed byte runs again" 2 "$(runs)"
fresh; echo "y = 1" >"$rr/new.py"; vin "$rr" >/dev/null
expect "reuse: a new untracked file runs again" 2 "$(runs)"
rm -f "$rr/new.py"
fresh; printf 'echo ran >>%s\necho other >>%s\n' "$rlog" "$rlog" >"$rr/.agents/checks"; vin "$rr" >/dev/null
expect "reuse: a changed .agents/checks runs again" 3 "$(runs)"
printf 'echo ran >>%s; false\n' "$rlog" >"$rr/.agents/checks"; rm -f "$rlog" "$rrec"; vin "$rr" >/dev/null; vin "$rr" >/dev/null
expect "reuse: a failed record is never reused" 2 "$(runs)"
fresh; retime 'for c in d["checks"]: del c["command"]'; vin "$rr" >/dev/null
expect "reuse: an old-format record without commands runs again" 2 "$(runs)"
fresh; retime 'd["time"] = "2020-01-01T00:00:00+00:00"'; vin "$rr" >/dev/null
expect "reuse: a record older than 1 hour runs again" 2 "$(runs)"
fresh; retime 'd["time"] = (__import__("datetime").datetime.now(__import__("datetime").timezone.utc) - __import__("datetime").timedelta(minutes=50)).isoformat(timespec="seconds")'; vin "$rr" >/dev/null
expect "reuse: a record 50 minutes old is still reused" 1 "$(runs)"
fresh; retime 'd["time"] = (__import__("datetime").datetime.now(__import__("datetime").timezone.utc) - __import__("datetime").timedelta(minutes=70)).isoformat(timespec="seconds")'; vin "$rr" >/dev/null
expect "reuse: a record 70 minutes old runs again" 2 "$(runs)"
fresh; out=$(vin "$rr"); has "reuse: the line says ignored folders are not seen" "$out" "ignored folders"
# Files the stop gate's identity leaves out must still stop a reuse.
printf 'doc.md\n.env\n' >/dev/null
printf '.env\n' >"$rr/.gitignore"; echo a >"$rr/doc.md"; echo K=1 >"$rr/.env"; mkdir -p "$rr/docs"; echo d >"$rr/docs/g.txt"; echo r >"$rr/run.sh"
git -C "$rr" add -A; git -C "$rr" commit -q -m base2 -- .gitignore doc.md docs run.sh 2>/dev/null
fresh; vin "$rr" >/dev/null
expect "reuse: the same tree with docs and ignored files still skips" 1 "$(runs)"
fresh; echo more >>"$rr/doc.md"; vin "$rr" >/dev/null
expect "reuse: a changed .md runs again" 2 "$(runs)"; git -C "$rr" checkout -q -- doc.md 2>/dev/null || echo a >"$rr/doc.md"
fresh; echo n >"$rr/new.txt"; vin "$rr" >/dev/null
expect "reuse: a new .txt runs again" 2 "$(runs)"; rm -f "$rr/new.txt"
fresh; echo more >>"$rr/docs/g.txt"; vin "$rr" >/dev/null
expect "reuse: a changed file under docs/ runs again" 2 "$(runs)"; echo d >"$rr/docs/g.txt"
fresh; echo K=2 >"$rr/.env"; vin "$rr" >/dev/null
expect "reuse: a changed ignored .env runs again" 2 "$(runs)"; echo K=1 >"$rr/.env"
fresh; rm "$rr/doc.md"; vin "$rr" >/dev/null
expect "reuse: a deleted file runs again" 2 "$(runs)"; echo a >"$rr/doc.md"
fresh; chmod +x "$rr/run.sh"; vin "$rr" >/dev/null
expect "reuse: a changed file mode runs again" 2 "$(runs)"; chmod -x "$rr/run.sh"
fresh; printf 'echo ran >>%s; echo x >>%s/doc.md\n' "$rlog" "$rr" >"$rr/.agents/checks"; rm -f "$rlog" "$rrec"; vin "$rr" >/dev/null; vin "$rr" >/dev/null
expect "reuse: a check that changes a file is never reused" 2 "$(runs)"
git -C "$rr" checkout -q -- doc.md 2>/dev/null; rm -f "$rr/docs/g.txt.bak"
fresh; retime 'd["tree_after"] = "0" * 64'; vin "$rr" >/dev/null
expect "reuse: a record whose tree after the run differs runs again" 2 "$(runs)"
fresh; printf 'garbage' >"$rrec"; vin "$rr" >/dev/null
expect "reuse: an unreadable record runs again" 2 "$(runs)"

# ---- prove: the tests must fail on the base and pass with the change ------------------------------

P="$here/prove"
export PYTHONDONTWRITEBYTECODE=1
ptmp="$tmp/ptmp"; mkdir -p "$ptmp"
pin() { local d=$1; shift; (cd "$d" && TMPDIR="$ptmp" "$P" "$@" 2>/dev/null); }
pstate() { git -C "$1" status --porcelain; git -C "$1" stash list; git -C "$1" worktree list | wc -l; ls "$ptmp" | wc -l; }
pcase() { # pcase <label> <exit code> <verdict> <dir> prove-args...: also checks that nothing was left behind
  local label=$1 want=$2 verdict=$3 dir=$4 before after rc; shift 4
  before=$(pstate "$dir")
  POUT=$(pin "$dir" "$@"); rc=$?
  after=$(pstate "$dir")
  expect "prove: $label: exit code" "$want" "$rc"
  expect "prove: $label: the first line is the verdict" "$verdict" "$(printf '%s\n' "$POUT" | head -n 1 | sed 's/:.*//')"
  expect "prove: $label: status, stash, worktrees and temp folder unchanged" "$before" "$after"
  expect "prove: $label: one worktree, no temp folder" "1 0" "$(git -C "$dir" worktree list | wc -l | tr -d ' ') $(ls "$ptmp" | wc -l | tr -d ' ')"
}
pfix() { # a repository whose HEAD has a buggy add() and no test
  mkproj "$1"; mkdir -p "$1/tests"
  printf 'def add(a, b):\n    return a - b\n' >"$1/calc.py"
  git -C "$1" add -A && git -C "$1" commit -q -m buggy
}
pfixed() { printf 'def add(a, b):\n    return a + b\n' >"$1/calc.py"; }
ptest() { # ptest <file> <good|vacuous|broken>
  mkdir -p "$(dirname "$1")"
  case $2 in
    good) printf 'import os, sys\nsys.path.insert(0, os.getcwd())\nimport calc\nassert calc.add(2, 3) == 5, "add is broken"\n' >"$1" ;;
    vacuous) printf 'assert 1 + 1 == 2\n' >"$1" ;;
    broken) printf 'assert False, "always fails"\n' >"$1" ;;
  esac
}
T="python3 tests/test_calc.py"

d="$tmp/prove sp/a repo"; mkdir -p "$(dirname "$d")"; pfix "$d"; pfixed "$d"; ptest "$d/tests/test_calc.py" good
pcase "a good test for a fix, uncommitted, new untracked test, path with a space" 0 PROVEN "$d" -- python3 tests/test_calc.py
has "prove: the base run output is shown" "$POUT" "add is broken"
pcase "the command as one shell string" 0 PROVEN "$d" -- "$T && echo fine"
pcase "tests named by hand" 0 PROVEN "$d" --tests tests/test_calc.py -- $T
ptest "$d/tests/test_calc.py" vacuous
pcase "a test that passes either way" 1 "NOT PROVEN" "$d" -- $T
ptest "$d/tests/test_calc.py" broken
pcase "a test that fails either way" 2 FAILING "$d" -- $T
has "prove: FAILING shows the run with the change" "$POUT" "always fails"

d="$tmp/prove-branch"; pfix "$d"; git -C "$d" checkout -q -b fix; pfixed "$d"; ptest "$d/tests/test_calc.py" good
git -C "$d" add -A; git -C "$d" commit -q -m fix
pcase "a change committed on a branch (default branch main, no remote)" 0 PROVEN "$d" -- $T
pcase "no changed test between HEAD and main" 3 "COULD NOT RUN" "$d" --base HEAD -- $T
pcase "an explicit base" 0 PROVEN "$d" --base HEAD~1 --tests tests/test_calc.py -- $T
git -C "$d" checkout -q main
pcase "on the default branch with a clean tree: no tests" 3 "COULD NOT RUN" "$d" -- $T
has "prove: says there are no tests" "$POUT" "test"

d="$tmp/prove-origin"; pfix "$tmp/prove-src"; git clone -q "$tmp/prove-src" "$d"
git -C "$d" checkout -q -b fix; pfixed "$d"; ptest "$d/tests/test_calc.py" good; git -C "$d" add -A; git -C "$d" commit -q -m fix
pcase "a branch of a clone: the base is origin/HEAD" 0 PROVEN "$d" -- $T
git -C "$d" commit -q --allow-empty -m "more on top"
pcase "more commits on top" 0 PROVEN "$d" -- $T

d="$tmp/prove-mono"; mkdir -p "$d/pkg"; pfix "$d/pkg"; rm -rf "$d/pkg/.git"; git init -q -b main "$d"; git -C "$d" add -A; git -C "$d" commit -q -m base
pfixed "$d/pkg"; ptest "$d/pkg/tests/test_calc.py" good
pcase "run from a subfolder of the repository" 0 PROVEN "$d/pkg" -- $T

d="$tmp/prove-nf"; pfix "$d"; pfixed "$d"; ptest "$d/tests/test_calc.py" good
pcase "a command that does not exist" 3 "COULD NOT RUN" "$d" -- no-such-command-xyz
pcase "a timeout" 3 "COULD NOT RUN" "$d" --timeout 1 -- sleep 30
(cd "$tmp" && "$P" -- true >/dev/null 2>&1); expect "prove: not a repository exits 3" 3 $?
(cd "$d" && "$P" >/dev/null 2>&1); expect "prove: no command exits 3" 3 $?

pcase "an unknown base" 3 "COULD NOT RUN" "$d" --base no-such-ref -- $T
if [ -x /usr/bin/python3 ]; then
  out=$(cd "$d" && TMPDIR="$ptmp" /usr/bin/python3 "$P" -- $T 2>/dev/null); rc=$?
  expect "prove: system python" "0 PROVEN" "$rc $(printf '%s' "$out" | head -n 1 | sed 's/:.*//')"
fi

# which changed files count as tests, and that only they are copied
d="$tmp/prove-names"; mkproj "$d"; echo "x" >"$d/README.md"; git -C "$d" add -A; git -C "$d" commit -q -m base
for f in src/app.py src/x.test.ts src/x.spec.js test_y.py pkg/y_test.go src/ZTest.java ios/ZTests.swift __tests__/a.js e2e/b.js spec/c.rb tests/data.json docs/note.md src/contest.py src/latest.js; do
  mkdir -p "$d/$(dirname "$f")"; echo x >"$d/$f"
done
pcase "which files look like tests" 1 "NOT PROVEN" "$d" -- "find . -name .git -prune -o -type f -print | sort"
for f in src/x.test.ts src/x.spec.js ./test_y.py pkg/y_test.go src/ZTest.java ios/ZTests.swift __tests__/a.js e2e/b.js spec/c.rb tests/data.json; do has "prove: copies $f" "$POUT" "$f"; done
for f in src/app.py docs/note.md src/contest.py src/latest.js; do lacks "prove: does not copy $f" "$POUT" "$f"; done

# ignored dependency folders are linked into the base
d="$tmp/prove-deps"; mkproj "$d"; printf 'node_modules/\n.venv/\n' >"$d/.gitignore"; echo x >"$d/README.md"; mkdir -p "$d/web"
git -C "$d" add -A; git -C "$d" commit -q -m base
mkdir -p "$d/node_modules" "$d/web/node_modules" "$d/.venv"; : >"$d/node_modules/m"; : >"$d/web/node_modules/m"; : >"$d/.venv/m"
ptest "$d/tests/test_x.py" vacuous
pcase "node_modules at two depths and .venv are linked" 1 "NOT PROVEN" "$d" -- "test -f node_modules/m && test -f web/node_modules/m && test -f .venv/m && python3 tests/test_x.py"
expect "prove: the real dependency folders are untouched" "m m m" "$(ls "$d/node_modules" "$d/web/node_modules" "$d/.venv" | grep -v : | grep . | tr '\n' ' ' | sed 's/ $//')"

# stopping prove removes the worktree and the command it runs
d="$tmp/prove-kill"; pfix "$d"; pfixed "$d"; ptest "$d/tests/test_calc.py" good
(cd "$d" && TMPDIR="$ptmp" exec "$P" -- sleep 31.37 >/dev/null 2>&1) &
ppid=$!
i=0; while [ $i -lt 50 ] && [ "$(git -C "$d" worktree list | wc -l | tr -d ' ')" != 2 ]; do sleep 0.2; i=$((i + 1)); done
sleep 0.5
kill -TERM "$ppid" 2>/dev/null; wait "$ppid" 2>/dev/null; sleep 0.3
expect "prove: SIGTERM leaves no worktree and no temp folder" "1 0" "$(git -C "$d" worktree list | wc -l | tr -d ' ') $(ls "$ptmp" | wc -l | tr -d ' ')"
pgrep -f 'sleep 31.37' >/dev/null && left=running || left=gone
expect "prove: SIGTERM stops the command" gone "$left"

# both runs happen in the same clean copy: the whole change is copied in for the second
d="$tmp/prove-env"; pfix "$d"; echo ".env" >"$d/.gitignore"; git -C "$d" add -A; git -C "$d" commit -q -m ignore
pfixed "$d"; ptest "$d/tests/test_calc.py" good; echo secret >"$d/.env"
pcase "a test that needs an ignored file" 3 "COULD NOT RUN" "$d" -- "test -f .env && $T"
has "prove: explains the missing ignored file" "$POUT" "git ignores"
d="$tmp/prove-del"; pfix "$d"; echo old >"$d/old.py"; git -C "$d" add -A; git -C "$d" commit -q -m old
pfixed "$d"; ptest "$d/tests/test_calc.py" good; rm "$d/old.py"
pcase "a change that deletes a file" 0 PROVEN "$d" -- "test ! -e old.py && $T"
d="$tmp/prove-mv"; pfix "$d"; echo old >"$d/old.py"; git -C "$d" add -A; git -C "$d" commit -q -m old
pfixed "$d"; ptest "$d/tests/test_calc.py" good; git -C "$d" mv old.py new.py
pcase "a change that renames a file" 0 PROVEN "$d" -- "test ! -e old.py && test -f new.py && $T"
d="$tmp/prove-sp"; pfix "$d"; pfixed "$d"; ptest "$d/tests/test_calc.py" good
mkdir "$d/some dir"; echo x >"$d/some dir/da ta.txt"
pcase "a changed file with a space in its path" 0 PROVEN "$d" -- "test -f 'some dir/da ta.txt' && $T"
d="$tmp/prove-x"; pfix "$d"; pfixed "$d"; ptest "$d/tests/test_calc.py" good
printf '#!/bin/sh\nexit 0\n' >"$d/run.sh"; chmod +x "$d/run.sh"
pcase "an executable script keeps its mode" 0 PROVEN "$d" -- "test -x run.sh && $T"

d="$tmp/prove-wt"; pfix "$d"; pfixed "$d"; ptest "$d/tests/test_calc.py" good
git -C "$d" worktree add -q --detach "$tmp/prove-wt-other" HEAD; mv "$tmp/prove-wt-other" "$tmp/prove-wt-moved"
pin "$d" -- "$T" >/dev/null
expect "prove: a stale worktree of the user keeps its entry" 1 "$(ls "$d/.git/worktrees" | grep -c .)"
git -C "$d" worktree prune
d="$tmp/prove-gone"; pfix "$d"; pfixed "$d"; ptest "$d/tests/test_calc.py" good
pin "$d" -- "$T && rm -rf \"\$PWD\"" >/dev/null
expect "prove: no entry of its own is left" 0 "$(ls "$d/.git/worktrees" 2>/dev/null | grep -c .)"

echo "$((n - fail)) of $n verify cases passed"
[ "$fail" -eq 0 ]
