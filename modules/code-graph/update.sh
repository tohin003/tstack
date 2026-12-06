#!/bin/sh
# modules/code-graph/update.sh: after an edit, lets code-review-graph refresh the project's graph.
# PostToolUse hook for Claude Code. Does nothing when the tool is not installed or the project has
# no graph, and always exits 0.
command -v code-review-graph >/dev/null 2>&1 && code-review-graph hook-update
cat >/dev/null 2>&1
exit 0
