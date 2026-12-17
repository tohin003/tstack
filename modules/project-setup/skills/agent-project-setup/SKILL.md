---
name: agent-project-setup
disable-model-invocation: true
description: Give a project its own agent layer on top of the shared setup - its rules, a guide per area, its checks and its guard rules. Use when the user asks to set up a project for agents. Offer it, and wait for a yes, when a project is worked on often and has no AGENTS.md, or when the same project-specific correction has come up twice.
---

# Project setup

The shared setup in `~/.agents/` holds only what is true in every project. A project that is worked on often needs what is true only there: the commands that must never run, the files that are generated, where tests live, what "done" means. This skill writes that layer. The table and steps below are the whole pattern: no other project needs to be read first.

Everything you write must come from the code and from the user, never from a guess. A rule you cannot point to a reason for does not go in.

## What to produce

| File | What it holds | Size |
|---|---|---|
| `AGENTS.md` at the root | What the project is, the areas and which guide to read for each, the rules that are never broken here, the commands, the git conventions | under 200 lines |
| `CLAUDE.md` at the root | One line, `@AGENTS.md`, plus anything only Claude Code needs | a few lines |
| `docs/agents/<area>.md` | One guide per area: map, rules, recipes, how to verify, traps | about 100 lines each |
| `.claude/rules/<area>.md` | A symlink to each guide, with `paths:` frontmatter in the guide so it loads when a matching file is touched | links |
| `.agents/checks` | The project's checks, one shell command per line, fastest first | a few lines |
| `.agents/guard.json` | Commands that must never run here, commands the user must confirm, secret files | a few lines |
| `docs/agents/LESSONS.md` | The project's own lessons log: `## Inbox` and `## Promoted` | starts empty |

Do not copy the shared agreement's steps, roles or general rules into the project. They are already loaded. The project files hold only what differs or what is specific.

## Steps

1. **Read before you write.** The README, the package and build files, the CI config, the folder layout, the last thirty commit subjects. Use the code-review-graph tools when the project has a graph (`get_architecture_overview_tool`, `list_communities_tool`).
2. **Find the areas.** Three to six parts that change for different reasons (api, web, database, infrastructure, content). Each gets one guide.
3. **Find the checks.** Run `~/.agents/modules/verify/verify --list` to see what is detected. Run each command once and time it. Write the ones that work to `.agents/checks`. If a check fails before you changed anything, tell the user; do not hide it and do not fix it unasked.
4. **Find what must never run.** Deploy and release scripts, infrastructure tools, destructive make targets, production database commands, files that hold secrets. Ask the user to confirm the list. Write it to `.agents/guard.json`:

   ```json
   {
     "refuse": [{"run": "scripts/server/*", "why": "these act on production"}, {"cmd": "tofu"}],
     "ask": [{"cmd": "make", "args": ["deploy"]}],
     "secrets": ["infra/secrets/*.env"],
     "shared_branches": ["develop"]
   }
   ```

   `.env` files, key files and the common shared branches are covered everywhere already (`~/.agents/modules/guard/rules.json`); list only what this project adds.

   Then prove each rule with the guard itself: pass a matching command as JSON to `~/.agents/modules/guard/guard.py` and read the exit code, as `~/.agents/modules/guard/test.sh` does.
5. **Write the rules.** Only those a new agent would break: generated files that must not be edited by hand, migrations that only add, interfaces every route must go through, text rules for what users read. Number them. Each one names the reason in a few words.
6. **Write the guides.** For each area: where things are, the rules that apply there, a recipe for the two or three most common changes, how to verify, and the traps you found while reading.
7. **Ask what you could not learn from the code.** Branch names, who merges, whether commits carry AI attribution, what must never be touched. Put the answers in `AGENTS.md`.
8. **Check.** Every path the files name exists. `~/.agents/modules/verify/verify` runs the checks you listed. The guard refuses what you listed.
9. **Report** the files written, the checks and their timings, the guard rules and how each was proven, and what you left out because you could not confirm it.

## Rules for this skill

- This skill writes files into the project. Run it only when the user asked for it or said yes to your offer.
- The files stay in the working tree for the user to read. Never commit them unless asked.
- Never read a secret file to learn what it holds. Its name is enough for the guard.
- A project that already has its own `scripts/agent/` guard, stop gate or verify script keeps them; the shared ones step aside. Add to what is there instead of replacing it.
- A guide that disagrees with the code is a bug. When you find one later, fix the guide in the same change.
