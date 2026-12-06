# Advisor and workers

The session the user talks to runs on the model the user chose. It is the **advisor**: it reads,
plans, writes each brief, picks the worker, model and effort, reads the worker's diff, runs
`verify`, sends the diff to the reviewer and reports. **Workers** write the code: role subagents
started with the Agent tool. The advisor writes code itself only for a few lines in one file; the
advisor gate (a PreToolUse hook) stops it beyond that. Workers are not gated.

Every Agent call that starts a worker makes two separate choices and passes both: `model` for the
kind of work, `effort` for how hard this slice is. The level in a role's own file is only what runs
when a call names none.

## The model follows the kind of work

Take the cheapest model that can do the slice well. Write the alias, never a version number: an
alias always means the newest model of its family.

| The slice | Worker | `model` |
|---|---|---|
| Mechanical and fully specified: a rename across named files, an exact change already written out in the brief, lint or format fixes, fixtures, small docs | `builder-light` | `haiku` |
| Well specified, inside one area: a component, tests, a small feature, docs | `builder-fast` | `sonnet` |
| Crosses modules or carries risk: data and migrations, auth, payments, concurrency, public interfaces | `builder` | `opus` |
| Review of every non-trivial diff | `reviewer` | `opus` |
| Running the checks when the advisor's context should stay clean | `verifier` | `sonnet` |
| One large part whose slices must fit together (see The tree) | `coordinator` | `opus` |

## The effort follows how hard the slice is

Rate the slice in front of you, not the role. Any worker can run at any level.

| `effort` | The slice looks like this |
|---|---|
| `low` | The change is written out in the brief. Nothing is left to decide. |
| `medium` | A clear goal in one area with an obvious check. The few decisions are easy to undo. |
| `high` | Several parts that interact, edge cases to find, or a wrong answer that costs a review round. |
| `xhigh` | Subtle correctness (concurrency, a data migration, auth, money), a cause nobody knows yet, or a design that crosses modules. |
| `max` | The same slice failed its check at `xhigh`, or a wrong answer is expensive and no cheap check would catch it. Rare, slow and costly: say why in the report. |

- When two levels fit, take the lower. A failed check costs one retry; a level set too high costs
  on every call. Most slices are `medium` or `high`.
- A check that fails raises the retry one level, on a fresh worker that gets what was found. After
  two failed retries of one slice, or a failure at `max`, stop and bring it to the user with what
  each attempt found.
- A reviewer runs at `high`, and at `xhigh` when the diff holds a slice rated `xhigh` or above. It
  runs at `max` only when the `max` row holds for the review itself.
- pstack's sheet (`rules/pstack-models.md`) gives each of its roles a starting level. Move it by
  this table in the same way. pstack itself stops at `xhigh`; `max` follows the rule above.

## The tree

The flat shape is the default: this session starts the workers. Every agent pays for its whole
starting context again and each layer loses detail, so add a layer only when it earns that.

- **Use a `coordinator` only for one large part whose slices must fit together**, such as one
  feature across several areas or one migration. Independent slices need no coordinator. Give it
  the part's goal, the files its workers own between them, the check for the whole part, and how
  many workers it may run at once (one, unless you say more).
- **Only this session starts a coordinator, and a coordinator starts only workers.** tstack's
  builders, reviewer and verifier cannot start anyone: their files take the Agent tool away. One
  that finds its slice too large hands it back ("this needs builder", "this needs a coordinator"),
  and the slice goes out again one tier up, with what it found. Decisions go up, work goes down.
- **Agent types that are not tstack roles keep the Agent tool** (pstack's `poteto-agent`,
  `general-purpose`). For them the shape is a rule, not a lock: an agent that a subagent started
  starts no one.
- **A coordinator uses this sheet.** It is the advisor of its part: it rates each slice, picks
  worker, `model` and `effort`, briefs, reads every diff and runs the part's check before it
  reports up. Where the sheet says to bring something to the user, it reports to this session,
  and that stop goes to the user as it is: it is not a failed check to retry.
- **No two agents edit the same file.** A coordinator gives each worker files inside its own
  share, and only one agent at a time runs a heavy build or test suite in one checkout.
- **This session still reads the whole diff** and sends it to one `reviewer`. A coordinator's
  report is a claim like any other.

## Briefs and checks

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
- A worker's "done" is a claim. The advisor reads the diff and runs `verify` before accepting it.
- Small review findings go back to a worker (usually `builder-light`), not into the advisor's
  own edits, once the gate's budget is spent.
- pstack playbooks delegate through `poteto-agent` on the models in `pstack-models.md`; that is
  the same split.
- When the user explicitly asks the advisor to write the code itself and the gate refuses, say so
  and name the off switches the gate lists. Never work around it.
