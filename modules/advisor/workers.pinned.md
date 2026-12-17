# Starting workers from Claude Code

`AGENTS.md` ("The lead and the workers") says who does what. This sheet says how. The session the
user talks to is the lead, also called the **advisor**. The advisor gate (a PreToolUse hook) stops
its own code edits past a few lines in one file. Workers are not gated.

## Stay free for the user

- **T3 Code.** A slice of more than about two minutes goes to `delegate_task`: it runs in its own
  thread, the user keeps talking to you, and the result wakes you. Use the Agent tool for a short
  slice whose result you need now. A `delegate_task` worker starts from nothing, so its brief opens
  with these two lines (the gate lets that thread write code only when the first names a builder):

      Role: builder-fast
      Read ~/.agents/modules/roles/claude-pinned/builder-fast.md and work by it.

- **Plain Claude Code.** The Agent tool with `run_in_background: true`.
- When workers are running, end your turn with one line for each: what it does, on which model. Do
  not poll.
- The user's next message is for you, not for the worker. Talk it through, change the plan, then
  decide for each running slice: leave it, cancel it, or queue what follows. Never pass half an idea
  on to a running worker.
- Keep your own context small. Read reports and diffs, not logs. When a part is done, write the NOW
  note (`handoff`) and suggest a fresh thread for the next part.

## Which worker, model and effort

Pass `model` and `effort` on every call. Write the alias, never a version: it always means the newest
model of its family. Take the cheapest row that can do the slice well.

| The slice | Worker | `model` | Start at |
|---|---|---|---|
| An exact change written out in the brief, a rename, lint, fixtures | `builder-light` | `haiku` | `low` |
| Well specified, inside one area. Most fixes that come with a failing test | `builder-fast` | `sonnet` | `medium` |
| Crosses modules or carries risk: data, auth, payments, concurrency, public interfaces | `builder` | `opus` | `high` |
| The one review of a risky pull request | `reviewer` | `opus` | `high` |
| Long, noisy checks; otherwise run `verify` yourself | `verifier` | `sonnet` | `low` |
| One large part whose slices must fit together | `coordinator` | `opus` | `high` |

- **Effort follows the slice, not the role.** `low`: nothing is left to decide. `medium`: a clear goal
  and an obvious check. `high`: parts that interact, edge cases to find. `xhigh`: nobody knows the
  cause, or a mistake no test would show. `max`: only when the user asks. When two fit, the lower.
- **A failed check does not raise the level by itself.** Say what was learned, put the finding and
  the failing test in the brief, and retry once. Go up in model or effort only when the worker
  misjudged, not when the brief was wrong. After a second failure stop: question the plan, or bring
  it to the user with what each attempt found.
- **A fix after the review** is `builder-fast` at `medium` unless the finding says otherwise. Its
  brief is the finding, the failing test, the file and lines. You check it by that test and the diff.
- **Another vendor for the one review.** When `orchestrator_capabilities` offers a strong OpenAI or
  Google model, give it the review in place of the Claude reviewer (`Role: reviewer`, the same role
  file): it sees other mistakes and spares this account's limit. One of the two, never both.

## A second lead

The flat shape is the default. A `coordinator` leads its own workers for one large part (a feature
across several areas, one migration) so that its details stay out of this conversation. It costs a
whole starting context and loses detail on the way up.

- Give it the part's goal, the files its workers own between them, the check for the whole part, and
  how many workers it may run at once (one, unless you say more). It uses this sheet.
- Only this session starts one, and it starts only workers. Agent types that are not tstack roles
  (`pstack:poteto-agent`, `general-purpose`) start no one when a subagent started them.
- It does not bring in its own review: the one review is yours, on the joined diff.

## Briefs and checks

- A brief is a goal and a way to check it, in your own words. Not your theory of the cause: a worker
  handed a theory returns it confirmed. Put the acceptance cases in it, the failures included.
- About 100 turns is the most a slice should need. Larger: split it.
- One worker first. Run workers side by side only on slices with their own files and their own
  check. Only one agent at a time runs a heavy build or test suite in one checkout.
- Reports stay under 300 words: what changed, the evidence, what is not verified. Detail goes in a
  file. A "done" is a claim: read the diff before you accept it.
- A correction you make twice becomes a check: a lint rule, a test, a guard rule, a line in
  `.agents/checks`. Where a change repeats, have the worker write the script and keep it.
- When the user asks you to write the code yourself and the gate refuses, say so and name the off
  switches it lists. Never work around it.
