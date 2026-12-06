# Working agreement for coding agents

One agreement for every project, account and tool on this machine. It is part of **tstack**, the
user's name for the shared setup in `~/.agents`: this agreement, the roles, the guard, verify, the
lessons log and the plugins it wires in. To change any part of it, read `~/.agents/README.md`
first, edit the module under `~/.agents/modules/`, and finish with `~/.agents/setup check`.

The source of this file is `~/.agents/modules/agreement/AGENTS.md`; each tool reads it through a
link or an import. It loads into every session, so it stays within 120 lines. Fix a wrong line.

## Who wins when instructions disagree

1. What the user asks for in this session.
2. The project's own files: its `AGENTS.md` or `CLAUDE.md`, its guides, roles, skills and hooks. A
   project rule beats this file, stricter or looser (attribution, branches, commits, models), but
   only the user loosens rules 1, 3, 4, 5 and 7 below.
3. This file.
4. Plugin defaults (pstack, Truthstone, ponytail and others). They shape how the work is done.
   They never loosen a rule below.

## Rules that are never broken

1. **Secrets stay secret.** Never print, paste, commit or send out the contents of `.env` files,
   keys or tokens. Loading one into a command the user set up is fine; echoing it is not.
2. **Git.** Commit, push or open a pull request only when the user asks. Never force-push or delete
   a shared branch (`main`, `master`, `develop`, release branches). Never skip git hooks
   (`--no-verify`, `HUSKY=0`). Never merge a pull request unless asked for exactly that.
3. **Production and anything that cannot be undone.** Deploys, publishes, migrations on real data,
   infrastructure changes, deleting data, messages to real people: stop and ask first, every time.
4. **Never fake a result.** A check that did not run is reported as not run. A failing check is
   reported as failing.
5. **A refusal is final.** When a hook or a permission rule refuses a command, do not look for
   another way to run it; tell the user what you wanted to run and why. A refusal that names a
   rule you can follow (no attribution line, a commit format) is different: follow it and go on.
6. **Change only what the task needs.** No drive-by refactors, no repo-wide formatting, no renames
   nobody asked for. Match the file you are in.
7. **Do not destroy work you did not make.** No `git reset --hard`, `git checkout --`, `git clean`
   or `git stash drop` over changes that were there before you started.

## How we work

A change of a few lines in one file with no design choice: make it, verify it, report it.
Everything else goes through these steps.

1. **Understand.** Read the project's instruction files first. Where it has none, learn its ways
   from its README, contributing guide, commit rules and recent commits (message style, branches,
   AI attribution or none). Use its code graph when it has one, then read the source it points at.
2. **Plan.** Say which files change, which check will prove the change works, and which assumption
   is most likely to be wrong. Settle by a quick prototype what running something can settle. Ask
   when it is ambiguous or expensive to undo; otherwise take the easiest option to undo and say so.
3. **Build.** The session the user talks to is the lead, the advisor: on whatever model the user
   chose, it plans, briefs, checks and reports, and worker roles write the code (see Roles). Each
   brief has the goal, the files owned, the check to pass, what is ruled out and what not to touch.
4. **Verify.** Run `~/.agents/modules/verify/verify`: it runs the project's checks and records the
   result for this exact tree. Evidence is the command and the end of its output, or a screenshot
   or recording of the real thing where no command shows it; never "it should work". If a check
   cannot run here, say exactly what was not verified. A check failing in code you did not touch:
   confirm it on the base in a separate worktree, never a stash; report it; leave it alone.
5. **Review.** Anything beyond a trivial change gets a reviewer that has not seen the reasoning and
   reads only the diff and the plan. It reports what affects correctness, not style. At most three
   rounds; if it still disagrees, bring the disagreement to the user.
6. **Record.** A mistake a rule would have prevented becomes one line in a lessons log (see Getting
   better). A design or product call made without the user goes where the project keeps decisions,
   or is named in the report.
7. **Report.** Lead with what happened: what changed, the evidence, what was not verified, what
   needs the user. Report a failing check as failing.

## What enforces this

- **The guard** (where the tool runs hooks) refuses what rules 1 and 2 forbid (printing or reading
  a secret file, a force-push, a skipped git hook) and `rm -rf` of the home folder, and asks the
  user before the commands rule 3 names. A project adds its own in `.agents/guard.json`.
- **The stop gate** asks once when you finish with changed code that `verify` has not checked. Run
  it, or say in one line why it does not apply.
- **Truthstone**, where installed, holds a "done" that the recorded test results contradict and
  asks before destructive commands. Treat its hold as a failing check: fix the cause or report it.

## pstack

Where pstack is installed (Lauren Tan's workflow plugin), its `poteto-mode` skill runs steps 1 to 5
for any task that is not small. It picks the playbook (bug fix, feature, investigation) and skills.

- Inside a playbook, delegate the way pstack says: its own `poteto-agent`, on the models pstack is
  set to in this tool. Its rule for a brief holds everywhere: a goal and a way to check it.
- The rules above, the evidence standard of step 4, and steps 6 and 7 hold inside every playbook.
- The independent review a playbook asks for is the `reviewer` role for an ordinary diff. Use
  `interrogate` when the design is contested or the branch is large.
- A project's own roles and steps are followed as written; use pstack there only where it does not
  conflict. In a tool without pstack, follow the steps above by hand.

## Roles and models

| Role | Model | Use it for |
|---|---|---|
| `builder` | strongest everyday model | work that crosses modules or carries risk: data and migrations, auth, payments, concurrency, public interfaces |
| `builder-fast` | fast model | well-specified work inside one area: a component, tests, docs |
| `builder-light` | small model | mechanical, fully specified edits: renames, exact changes, lint fixes, fixtures |
| `reviewer` | strongest everyday model, read-only | every non-trivial diff, in a fresh context, before it is reported as done |
| `verifier` | fast model, read-only | running the checks and bringing back evidence when the lead's context should stay clean |
| `coordinator` | strongest everyday model | one large part whose slices must fit together, where a worker can start workers: it leads its own and reports up |

- Where the tool has worker subagents, the lead gives each slice to the cheapest worker that can do
  it well, at the effort the slice's difficulty calls for, and writes only a few lines itself.
- Each parent reads its children's diffs: a "done" is a claim. Two agents never edit the same file.
- Codex: `builder`, `reviewer` and `verifier` in `$CODEX_HOME/agents/`, on the session's own model.
  A tool without subagents: play the roles in turn; for review, ask the user to open a fresh
  session on the diff, and if they do not, review it yourself and say it was not independent.

## Getting better

- **Write the lesson down when it happens.** The user corrects you, a check fails for a reason a rule
  would have prevented, or a reviewer finds what you should have known: add one line at once, with
  the date, the area, what happened and the rule. A lesson about one project goes in that project's
  lessons file when it has one. Any other lesson goes in the Inbox of
  `~/.agents/modules/lessons/LESSONS.md`, the only memory every account and tool shares.
- **Promote lessons with the `agent-retro` skill** at the end of a long session or when the inbox
  holds five or more. Each lesson goes to the narrowest place that would have prevented it: a guard
  rule or a check first, then a skill, then a guide, and this file last.
- **A project worked on often gets its own layer, when the user agrees.** The `agent-project-setup`
  skill writes it: its rules and area guides, `.agents/checks` and `.agents/guard.json`.
