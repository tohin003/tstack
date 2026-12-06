# pstack model configuration. One line per role. Delete a line to fall back to the skill default.
# `inherit-parent` or `auto` as a value: the role runs on the parent session's model (omit `model` on the Agent call and spawn `general-purpose`, because `pstack:poteto-agent` names a model of its own). Alias entries in a panel list still count toward its fan-out.
# Kept by tstack. Edit ~/.agents/modules/pstack/models.pinned.md; each profile's rules/pstack-models.md is a link to it. The tiers are the working agreement's: sonnet medium for well-specified building and for running checks, opus high for risk, judgment and review.
# defaults: 3
# budget: medium (high)
feature, refactoring: sonnet medium
bug-fix: opus high
perf-issue: opus high
hillclimb: opus high
judgment and prose: opus high
arena runners: opus high, fable high, sonnet high, haiku high
arena cross-judge pool: opus high, fable high, sonnet high, haiku high
swarm workers: sonnet medium
interrogate reviewers: opus high, fable high, sonnet high, haiku high
