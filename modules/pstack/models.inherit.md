# pstack model configuration. One line per role. Delete a line to fall back to the skill default.
# `inherit-parent` or `auto` as a value: the role runs on the parent session's model (omit `model` on the Agent call and spawn `general-purpose`, because `pstack:poteto-agent` names a model of its own). Alias entries in a panel list still count toward its fan-out.
# Kept by tstack. Edit ~/.agents/modules/pstack/models.inherit.md; this profile's rules/pstack-models.md is a link to it. This account may use one model only, so every role runs on the session's model.
# Choose each worker's effort by the effort table in the worker sheet ("Advisor and workers").
# defaults: 3
# budget: medium (high)
feature, refactoring: inherit-parent
bug-fix: inherit-parent
perf-issue: inherit-parent
hillclimb: inherit-parent
judgment and prose: inherit-parent
arena runners: inherit-parent, inherit-parent
arena cross-judge pool: inherit-parent
swarm workers: inherit-parent
interrogate reviewers: inherit-parent, inherit-parent
