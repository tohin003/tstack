#!/bin/sh
# modules/roles/test.sh: claude-inherit/ must be what `prepare` writes from claude-pinned/.
cd "$(dirname "$0")" || exit 1
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
sh ./prepare "$tmp" || exit 1
bad=0
n=0
for f in "$tmp"/*.md; do
  b=$(basename "$f")
  n=$((n + 1))
  if [ ! -f "claude-inherit/$b" ]; then echo "roles: claude-inherit/$b is missing"; bad=1
  elif ! cmp -s "$f" "claude-inherit/$b"; then echo "roles: claude-inherit/$b differs from claude-pinned/$b"; bad=1; fi
done
for f in claude-inherit/*.md; do
  [ -f "$tmp/$(basename "$f")" ] || { echo "roles: $f has no claude-pinned role"; bad=1; }
done
[ "$bad" -eq 0 ] || { echo "roles: run ~/.agents/setup apply"; exit 1; }
echo "roles: $n single-model copies match"
