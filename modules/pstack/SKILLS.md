# The pstack skills, in plain words

All 60 skills of Lauren Tan's pstack (0.15.51) and when each one is worth its price. You start one
with `/pstack:<name>`. The six marked **auto** start by themselves when a task fits.

Price: **1** reads a page of advice. **2** does extra work in the same chat. **3** starts several
agents, so use it when a wrong answer would cost you more.

## Start and steer a task

| Skill | What it does | Use it when | Price |
|---|---|---|---|
| `poteto-mode` | Her whole way of working: picks a playbook, plans, gives work to helper agents, proves the result | You want a big task run her way from start to end | 3 |
| `poteto-help` | Answers "which skill do I need?" | You are lost in this list | 1 |
| `in-your-own-words` | Tells you back what it thinks you want | Before a big build. The cheapest way to catch a misunderstanding | 1 |
| `sharpen` | Makes a task deeper, not bigger, and rewrites your prompt | Your idea is still vague | 1 |
| `reframe` | Teaches you the expert words for what you are building, then uses them | You know what you want but not what it is called | 1 |
| `figure-it-out` | Designs a plan you can check later, with decisions logged | A large job you will leave alone for hours | 3 |
| `setup-pstack` | Sets pstack's models. **Do not use it here**: tstack keeps them in `models.pinned.md` | Never | - |

## Understand

| Skill | What it does | Use it when | Price |
|---|---|---|---|
| `how` | Explains how a part of the code works and where things belong | Before changing code you do not know | 2 |
| `why` | Finds why it was built this way, with sources | Something looks strange and you want to remove it | 2 |
| `teach` | Runs `how` and `why` and explains it so that you really get it | You want to learn it, not only change it | 2 |
| `bro` | Says the last message again in normal words | The answer was too technical | 1 |
| `ketchup` | What changed since your last message and what waits on you | You come back to a long chat | 1 |
| `ketchup-video` | The same as a short video with subtitles | You would rather watch | 2 |
| `recall` | Rebuilds what you were working on from chat history | No NOW note exists. `handoff` is cheaper | 2 |

## Design

| Skill | What it does | Use it when | Price |
|---|---|---|---|
| `architect` | Sketches the types and modules before any code | A new feature where the wrong shape is expensive later | 2 |
| `arena` | Several agents do the same task, the best one wins and takes the good parts of the rest | One important design with no clear answer | 3 |
| `swarm` | Many agents at once on parts of one question, one report | Wide searches | 3 |

## Verify

| Skill | What it does | Use it when | Price |
|---|---|---|---|
| `tdd` **auto** | Writes the failing test first, then the fix | A bug with a cheap test nearby | 1 |
| `blast-radius` **auto** | Finds what a change could break elsewhere and proves one fact by running code | A small diff you do not trust | 2 |
| `create-verification-skill` | Writes a script that drives your app like a user. Made once per project, used every time after | **The best one to run once in each of your projects** | 2, once |
| `maintain-verification-skill` | Keeps that script true after the app changed | Once a month, or when it fails for no reason | 3 |
| `interrogate` | Several models attack a change. Only problems proven by a run survive | Before a risky release, on purpose, not by habit | 3 |
| `benchmark-checklist` | Checks that a speed number is real | You measured something | 1 |
| `create-formal-verification-skill` | Proves the most dangerous code with maths | Payments, concurrency, retries | 3 |
| `maintain-formal-verification-skill` | Keeps that proof in step with the code | After that code changed | 2 |
| `statechart` | Checks such a model and draws it | You have one | 2 |
| `typescript-best-practices` **auto** | Rules for `.ts` and `.tsx` files | Every TypeScript edit | 1 |

## Clean up and write

| Skill | What it does | Use it when | Price |
|---|---|---|---|
| `no-comments` | Removes comments that only repeat the code | Before a pull request | 2 |
| `no-prose` | Turns rules written as text into checks, and cuts the rest | Your instruction files got long | 3 |
| `unslop` | Takes the AI sound out of a text | Anything other people read | 1 |
| `technical-writing` | A strict standard for docs, READMEs and pull request texts | Docs that must last | 1 |
| `show-me-your-work` | A log with one line per decision | Long work while you are away | 1 |

## Get better over time

| Skill | What it does | Use it when | Price |
|---|---|---|---|
| `correct` | Finds mistakes agents repeat in a project and makes each one impossible | You said the same thing twice | 2 |
| `reflect` | Turns this chat's lessons into changes to a skill | End of a long session. tstack's own is `agent-retro` | 1 |
| `automate-me` | Writes a skill with your own way of working | Once, later. tstack already does this for you | 2 |
| `make-bot-ui` | A page that wakes a Grok Bot | You do not use Grok Bots | - |

## The 24 principles

One short page each. An agent can read one when you name it. Three start by themselves.

**While fixing**
- `principle-fix-root-causes` **auto**: fix the first place it went wrong, not where it showed.
- `principle-attack-the-premise`: two fixes failed, so test the idea both were built on.

**While testing and measuring**
- `principle-prove-it-works` **auto**: run the real thing before saying done.
- `principle-test-behavior-not-implementation` **auto**: test what a user sees, so a test breaks only
  when the behavior does.
- `principle-explain-the-number`: know what limits a number before you trust it.

**While designing**
- `principle-foundational-thinking`: get the data shapes right first.
- `principle-model-the-domain`: name the real states instead of piling up `if`s.
- `principle-type-system-discipline`: make wrong states impossible to write.
- `principle-boundary-discipline`: check input at the edges, trust it inside.
- `principle-redesign-from-first-principles`: would you build it this way today?
- `principle-exhaust-the-design-space`: build two or three versions of something new, then choose.
- `principle-experience-first`: choose what is better for the user over what is easier to build.

**While changing code**
- `principle-laziness-protocol`: the smallest change that solves it.
- `principle-subtract-before-you-add`: remove dead code first.
- `principle-minimize-reader-load`: fewer layers between a question and its answer.
- `principle-migrate-callers-then-delete-legacy-apis`: move everyone over, then delete the old way.
- `principle-outcome-oriented-execution`: go to the end state, without building bridges you throw away.
- `principle-make-operations-idempotent`: running it twice gives the same result.
- `principle-separate-before-serializing-shared-state`: do not let two workers write the same thing.

**While working with agents**
- `principle-sequence-verifiable-units`: small steps that each end in a check.
- `principle-build-the-lever`: write the script that does the work, not the work by hand.
- `principle-encode-lessons-in-structure`: a rule said twice becomes a check.
- `principle-guard-the-context-window`: keep big outputs out of the main chat.
- `principle-never-block-on-the-human`: do not ask about what is easy to undo.
