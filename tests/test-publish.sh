#!/usr/bin/env bash
# tests/test-publish.sh: self-test for ~/.agents/publish. Builds throwaway repositories under
# mktemp -d (a source repo with a copy of publish, plus two bare repos as origin and public); the
# real ~/.agents is never touched. Bash 3.2 compatible.
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export HOME=$WORK/home GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
mkdir -p "$HOME"
REALGIT=$(command -v git)
PASS=0
TOTAL=0
N=0

L0='- 2026-01-01 [old] only in history: the first lesson of all'
L1='- 2026-01-02 [git] plain lesson about forgetting to pull before pushing'
L2='- 2026-01-03 [sh] "quoted" a.*b [x] $HOME \d+ (café) ünïcode 日本語 rule'

t() { # t <description> <function>: one case, run in a fresh fixture; passes when the function succeeds
  local desc=$1
  TOTAL=$((TOTAL + 1))
  fresh
  if "$2" >"$C/case.log" 2>&1; then PASS=$((PASS + 1)); else echo "FAIL: $desc"; sed 's/^/    /' "$C/case.log"; fi
}
g() { git -C "$R" "$@"; }
fresh() {
  N=$((N + 1))
  C=$WORK/c$N R=$WORK/c$N/repo O=$WORK/c$N/origin.git P=$WORK/c$N/public.git
  mkdir -p "$R/modules/lessons" "$R/bin"
  git init -q --bare -b main "$O"
  git init -q --bare -b main "$P"
  git init -q -b main "$R"
  printf '# Lessons\n\n## Inbox\n\n%s\n' "$L0" >"$R/modules/lessons/LESSONS.md"
  printf '# Lessons\n\n## Inbox\n\n- (none yet, one line per lesson)\n' >"$R/modules/lessons/LESSONS.template.md"
  printf 'readme\n- short one\n' >"$R/README.md"
  printf '#!/bin/sh\necho hi\n' >"$R/bin/run.sh"
  chmod +x "$R/bin/run.sh"
  ln -s bin/run.sh "$R/link"
  cp "$SRC/publish" "$R/publish" 2>/dev/null
  g add -A && g commit -q -m one
  printf '%s\n%s\n%s\n' "$(cat "$R/modules/lessons/LESSONS.md")" "$L1" "$L2" >"$R/modules/lessons/LESSONS.md"
  g commit -q -am two
  g remote add origin "$O"
  g remote add public "$P"
}
run() { OUT=$(cd "$R" && ./publish "$@" 2>&1); RC=$?; }
pubtip() { git -C "$P" rev-parse -q --verify refs/heads/main; }
nopush() { ! pubtip; }
objs_have() { git -C "$P" cat-file --batch-all-objects --batch | grep -aqF -- "$1"; }
newcommit() { printf '%s\n' "$1" >"$R/$1.txt" && g add -A && g commit -q -m "add $1"; }
refused() { [ "$RC" = 1 ] && nopush; }

c_a() { run m1 && [ "$RC" = 0 ] && pubtip >/dev/null && ! objs_have "${L0#- }" && ! objs_have "${L1#- }" && ! objs_have "${L2#- }"; }
c_b() {
  run m1 && [ "$RC" = 0 ] || return 1
  [ "$(git -C "$P" rev-parse main:modules/lessons/LESSONS.md)" = "$(g rev-parse HEAD:modules/lessons/LESSONS.template.md)" ] || return 1
  [ "$(git -C "$P" ls-tree -r main | grep -v '[[:space:]]modules/lessons/LESSONS.md$')" = "$(g ls-tree -r HEAD | grep -v '[[:space:]]modules/lessons/LESSONS.md$')" ] &&
    git -C "$P" ls-tree -r main | grep -q '^100755 .*[[:space:]]bin/run.sh$' && git -C "$P" ls-tree -r main | grep -q '^120000 .*[[:space:]]link$'
}
c_c() {
  run m1 && [ "$RC" = 0 ] || return 1
  first=$(pubtip) && newcommit more && run m2 && [ "$RC" = 0 ] || return 1
  [ "$(git -C "$P" rev-list --count main)" = 2 ] && [ "$(git -C "$P" rev-parse main^)" = "$first" ] &&
    ! git -C "$P" rev-parse -q --verify main^2 && [ "$(git -C "$P" log -1 --format=%s main)" = m2 ]
}
c_d() {
  run m1 && tip=$(pubtip) && run m2 && [ "$RC" = 0 ] && echo "$OUT" | grep -q 'Nothing to publish' && [ "$(pubtip)" = "$tip" ]
}
c_e() { printf 'copy: %s\n' "${L1#- }" >"$R/notes.md" && g add -A && g commit -q -m n && run m1 && refused; }
c_f1() { mkdir -p "$R/memory" && echo x >"$R/memory/x.md" && g add -A && g commit -q -m n && run m1 && refused; }
c_f2() { echo SECRET=1 >"$R/.env" && g add -A && g commit -q -m n && run m1 && refused; }
c_f3() { mkdir -p "$R/a" && echo X=1 >"$R/a/.env.local" && g add -A && g commit -q -m n && run m1 && refused; }
c_f4() { echo X= >"$R/.env.example" && g add -A && g commit -q -m n && run m1 && [ "$RC" = 0 ] && pubtip >/dev/null; }
c_f5() { mkdir -p "$R/skills" && echo x >"$R/skills/s.md" && g add -A && g commit -q -m n && run m1 && refused; }
c_g1() { g rm -q modules/lessons/LESSONS.template.md && g commit -q -m n && run m1 && refused; }
c_g2() { g remote remove public && run m1 && [ "$RC" = 1 ]; }
c_g3() { g remote set-url public "$O" && run m1 && refused; }
c_h() {
  echo changed >>"$R/README.md" && echo new >"$R/untracked.txt"
  run m1 && [ "$RC" = 0 ] && echo "$OUT" | grep -qi 'uncommitted' &&
    [ "$(git -C "$P" rev-parse main:README.md)" = "$(g rev-parse HEAD:README.md)" ] && ! git -C "$P" cat-file -e main:untracked.txt
}
c_i() {
  run m1 && [ "$RC" = 0 ] && newcommit more || return 1
  mkdir "$C/shim"
  cat >"$C/shim/git" <<SHIM
#!/bin/sh
if [ "\$1" = fetch ]; then
  "$REALGIT" "\$@" || exit \$?
  if [ ! -e "$C/marker" ]; then
    touch "$C/marker"
    "$REALGIT" clone -q "$P" "$C/other" && cd "$C/other" && echo o >o.txt && "$REALGIT" add o.txt &&
      "$REALGIT" commit -q -m other && "$REALGIT" push -q origin HEAD:main
  fi
  exit 0
fi
exec "$REALGIT" "\$@"
SHIM
  chmod +x "$C/shim/git"
  OUT=$(cd "$R" && PATH="$C/shim:$PATH" ./publish m2 2>&1); RC=$?
  [ "$RC" = 1 ] && [ -e "$C/marker" ] && [ "$(git -C "$P" log -1 --format=%s main)" = other ] && [ "$(git -C "$P" rev-list --count main)" = 2 ]
}
c_j() { run m1 && [ "$RC" = 0 ] && [ "$(git -C "$P" rev-list --count main)" = 1 ] && [ -z "$(git -C "$P" rev-list --max-parents=0 main | grep -v "$(pubtip)")" ]; }
snap() {
  g rev-parse HEAD
  g for-each-ref
  g ls-files -s
  g remote -v
  cksum <"$R/.git/index"
  cksum <"$R/.git/config"
  (cd "$R" && find . -path ./.git -prune -o \( -type f -o -type l \) -print | LC_ALL=C sort | while IFS= read -r f; do
    if [ -L "$f" ]; then echo "L $f $(readlink "$f")"; else echo "F $f $(cksum <"$f")"; fi
  done)
}
c_k() {
  echo changed >>"$R/README.md" && echo new >"$R/untracked.txt"
  snap >"$C/before"
  run m1 && [ "$RC" = 0 ] && run --dry-run m2 && snap >"$C/after" && { cmp -s "$C/before" "$C/after" || { diff "$C/before" "$C/after"; false; }; }
}
c_l() {
  run m1 && tip=$(pubtip) && newcommit more && run --dry-run m2 && [ "$RC" = 0 ] && [ "$(pubtip)" = "$tip" ] && echo "$OUT" | grep -q 'more.txt'
}
c_l2() { run --dry-run m1 && [ "$RC" = 0 ] && nopush; }
c_m() { printf 'see %s here\n' "${L2#- }" >"$R/other.md" && g add -A && g commit -q -m n && run m1 && refused; }

t "a. no lesson string in any public object" c_a
t "b. LESSONS.md is the template; the rest equals HEAD (modes, symlinks)" c_b
t "c. one new commit with the old tip as only parent" c_c
t "d. second run publishes nothing" c_d
t "e. lesson copied into another file is refused" c_e
t "f1. memory/ is refused" c_f1
t "f2. .env is refused" c_f2
t "f3. nested .env.local is refused" c_f3
t "f4. .env.example is fine" c_f4
t "f5. skills/ is refused" c_f5
t "g1. missing template is refused" c_g1
t "g2. missing public remote is refused" c_g2
t "g3. public equal to origin is refused" c_g3
t "h. uncommitted change not published, mentioned" c_h
t "i. non-fast-forward push is not forced" c_i
t "j. empty public repository works" c_j
t "k. real repository state unchanged" c_k
t "l. dry-run pushes nothing and shows the diff" c_l
t "l2. dry-run into an empty public pushes nothing" c_l2
t "m. lesson with regex, quotes and non-ASCII text is found" c_m

echo "$PASS of $TOTAL publish cases passed"
[ "$PASS" = "$TOTAL" ]
