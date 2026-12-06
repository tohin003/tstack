#!/usr/bin/env bash
# ~/.agents/modules/guard/test.sh: self-test for guard.py (bash 3.2 compatible).
#
# Feeds guard.py the JSON a tool would send and compares the verdict: allow (exit 0, no output),
# ask (exit 0, JSON on stdout) or refuse (exit 2). Every forbidden command line is data inside this
# file; nothing is ever run. Touches nothing outside a temporary folder. Runs the whole suite under
# python3 and, when it exists and differs, /usr/bin/python3. Exit 0 when every case passes.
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
  : >"$1/scripts/server/ship.sh"; : >"$1/infra/secrets/prod.env"; : >"$1/.env"; : >"$1/.env.example"; : >"$1/src/a.txt"
  if [ $# -gt 1 ]; then printf '%s\n' "$2" >"$1/.agents/guard.json"; fi
}

git init -q -b main "$tmp/onmain"
git init -q -b feat/x "$tmp/onfeat"
mkrepo "$tmp/proj" '{"refuse":[{"cmd":"tofu"},{"run":"scripts/server/*"}],"ask":[{"cmd":"make","args":["deploy"]}],"secrets":[".env","infra/secrets/*.env"],"shared_branches":["next"]}'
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
  ok "--codex ask is a refusal that says to ask the user" "grep -q 'ask the user' $tmp/err && [ ! -s $tmp/out ]"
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
  guard refuse 'head -n 3 infra/secrets/prod.env' "$tmp/proj"
  guard refuse 'cat ../.env' "$tmp/proj/src"
  guard refuse 'cd .. && cat infra/secrets/prod.env' "$tmp/proj/src"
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
    head\ -n\ 3\ infra/secrets/prod.env git\ push\ -f\ origin\ next make\ deploy \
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
    guard allow 'grep .env README.md' "$d"
    guard allow 'source .env' "$d"
    guard allow '. ./.env' "$d"
    guard allow 'export X="$(cat .env)"' "$d"
    guard allow 'cat ~/.ssh/id_ed25519.pub' "$d"
  done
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
  read_guard refuse infra/secrets/prod.env "$tmp/proj"
  read_guard allow infra/secrets/prod.env "$tmp/plain"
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
alt=/usr/bin/python3
if [ -x "$alt" ] && [ "$(command -v python3)" != "$alt" ] && "$alt" -c 'import sys' 2>/dev/null; then
  echo "also running under $alt ($($alt -c 'import sys; print(sys.version.split()[0])'))"
  PY=$alt
  suite
fi

echo "$((n - fail)) of $n guard cases passed"
[ "$fail" -eq 0 ]
