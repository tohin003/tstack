# pstack model configuration. One line per role. Delete a line to fall back to the skill default.
# `inherit-parent` or `auto` as a value: the role runs on the parent session's model (omit `model` on the Agent call and spawn `general-purpose`, because `pstack:poteto-agent` names a model of its own). Alias entries in a panel list still count toward its fan-out.
# Kept by tstack. Edit ~/.agents/modules/pstack/models.pinned.md; each profile's rules/pstack-models.md is a link to it. The models are the worker sheet's: sonnet for well-specified building and for running checks, opus for risk, judgment and review. Raise bug-fix to opus when nobody knows the cause.
# The effort on a line is where that role starts. Move it to fit the slice by the effort table in the worker sheet ("Advisor and workers"), which also says when `max` is allowed.
# The panels (arena, interrogate) run the same work once per entry, so a third or fourth entry is paid in full. Add `fable high` for a decision that is expensive to undo.
# defaults: 3
# budget: medium (high)
feature, refactoring: sonnet medium
bug-fix: sonnet high
perf-issue: opus high
hillclimb: opus high
judgment and prose: opus high
arena runners: opus high, sonnet high
arena cross-judge pool: opus high
swarm workers: sonnet medium
interrogate reviewers: opus high, sonnet high
