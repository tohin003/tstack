# pstack model configuration

Per-role model overrides for pstack skills, for a Claude Code account that may use one model only (the API account). Every role runs on the parent session's model. A value of `inherit-parent` or `auto` runs that role on the parent session's model; an alias entry in a panel list still counts toward that panel's fan-out. `default effort` sets the level for a value without one; `session` keeps the parent session's effort. `session hook: off` stops the pstack routing hook from injecting the poteto-mode mandate; any other value, or no line, leaves it on.

feature, refactoring: inherit-parent
bug-fix: inherit-parent
perf-issue: inherit-parent
hillclimb: inherit-parent
judgment and prose: inherit-parent
strongest judgment: inherit-parent
arena runners: inherit-parent, inherit-parent
arena cross-judge pool: inherit-parent
swarm workers: inherit-parent
interrogate reviewers: inherit-parent, inherit-parent
thermos reviewers: inherit-parent
no-comments reviewer: inherit-parent

default effort: session
session hook: on
