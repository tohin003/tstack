---
name: agent-retro
description: Turn what went wrong or was repeated into a lasting rule, in the narrowest place that would have prevented it. Use at the end of a substantial session, after the same correction twice, when the session start says five or more lessons wait in ~/.agents/modules/lessons/LESSONS.md, or when asked. For a project with its own retro skill, use that one for the project's lessons.
---

# Agent retro

This is how the shared setup in `~/.agents/` gets better. Lessons that stay in a chat are lost; the files there are the only memory every account and tool shares.

## When to run it

- At the end of a substantial session.
- When the user has corrected the same kind of thing twice.
- When the session-start line says five or more lessons are waiting.
- When the user asks.

## Steps

1. **Collect candidates.** From this session: user corrections, checks that failed for a reason a rule would have prevented, reviewer findings, manual steps you repeated. From the file: the Inbox in `~/.agents/modules/lessons/LESSONS.md`.
2. **Sort by scope.** A lesson about one project goes to that project (its own lessons file, guide or checks), not here. Keep only what holds in any project.
3. **Drop** anything that is a one-off, is already covered by a rule, or cannot be checked.
4. **Place** each remaining lesson in the narrowest place that would have prevented it, in this order:
   1. a deterministic check: a rule in `~/.agents/modules/guard/rules.json`, or a row in the checks table of `~/.agents/modules/verify/verify`;
   2. a skill in a module's `skills/` folder (a new one needs a `links` entry in that module's `module.json`, then `~/.agents/setup apply`);
   3. a role in `~/.agents/modules/roles/claude-pinned/` and its twin in `~/.agents/modules/roles/codex/` (then `~/.agents/setup apply`, which rebuilds the single-model copy);
   4. a tool's own file, when the lesson holds in one tool only or names a model: `~/.agents/modules/agreement/CLAUDE.md`, the worker sheets in `~/.agents/modules/advisor/`, the model sheets in `~/.agents/modules/pstack/`;
   5. `~/.agents/modules/agreement/AGENTS.md`, as the last resort. It names no model and no rule that holds in one tool only.
   Where pstack is installed, `pstack:correct` is the tool for making a repeated mistake impossible inside one repository.
5. **Limit the change.** At most three changes per retro. Edit an existing rule before you add a new one. For every line you add to `AGENTS.md`, find a line to remove: it is loaded into every session and stays within 120 lines.
6. **Prune.** Delete any rule or lesson that a check now enforces or that is no longer true. Check before you delete; do not go by memory.
7. **Move the handled lines.** Each handled Inbox line moves to the Promoted section as one line: `date · lesson → where it went`. Keep only the latest 20 lines there. A dropped lesson goes there too, with `dropped` and the reason.
8. **Check.** Run `~/.agents/setup check`. Fix what it reports.
9. **Report** the changes as a short list, with the reason for each.

## Rules for the retro itself

- These files change every later session of every account. Show the user the diff before you finish.
- Zero changes is a valid result. Say so, and still move or drop the handled lines.
- A new guard rule needs a case in `~/.agents/modules/guard/test.sh`.
- Never raise the size limit to make room. Make room instead.
- Write lessons as one line: date · area · what happened → the rule.
