#!/usr/bin/env bash
# ~/.agents/modules/guard/test.sh: self-test for guard.py (bash 3.2 compatible).
#
# Feeds guard.py the JSON a tool would send and compares the verdict: allow (exit 0, no output),
# ask (exit 0, JSON on stdout) or refuse (exit 2). Every forbidden command line is data inside this
# file; nothing is ever run. Touches nothing outside a temporary folder. Runs the whole suite under
# python3 and, when it exists and differs, /usr/bin/python3. Exit 0 when every case passes.
# The cases for --gemini and --agy (each tool's own input and answer format) are in dialect_suite.
#   sh ~/.agents/modules/guard/test.sh

set -u
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0
n=0
GP="$here/guard.py"
GHOME="$HOME"
EXTRA=""
PY=python3

payload() { python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]},"cwd":sys.argv[2]}))' "$1" "$2"; }

# run <command> <cwd>: sets RC; stdout in $tmp/out, stderr in $tmp/err
run() {
  payload "$1" "$2" | env CLAUDE_PROJECT_DIR= HOME="$GHOME" "$PY" "$GP" $EXTRA >"$tmp/out" 2>"$tmp/err"
  RC=$?
}

verdict() {
  if [ "$RC" -eq 2 ]; then echo refuse
  elif [ "$RC" -ne 0 ]; then echo error
  elif [ -s "$tmp/out" ]; then echo ask
  else echo allow
  fi
}

# read_guard <allow|refuse> <file_path> [cwd]: the same verdicts for a Read tool call
read_guard() {
  local want=$1 got
  python3 -c 'import json,sys; print(json.dumps({"tool_name":"Read","tool_input":{"file_path":sys.argv[1]},"cwd":sys.argv[2]}))' "$2" "${3:-$tmp}" |
    env CLAUDE_PROJECT_DIR= HOME="$GHOME" "$PY" "$GP" >"$tmp/out" 2>"$tmp/err"
  RC=$?
  got=$(verdict)
  n=$((n + 1))
  if [ "$got" != "$want" ]; then
    fail=$((fail + 1))
    echo "FAIL guard ($PY): Read wanted $want, got $got: $2 (in $3)"
  fi
}

# guard <allow|ask|refuse> <command> [cwd]
guard() {
  local want=$1 cmd=$2 cwd=${3:-$tmp} got
  run "$cmd" "$cwd"
  got=$(verdict)
  n=$((n + 1))
  if [ "$got" != "$want" ]; then
    fail=$((fail + 1))
    echo "FAIL guard ($PY): wanted $want, got $got: $cmd"
  fi
}

# ok <description> <command that must succeed>
ok() {
  n=$((n + 1))
  if ! eval "$2" >/dev/null 2>&1; then
    fail=$((fail + 1))
    echo "FAIL guard ($PY): $1"
  fi
}

mkrepo() { # mkrepo <dir> [guard.json text]
  git init -q -b main "$1"
  mkdir -p "$1/scripts/server" "$1/infra/secrets" "$1/src" "$1/.agents"
  : >"$1/scripts/server/ship.sh"; : >"$1/infra/secrets/prod.conf"; : >"$1/.env"; : >"$1/.env.example"; : >"$1/src/a.txt"
  if [ $# -gt 1 ]; then printf '%s\n' "$2" >"$1/.agents/guard.json"; fi
}

git init -q -b main "$tmp/onmain"
git init -q -b feat/x "$tmp/onfeat"
mkrepo "$tmp/proj" '{"refuse":[{"cmd":"tofu"},{"run":"scripts/server/*"}],"ask":[{"cmd":"make","args":["deploy"]}],"secrets":[".env","infra/secrets/*.conf"],"shared_branches":["next"]}'
mkrepo "$tmp/plain"
mkrepo "$tmp/bad" '{not json'
mkrepo "$tmp/partial" '{"refuse":[{"cmd":5},"x",{"cmd":"tofu","run":"a"},{"cmd":"tofu","why":"state is shared"}],"ask":7,"secrets":[3,".env"],"shared_branches":"next"}'
mkdir -p "$tmp/up/.agents" "$tmp/home/.agents" "$tmp/home/work" "$tmp/broken" "$tmp/broken2"
printf '%s\n' '{"refuse":[{"cmd":"tofu"}]}' >"$tmp/up/.agents/guard.json"
git init -q -b main "$tmp/up/repo"
printf '%s\n' '{"refuse":[{"cmd":"tofu"}]}' >"$tmp/home/.agents/guard.json"
cp "$GP" "$tmp/broken/guard.py"; printf '%s\n' '{not json' >"$tmp/broken/rules.json"
cp "$GP" "$tmp/broken2/guard.py"; printf '%s\n' '{"shared_branches":7,"refuse":"x","ask":[{"cmd":3}],"secrets":4}' >"$tmp/broken2/rules.json"
mkdir -p "$tmp/own/scripts/agent" && : >"$tmp/own/scripts/agent/guard-bash.py"
mkdir -p "$tmp/rel" && git init -q -b main "$tmp/rel/sub"

# ---- other agents' formats: --gemini (BeforeTool) and --agy (PreToolUse) ----

# dpayload <flag> <shell|read|other> <value> <cwd> [dir_path]: the JSON that tool would send
dpayload() {
  python3 -c '
import json, sys
flag, kind, value, cwd = sys.argv[1:5]
dir_path = sys.argv[5] if len(sys.argv) > 5 else ""
if flag == "--gemini":
    name = {"shell": "run_shell_command", "read": "read_file", "other": "glob"}[kind]
    inp = {"command": value} if kind == "shell" else {"file_path": value} if kind == "read" else {"pattern": value}
    if dir_path:
        inp["dir_path"] = dir_path
    d = {"hook_event_name": "BeforeTool", "tool_name": name, "tool_input": inp, "cwd": cwd}
else:
    name = {"shell": "run_command", "read": "read_file", "other": "grep_search"}[kind]
    arg = {"shell": "CommandLine", "read": "Path", "other": "Query"}[kind]
    args = {arg: value}
    if dir_path:
        args["Cwd"] = dir_path
    d = {"hookEventName": "PreToolUse", "toolCall": {"id": "t1", "name": name, "args": args}, "cwd": cwd}
print(json.dumps(d))' "$@"
}

# dguard <flag> <allow|ask|refuse> <shell|read|other> <value> [cwd] [dir_path]
# dir_path is --gemini's tool_input.dir_path or --agy's toolCall.args.Cwd.
# Verdict as the tool reads it: --gemini refuses with exit 2 and asks with {"decision":"ask"};
# --agy always exits 0 and answers {"decision":"deny"} or {"decision":"force_ask"}.
dguard() {
  local flag=$1 want=$2 got
  dpayload "$flag" "$3" "$4" "${5:-$tmp}" "${6:-}" | env CLAUDE_PROJECT_DIR= HOME="$GHOME" "$PY" "$GP" "$flag" >"$tmp/out" 2>"$tmp/err"
  RC=$?
  got=$(python3 -c '
import json, sys
rc = int(sys.argv[1]); raw = open(sys.argv[2]).read()
d = json.loads(raw) if raw.strip() else {}
dec = d.get("decision")
print("refuse" if rc == 2 or dec == "deny" else "ask" if dec in ("ask", "force_ask") else "error" if rc else "allow")' "$RC" "$tmp/out")
  n=$((n + 1))
  if [ "$got" != "$want" ]; then
    fail=$((fail + 1))
    echo "FAIL guard ($PY $flag): $3 wanted $want, got $got: $4 (in ${5:-$tmp} ${6:-})"
  fi
}

# jshape <file> <python expression over d, the parsed JSON>: true when the output has that exact shape
jshape() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2"; }

dialect_suite() {
  local f
  for f in --gemini --agy; do
    dguard $f refuse shell 'git push --force origin main'
    dguard $f refuse shell 'cd infra && git push -f origin master'
    dguard $f ask shell 'terraform apply'
    dguard $f ask shell 'cd infra && terraform apply'
    dguard $f allow shell 'ls -la'
    dguard $f allow shell 'terraform plan'
    dguard $f refuse shell 'cat .env'
    dguard $f refuse shell 'rm -rf ~'
    dguard $f refuse shell 'terraform apply && git push -f origin main'
    dguard $f allow shell 'cat README.md'
    dguard $f refuse read .env
    dguard $f refuse read "$tmp/plain/.env"
    dguard $f refuse read ../.env "$tmp/plain/src"
    dguard $f allow read README.md
    dguard $f allow read .env.example
    dguard $f allow read .env "$tmp/own"
    dguard $f refuse read infra/secrets/prod.conf "$tmp/proj"
    dguard $f allow read infra/secrets/prod.conf "$tmp/plain"
    dguard $f allow other .env
    dguard $f allow shell 'git push --force origin main' "$tmp/own"
    dguard $f refuse shell 'git push --force' "$tmp/onmain"
    dguard $f allow shell 'git push --force' "$tmp/onfeat"
    dguard $f refuse shell 'tofu plan' "$tmp/proj"
    dguard $f allow shell 'tofu plan' "$tmp/plain"

    # a harmless command prints nothing and exits 0
    dpayload $f shell 'ls -la' "$tmp" | "$PY" "$GP" $f >"$tmp/out" 2>"$tmp/err"
    ok "$f: a harmless command exits 0 with no output" "[ $? -eq 0 ] && [ ! -s $tmp/out ] && [ ! -s $tmp/err ]"
    # Antigravity's input has no Claude-format command: without its flag nothing is read
    if [ "$f" = --agy ]; then
      dpayload $f shell 'git push -f origin main' "$tmp" | "$PY" "$GP" >"$tmp/out" 2>"$tmp/err"
      ok "$f: without its flag the input is not read as a command" "[ $? -eq 0 ] && [ ! -s $tmp/out ]"
    fi
    # fails open on input it cannot read
    echo 'not json' | "$PY" "$GP" $f >"$tmp/out" 2>"$tmp/err"
    ok "$f: broken stdin allows" "[ $? -eq 0 ] && [ ! -s $tmp/out ]"
    echo '[1,2]' | "$PY" "$GP" $f >"$tmp/out" 2>"$tmp/err"
    ok "$f: a JSON list allows" "[ $? -eq 0 ] && [ ! -s $tmp/out ]"
    echo '{"tool_name":"run_shell_command","toolCall":7,"tool_input":[1]}' | "$PY" "$GP" $f >"$tmp/out" 2>"$tmp/err"
    ok "$f: input of the wrong shape allows" "[ $? -eq 0 ] && [ ! -s $tmp/out ]"
    # an unknown flag is ignored
    dpayload $f shell 'git push -f origin main' "$tmp" | "$PY" "$GP" --nonsense $f >"$tmp/out" 2>"$tmp/err"
    ok "$f: an unknown flag next to it changes nothing" "[ -s $tmp/out ] || [ -s $tmp/err ]"
  done

  # --gemini: exit 2 with the reason on stderr; an ask is exit 0 with decision and systemMessage
  dpayload --gemini shell 'git push -f origin main' "$tmp" | "$PY" "$GP" --gemini >"$tmp/out" 2>"$tmp/err"
  ok "--gemini refusal: exit 2, one stderr line naming the agreement, no stdout" \
    "[ $? -eq 2 ] && grep -q 'agreement/AGENTS.md' $tmp/err && grep -q 'tell the user' $tmp/err && [ \$(wc -l <$tmp/err) -eq 1 ] && [ ! -s $tmp/out ]"
  dpayload --gemini shell 'terraform apply' "$tmp" | "$PY" "$GP" --gemini >"$tmp/out" 2>"$tmp/err"
  ok "--gemini ask: exit 0, exactly decision and systemMessage" \
    "[ $? -eq 0 ] && [ ! -s $tmp/err ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert sorted(d)==[\"decision\",\"systemMessage\"] and d[\"decision\"]==\"ask\" and \"terraform apply\" in d[\"systemMessage\"]' $tmp/out"
  dguard --gemini refuse read .env
  ok "--gemini secret read refusal names rule 1 and says reading" "grep -q 'rule 1 ' $tmp/err && grep -q 'reading the secret file' $tmp/err"
  # dir_path is the folder the command is checked in
  dguard --gemini refuse shell 'git push --force' "$tmp/onfeat" "$tmp/onmain"
  dguard --gemini allow shell 'git push --force' "$tmp/onmain" "$tmp/onfeat"
  dguard --gemini refuse shell 'tofu plan' "$tmp" "$tmp/proj"
  dguard --gemini allow shell 'tofu plan' "$tmp/proj" "$tmp/plain"
  dguard --gemini refuse shell 'cat .env' "$tmp" "$tmp/plain"
  dguard --gemini allow shell 'git push --force' "$tmp" "$tmp/own"
  dguard --gemini refuse shell 'git push --force' "$tmp/onfeat" "$tmp/onmain"
  dguard --gemini refuse shell 'git push --force' "$tmp/rel" sub

  # Antigravity runs the hook from another folder and sends the command's folder as args.Cwd
  dguard --agy refuse shell 'tofu plan' "$tmp" "$tmp/proj"
  dguard --agy allow shell 'tofu plan' "$tmp" "$tmp/plain"
  dguard --agy allow shell 'tofu plan' "$tmp/proj" "$tmp/plain"
  dguard --agy refuse shell 'cat infra/secrets/prod.conf' "$tmp" "$tmp/proj"
  dguard --agy allow shell 'cat infra/secrets/prod.conf' "$tmp" "$tmp/plain"
  dguard --agy refuse shell 'git push --force' "$tmp/onfeat" "$tmp/onmain"
  dguard --agy refuse shell 'git push --force' "$tmp/rel" sub

  # --agy: always exit 0 with JSON on stdout and nothing on stderr
  dpayload --agy shell 'git push -f origin main' "$tmp" | "$PY" "$GP" --agy >"$tmp/out" 2>"$tmp/err"
  ok "--agy refusal: exit 0, exactly decision deny and a reason naming the agreement, no stderr" \
    "[ $? -eq 0 ] && [ ! -s $tmp/err ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert sorted(d)==[\"decision\",\"reason\"] and d[\"decision\"]==\"deny\" and \"agreement/AGENTS.md\" in d[\"reason\"] and \"tell the user\" in d[\"reason\"]' $tmp/out"
  dpayload --agy shell 'terraform apply' "$tmp" | "$PY" "$GP" --agy >"$tmp/out" 2>"$tmp/err"
  ok "--agy ask: exit 0, exactly decision force_ask and a reason" \
    "[ $? -eq 0 ] && [ ! -s $tmp/err ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert sorted(d)==[\"decision\",\"reason\"] and d[\"decision\"]==\"force_ask\" and \"terraform apply\" in d[\"reason\"]' $tmp/out"
  # a file read by view_file with AbsolutePath, and by read_file with AbsolutePath, is checked too
  echo "{\"toolCall\":{\"name\":\"view_file\",\"args\":{\"AbsolutePath\":\"$tmp/plain/.env\"}},\"cwd\":\"$tmp\"}" | "$PY" "$GP" --agy >"$tmp/out" 2>"$tmp/err"
  ok "--agy view_file of a secret is refused" "jshape $tmp/out 'd[\"decision\"]==\"deny\"'"
  echo "{\"toolCall\":{\"name\":\"view_file\",\"args\":{\"AbsolutePath\":\"$tmp/plain/src/a.txt\"}},\"cwd\":\"$tmp\"}" | "$PY" "$GP" --agy >"$tmp/out" 2>"$tmp/err"
  ok "--agy view_file of an ordinary file is allowed" "[ ! -s $tmp/out ]"
  # Claude and Codex keep their formats whatever the other tables hold
  run 'git push -f origin main' "$tmp"
  ok "no flag: still exit 2 and stderr" "[ $RC -eq 2 ] && [ -s $tmp/err ] && [ ! -s $tmp/out ]"
}

suite() {
  # ---- ported from hooks/test-hooks.sh ----
  guard refuse 'git push --force origin main'
  guard refuse 'git push -f origin master'
  guard refuse 'git push origin +develop'
  guard refuse 'git push --force-with-lease origin feat/x:main'
  guard refuse 'git push origin --delete main'
  guard refuse 'git push origin :production'
  guard refuse 'git -C . push -fu origin main'
  guard refuse 'git push --force' "$tmp/onmain"
  guard refuse "cd $tmp/onmain && git push -f"
  guard refuse 'git status
git push -f origin main'
  guard refuse 'bash -c "git push -f origin main"'
  guard refuse 'git commit --no-verify -m "x"'
  guard refuse 'git commit -nm "x"'
  guard refuse 'git commit -an -m "x"'
  guard refuse 'HUSKY=0 git commit -m "x"'
  guard refuse 'git -c core.hooksPath=/dev/null commit -m "x"'
  guard refuse 'git push --no-verify origin feat/x'
  guard refuse 'rm -rf ~'
  guard refuse 'rm -rf "$HOME"/*'
  guard refuse 'sudo rm -fr /'
  guard refuse 'rm -rf .' "$HOME"

  guard allow 'git push -u origin feat/x'
  guard allow 'git push origin main'
  guard allow 'git push --force-with-lease origin feat/x'
  guard allow 'git push --force' "$tmp/onfeat"
  guard allow 'git push -n origin main'
  guard allow 'git commit -m "explain why --no-verify is banned"'
  guard allow 'git commit -mnoop'
  guard allow 'git commit -am "notes"'
  guard allow 'echo "git push --force origin main"'
  guard allow 'HUSKY=0 npm ci'
  guard allow 'rm -rf node_modules dist' "$HOME"
  guard allow 'rm -rf ~/.cache/some-tool'
  guard allow 'rm -f ~/notes.txt'
  guard allow "cat > notes.md <<'EOF'
git push --force origin main
rm -rf ~
EOF"
  guard allow 'git log --oneline | head -5'
  guard allow 'an "unbalanced quote'

  guard allow 'git commit -m "Fix nav" -m "- handle null route"'
  guard allow 'git push --force --tags' "$tmp/onmain"
  # A redirect is not a refspec, and HEAD is the branch you are on.
  guard refuse 'git push -f origin 2>&1' "$tmp/onmain"
  guard refuse 'git push --force-with-lease 2>&1 | tail -5' "$tmp/onmain"
  guard refuse 'git push --force origin HEAD' "$tmp/onmain"
  guard refuse 'git push -f origin main >/dev/null 2>&1'
  guard allow 'git push -f origin 2>&1' "$tmp/onfeat"
  guard allow 'git push --force origin HEAD' "$tmp/onfeat"
  guard allow 'npm test > out.log 2>&1'
  # A local build or a dry run is not a deploy.
  guard allow 'vercel build --prod'
  guard allow 'wrangler deploy --dry-run'
  guard ask 'wrangler deploy'
  guard allow 'kubectl delete pod x --dry-run=client'
  guard allow '(cd pkg && git commit -m "x"); git log -n 3'
  guard allow 'cd /tmp/build 2>/dev/null && rm -rf ./*' "$HOME"
  guard allow 'pushd /tmp/build && rm -rf *' "$HOME"
  guard allow 'cd "$BUILD_DIR" && rm -rf *' "$HOME"
  guard allow 'git push origin main # --force would be wrong'
  guard allow '# never run; git push --force origin main'
  guard allow 'claude plugin marketplace add owner/repo#main'
  guard allow "cat > notes.md <<'END-DOC'
rm -rf ~
END-DOC"
  guard refuse '# publish
git push --force origin main'
  guard refuse 'git push \
  --force origin main'
  guard refuse 'rm -rf /*'
  guard refuse '(git push -f origin main); echo done'
  guard refuse 'cd && rm -rf *' /tmp

  # a command sent as a list of words keeps its word boundaries
  n=$((n + 1))
  if ! echo '{"tool_input":{"command":["git","commit","-m","explain why --no-verify is banned"]},"cwd":"/tmp"}' |
    CLAUDE_PROJECT_DIR= "$PY" "$GP" 2>/dev/null; then
    fail=$((fail + 1)); echo "FAIL guard ($PY): a list command with a flag inside a message should allow"
  fi
  # a project with its own guard is left to it
  guard allow 'git push --force origin main' "$tmp/own"
  # fails open on input it cannot read
  n=$((n + 1))
  if ! echo 'not json' | "$PY" "$GP" 2>/dev/null; then fail=$((fail + 1)); echo "FAIL guard ($PY): bad input should allow"; fi

  # ---- refusal message ----
  run 'git push -f origin main' "$tmp"
  ok "refusal names the agreement and tells the agent to tell the user" \
    "grep -q 'agreement/AGENTS.md' $tmp/err && grep -q 'tell the user' $tmp/err && [ $(wc -l <"$tmp/err") -eq 1 ]"

  # ---- the real rules.json ----
  guard ask 'terraform apply'
  guard ask 'cd infra && tofu destroy'
  guard ask 'vercel --prod'
  guard ask 'vercel deploy --prod'
  guard ask 'npx prisma migrate deploy'
  guard ask 'pnpm exec prisma migrate reset'
  guard ask 'npm publish'
  guard ask 'gh pr merge 12 --squash'
  guard ask 'bash -c "docker push me/app"'
  guard ask 'sudo terraform apply -auto-approve'
  guard ask 'npx -y prisma migrate deploy'
  guard ask 'pnpm publish'
  guard allow 'terraform plan'
  guard allow 'npm publish --dry-run'
  guard allow 'vercel ls'
  guard allow 'vercel inspect abc --logs'
  guard allow 'gh pr view 12'
  guard allow 'echo terraform apply'
  guard allow 'git commit -m "note: never run terraform apply here"'
  guard allow 'prisma generate'
  guard allow 'npx prisma generate'
  guard refuse 'terraform apply && git push -f origin main'

  run 'terraform apply' "$tmp"
  ok "the ask output is one JSON object with permissionDecision ask" \
    "python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); h=d[\"hookSpecificOutput\"]; assert h[\"hookEventName\"]==\"PreToolUse\" and h[\"permissionDecision\"]==\"ask\" and h[\"permissionDecisionReason\"]' $tmp/out"
  EXTRA="--codex"
  guard refuse 'terraform apply'
  ok "--codex ask is a refusal that says to give the user the command" \
    "grep -q 'does not unblock it: give the user the exact command to run in their own terminal' $tmp/err && ! grep -q 'confirm it' $tmp/err && [ ! -s $tmp/out ]"
  guard allow 'terraform plan'
  EXTRA=""

  # ---- a project's .agents/guard.json ----
  local d
  for d in "$tmp/proj" "$tmp/proj/src"; do
    guard refuse 'tofu plan' "$d"
    guard refuse 'cat .env' "$d"
    guard refuse 'grep KEY .env' "$d"
    guard refuse 'git push -f origin next' "$d"
    guard ask 'make deploy' "$d"
    guard allow 'cat scripts/server/ship.sh' "$d"
    guard allow 'cat .env.example' "$d"
    guard allow 'grep -r KEY src' "$d"
    guard allow 'make build' "$d"
    guard allow 'ls infra/secrets' "$d"
  done
  guard refuse './scripts/server/ship.sh' "$tmp/proj"
  guard refuse 'bash scripts/server/ship.sh' "$tmp/proj"
  guard refuse 'cd scripts/server && ./ship.sh' "$tmp/proj"
  guard refuse 'head -n 3 infra/secrets/prod.conf' "$tmp/proj"
  guard refuse 'cat ../.env' "$tmp/proj/src"
  guard refuse 'cd .. && cat infra/secrets/prod.conf' "$tmp/proj/src"
  guard refuse 'cat < .env' "$tmp/proj"
  guard refuse 'grep -e KEY .env' "$tmp/proj"
  guard refuse 'sh -c "tofu plan"' "$tmp/proj"
  guard refuse 'npx tofu plan' "$tmp/proj"
  guard refuse 'make deploy && tofu plan' "$tmp/proj"
  guard allow 'grep .env src/a.txt' "$tmp/proj"
  guard allow 'cat .env.sample' "$tmp/proj"
  guard allow 'echo tofu' "$tmp/proj"
  guard allow 'cat /usr/bin/true' "$tmp/proj"

  # the same commands in a repository without that file
  for d in tofu\ plan ./scripts/server/ship.sh bash\ scripts/server/ship.sh cd\ scripts/server\ \&\&\ ./ship.sh \
    head\ -n\ 3\ infra/secrets/prod.conf git\ push\ -f\ origin\ next make\ deploy \
    cat\ scripts/server/ship.sh cat\ .env.example grep\ -r\ KEY\ src make\ build ls\ infra/secrets; do
    guard allow "$d" "$tmp/plain"
  done
  guard refuse 'git push -f origin main' "$tmp/plain"

  # ---- secrets: the default globs in rules.json, in any repository and outside one ----
  for d in "$tmp" "$tmp/plain" "$tmp/plain/src"; do
    guard refuse 'cat .env' "$d"
    guard refuse 'cat .env.local' "$d"
    guard refuse 'head config/server.key' "$d"
    guard refuse 'grep FOO .env' "$d"
    guard refuse 'cat ~/.ssh/id_ed25519' "$d"
    guard refuse 'cat certs/site.pem' "$d"
    guard refuse 'tail credentials.json' "$d"
    guard allow 'cat .env.example' "$d"
    guard refuse 'cat config/prod.env' "$d"
    guard allow 'cat example.env' "$d"
    guard refuse 'cat .envrc' "$d"
    guard refuse 'cat ~/.aws/credentials' "$d"
    guard allow 'cat credentials.md' "$d"
    guard refuse 'strings app.keystore' "$d"
    guard allow 'strings app.keystore.md' "$d"
    guard refuse 'jq . credentials.json' "$d"
    guard refuse 'yq . credentials.json' "$d"
    guard allow 'jq .env package.json' "$d"
    guard allow 'grep .env README.md' "$d"
    guard allow 'source .env' "$d"
    guard allow '. ./.env' "$d"
    guard allow 'export X="$(cat .env)"' "$d"
    guard allow 'cat ~/.ssh/id_ed25519.pub' "$d"
  done

  # a shell glob is expanded in the command's folder; each match is checked
  mkdir -p "$tmp/globs/sub" "$tmp/globs2" "$tmp/globs3"
  : >"$tmp/globs/.env"; : >"$tmp/globs/id_rsa"; : >"$tmp/globs/a.pem"; : >"$tmp/globs/b.md"; : >"$tmp/globs/sub/c.key"
  : >"$tmp/globs2/.env.example"; : >"$tmp/globs2/b.md"
  : >"$tmp/globs3/x.txt"
  guard refuse 'cat .env*' "$tmp/globs"
  # these four name a secret literally, so they pass without expansion; the next four need it
  guard refuse 'cat *.pem' "$tmp/globs"
  guard refuse 'head -n 2 ./?.pem' "$tmp/globs"
  guard refuse 'cat [a].pem' "$tmp/globs"
  guard refuse 'jq . *.pem' "$tmp/globs"
  guard refuse 'cat *.p[e]m' "$tmp/globs"
  guard refuse 'head -n 2 ./?.p[e]m' "$tmp/globs"
  guard refuse 'cat [a].pe[m]' "$tmp/globs"
  guard refuse 'jq . *.p[e]m' "$tmp/globs"
  guard refuse 'cat sub/*' "$tmp/globs"
  guard refuse 'cat id_r*' "$tmp/globs"
  guard refuse "cat $tmp/globs/.env*" "$tmp"
  guard refuse 'cd globs && cat .env*' "$tmp"
  guard allow 'cat *.md' "$tmp/globs"
  guard allow 'cat .env*' "$tmp/globs2"
  guard allow 'cat *' "$tmp/globs2"
  guard allow 'cat *.txt' "$tmp/globs3"
  guard allow 'cat .env*' "$tmp/globs3"
  guard allow 'grep -r foo *' "$tmp/globs2"
  # a pattern the glob walk cannot use must not stop the rest of the line from being checked
  guard refuse "cat '[z-a]'; git push -f origin main" "$tmp/globs"
  guard refuse "sed 's/[a-z0-9_-.]//g' README.md && cat .env" "$tmp/globs"
  n=$((n + 1))
  python3 -c 'import json; print(json.dumps({"tool_name":"Bash","tool_input":{"command":"cat a\x00b/*; git push -f origin main"},"cwd":"."}))' |
    env CLAUDE_PROJECT_DIR= HOME="$GHOME" "$PY" "$GP" >"$tmp/out" 2>"$tmp/err"
  RC=$?
  if [ "$RC" -ne 2 ]; then fail=$((fail + 1)); echo "FAIL guard ($PY): a NUL byte in a glob word let the line through (rc $RC)"; fi
  # a search pattern after -e or -f is not a file: .* names .env only when it is globbed
  guard allow "grep -e '.*' README.md" "$tmp/globs"
  guard refuse 'grep -e foo .env*' "$tmp/globs"
  guard refuse 'grep -e foo -e bar .env*' "$tmp/globs"
  guard refuse "grep -e .env README.md; cat .env*" "$tmp/globs"
  # -f and --file name a file to read, so a glob there is expanded; only -e and --regexp take a pattern
  guard refuse 'jq -f .en? /dev/null' "$tmp/globs"
  guard refuse 'grep -f .en* README.md' "$tmp/globs"
  guard refuse 'rg --file .en? README.md' "$tmp/globs"
  guard refuse 'grep -e -e .en?' "$tmp/globs"
  guard refuse 'tail -f .env*' "$tmp/globs"
  # a glob with a thousand parts must not raise out of the walk and let the rest of the line through
  deep=$(python3 -c 'print("cat " + "*/" * 1100 + "; git push -f origin main")')
  guard refuse "$deep" "$tmp/globs"
  # the glob time budget: with it spent, a word counts as no match (no refusal, no crash), the rest of the line is checked
  export GUARD_GLOB_SECONDS=0.000001
  guard allow 'cat .en?' "$tmp/globs"
  guard refuse 'cat */*/*/zz*; git push -f origin main' "$tmp/globs"
  ok "a spent glob budget does not crash the guard" "! grep -q Traceback $tmp/err"
  unset GUARD_GLOB_SECONDS
  # a folder with more files than the glob cap: no crash, and a secret among the matches is still refused
  if [ ! -d "$tmp/globs4" ]; then
    mkdir "$tmp/globs4" "$tmp/globs5"
    python3 -c 'import sys
for d, ext in ((sys.argv[1] + "/globs4", "pem"), (sys.argv[1] + "/globs5", "txt")):
    for i in range(1500): open("%s/f%04d.%s" % (d, i, ext), "w").close()' "$tmp"
  fi
  guard refuse 'cat f*' "$tmp/globs4"
  guard allow 'cat f*' "$tmp/globs5"

  run 'cat .env' "$tmp"
  ok "a secret refusal names rule 1 and says printing" "grep -q 'rule 1 ' $tmp/err && grep -q 'printing the secret file' $tmp/err"
  run 'git push -f origin main' "$tmp"
  ok "a branch refusal still says rule 2 or 3" "grep -q 'rule 2 or 3' $tmp/err"

  # ---- the Read tool ----
  read_guard refuse .env "$tmp"
  ok "a Read refusal names rule 1 and says reading" "grep -q 'rule 1 ' $tmp/err && grep -q 'reading the secret file' $tmp/err"
  read_guard refuse "$tmp/plain/.env" "$tmp"
  read_guard refuse ../.env "$tmp/plain/src"
  read_guard refuse ~/.ssh/id_rsa "$tmp"
  read_guard allow README.md "$tmp"
  read_guard allow .env.example "$tmp"
  read_guard allow "$tmp/plain/src/a.txt" "$tmp/plain"
  read_guard allow .env "$tmp/own"
  read_guard refuse infra/secrets/prod.conf "$tmp/proj"
  read_guard allow infra/secrets/prod.conf "$tmp/plain"
  # a tool that is neither Bash nor Read is left alone
  n=$((n + 1))
  if ! echo '{"tool_name":"Edit","tool_input":{"file_path":".env"},"cwd":"/tmp"}' | CLAUDE_PROJECT_DIR= "$PY" "$GP" 2>/dev/null; then
    fail=$((fail + 1)); echo "FAIL guard ($PY): Edit of a secret file is not checked"
  fi

  # a malformed file or rule is ignored; the built-ins stay
  guard allow 'tofu plan' "$tmp/bad"
  guard refuse 'git push -f origin main' "$tmp/bad"
  guard refuse 'tofu plan' "$tmp/partial"
  guard refuse 'cat .env' "$tmp/partial"
  guard allow 'git push -f origin next' "$tmp/partial"
  guard allow 'ls' "$tmp/partial"
  run 'tofu plan' "$tmp/partial"
  ok "the why of a rule is in the message" "grep -q 'state is shared' $tmp/err"

  # lookup: stops at the .git folder, and ~/.agents is not a project
  guard refuse 'tofu plan' "$tmp/up"
  guard allow 'tofu plan' "$tmp/up/repo"
  GHOME="$tmp/home"
  guard allow 'tofu plan' "$tmp/home"
  guard allow 'tofu plan' "$tmp/home/work"
  GHOME="$HOME"

  # a broken rules.json does not disable the built-ins
  GP="$tmp/broken/guard.py"
  guard refuse 'git push -f origin main'
  guard refuse 'git commit --no-verify -m x'
  guard refuse 'rm -rf ~'
  guard allow 'terraform apply'
  GP="$tmp/broken2/guard.py"
  guard refuse 'git push -f origin main'
  guard allow 'terraform apply'
  GP="$here/guard.py"
}

suite
dialect_suite
alt=/usr/bin/python3
if [ -x "$alt" ] && [ "$(command -v python3)" != "$alt" ] && "$alt" -c 'import sys' 2>/dev/null; then
  echo "also running under $alt ($($alt -c 'import sys; print(sys.version.split()[0])'))"
  PY=$alt
  suite
  dialect_suite
fi

echo "$((n - fail)) of $n guard cases passed"
[ "$fail" -eq 0 ]
