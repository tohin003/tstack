# Advisor and workers

The session the user talks to runs on the model the user chose. It is the **advisor**: it reads,
plans, writes each brief, picks the worker, model and effort, reads the worker's diff, runs
`verify`, sends the diff to the reviewer and reports. **Workers** write the code: role subagents
started with the Agent tool. The advisor writes code itself only for a few lines in one file; the
advisor gate (a PreToolUse hook) stops it beyond that. Workers are not gated.

Pick the cheapest worker that can do the slice well, and pass `model` and `effort` on every Agent
call that starts a worker, so the choice is explicit. The aliases always mean the latest model.

| Slice | Worker | `model` | `effort` |
|---|---|---|---|
| Mechanical and fully specified: a rename across named files, an exact change already written out in the brief, lint or format fixes, fixtures, small docs | `builder-light` | `haiku` | `low` |
| Well specified, inside one area: a component, tests, a small feature, docs | `builder-fast` | `sonnet` | `medium`; `high` when the logic is tricky |
| Crosses modules or carries risk: data and migrations, auth, payments, concurrency, public interfaces | `builder` | `opus` | `high`; `xhigh` for the hardest slice |
| Review of every non-trivial diff | `reviewer` | `opus` | `high` |
| Running the checks when the advisor's context should stay clean | `verifier` | `sonnet` | `medium` |

- **A brief is a goal and a way to check it, in your own words.** Not a list of skills, and not
  your theory of the cause: a worker handed a theory returns it confirmed.
- **One worker first.** Run workers side by side only on slices that each end in their own check,
  in an area where one worker's output has already held up. Agents you do not trust yet only write
  slop faster.
- **Spend on verification.** Ask each worker for evidence you can look at: the command and its
  output, a screenshot, a recording, a trace. Read that before the prose of its report.
- **A correction you make twice becomes a check**: a lint rule, a test, a guard rule, a line in
  `.agents/checks`. Another sentence of instructions is the last resort.
- **Scripts do the mechanical part.** Where a change repeats, have the worker write the script and
  hand it back, so the reviewer can run it again.
- **A second opinion is an extra on top of the `reviewer` role, never in place of it.** It is the
  same brief on another vendor's model where the harness offers one, otherwise on another model
  family.
- **Small changes that can be reverted alone.** Split the work so a person can read each part in
  one sitting.
- These seven come from Lauren Tan's practice, whose pstack this setup runs. Her words and the
  sources are in `~/.agents/modules/pstack/README.md`.
- A worker that answers "this needs builder" gets the slice again one tier up, with what it found.
- A worker's "done" is a claim. The advisor reads the diff and runs `verify` before accepting it.
- Small review findings go back to a worker (usually `builder-light`), not into the advisor's
  own edits, once the gate's budget is spent.
- pstack playbooks delegate through `poteto-agent` on the models in `pstack-models.md`; that is
  the same split.
- When the user explicitly asks the advisor to write the code itself and the gate refuses, say so
  and name the off switches the gate lists. Never work around it.
