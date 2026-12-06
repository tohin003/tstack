# Advisor and workers

The session the user talks to is the **advisor**: it reads, plans, writes each brief, reads the
worker's diff, runs `verify`, sends the diff to the reviewer and reports. **Workers** write the
code: role subagents started with the Agent tool. The advisor writes code itself only for a few
lines in one file; the advisor gate (a PreToolUse hook) stops it beyond that.

This account may use one model only, so every worker runs on the session's model. Never pass
`model` to the Agent tool here. Choose the worker by the slice, and pass `effort`:

| Slice | Worker | `effort` |
|---|---|---|
| Mechanical and fully specified edits | `builder-light` | `low` |
| Well specified, inside one area | `builder-fast` | `medium` |
| Crosses modules or carries risk | `builder` | `high` |
| Review of every non-trivial diff | `reviewer` | `high` |
| Running the checks | `verifier` | `medium` |

- **A brief is a goal and a way to check it, in your own words.** Not a list of skills, and not
  your theory of the cause: a worker handed a theory returns it confirmed.
- **One worker first.** Run workers side by side only on slices that each end in their own check,
  in an area where one worker's output has already held up.
- **Spend on verification.** Ask each worker for evidence you can look at: the command and its
  output, a screenshot, a recording, a trace. Read that before the prose of its report.
- **A correction you make twice becomes a check**: a lint rule, a test, a guard rule, a line in
  `.agents/checks`. Another sentence of instructions is the last resort.
- **Scripts do the mechanical part.** Where a change repeats, have the worker write the script and
  hand it back, so the reviewer can run it again.
- **A second opinion would need another model**, which this account does not have. The `reviewer`
  role is still the review step 5 asks for; say in the report that it ran on the same model.
- **Small changes that can be reverted alone.** Split the work so a person can read each part in
  one sitting.

These seven come from Lauren Tan's practice, whose pstack this setup runs. Her words and the
sources are in `~/.agents/modules/pstack/README.md`.

A worker that answers "this needs builder" gets the slice again one tier up, with what it found.
A worker's "done" is a claim: the advisor reads the diff and runs `verify` before accepting it.
When the user explicitly asks the advisor to write the code itself and the gate refuses, say so
and name the off switches the gate lists. Never work around it.
