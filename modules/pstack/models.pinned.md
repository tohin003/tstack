# pstack model configuration

Per-role model overrides for pstack skills, shared by every Claude Code account on this machine (each profile's `pstack-models.md` is a link to this file). The tiers match the roles in `~/.agents/modules/agreement/AGENTS.md`: Sonnet at medium for well-specified building and for running checks, Opus at high for risky building, judgment and review. Each pstack SKILL.md names its defaults in a Models section; the values here override those defaults. Delete a line to fall back to the skill default. A value of `inherit-parent` or `auto` runs that role on the parent session's model. A model may carry a reasoning effort, as in `opus @xhigh` (levels: low, medium, high, xhigh, max). `default effort` sets the level for a value without one. `session hook: off` stops the pstack routing hook from injecting the poteto-mode mandate; any other value, or no line, leaves it on.

feature, refactoring: sonnet @medium
bug-fix: opus @high
perf-issue: opus @high
hillclimb: opus @high
judgment and prose: opus @high
strongest judgment: fable
arena runners: opus, fable, sonnet, haiku
arena cross-judge pool: opus, fable, sonnet, haiku
swarm workers: sonnet @medium
interrogate reviewers: opus, fable, sonnet, haiku
thermos reviewers: opus @high
no-comments reviewer: opus @high

default effort: high
session hook: on
