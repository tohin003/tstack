#!/bin/sh
# modules/agreement/test.sh: keeps the instruction files honest. Run by `~/.agents/setup check`.
#
# AGENTS.md is loaded into every session, so it has a size limit, and every path under ~/.agents
# that AGENTS.md or CLAUDE.md names must exist (a path with <...> in it is a pattern, not a file).
# Exit 0 when both hold.

cd "$(dirname "$0")" || exit 1
fail=0

lines=$(wc -l <AGENTS.md | tr -d ' ')
if [ "$lines" -gt 120 ]; then
  echo "AGENTS.md is $lines lines; the limit is 120. Remove a line for each line added."
  fail=1
fi

for path in $(grep -oh '~/\.agents/[A-Za-z0-9_./-]*' AGENTS.md CLAUDE.md | sed 's/[.,;:]*$//' | sort -u); do
  if [ ! -e "$HOME/${path#\~/}" ]; then
    echo "names $path, which does not exist"
    fail=1
  fi
done

[ "$fail" -eq 0 ] && echo "agreement: $lines lines, every named path exists"
exit "$fail"
