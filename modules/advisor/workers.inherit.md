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

A worker that answers "this needs builder" gets the slice again one tier up, with what it found.
A worker's "done" is a claim: the advisor reads the diff and runs `verify` before accepting it.
When the user explicitly asks the advisor to write the code itself and the gate refuses, say so
and name the off switches the gate lists. Never work around it.
