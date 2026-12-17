# Build your own lessons log

An agent forgets everything when a chat ends, so it makes the same mistake again next week. This
module fixes that with one text file that every account and every tool reads. The author's own
lessons are not in the public repository: they are about the author's projects, and yours will help
you more.

## How it works

| Part | What it does |
|---|---|
| `LESSONS.md` | The log. New lessons wait in `## Inbox`, handled ones move to `## Promoted`. |
| `session-note.sh` | Runs when a session starts and says how many lessons wait. At five it says to run the retro. |
| `skills/agent-retro` | Turns waiting lessons into real rules, then empties the inbox. |
| `LESSONS.template.md` | The empty log a new copy starts from. |

## Start

1. Clone tstack to `~/.agents` and run `~/.agents/setup apply`. The log is there, empty.
2. Work as usual. The working agreement tells the agent to add a line at once when you correct it,
   when a check fails for a reason a rule would have prevented, or when a review finds something it
   should have known. You can also say: "write that down as a lesson".
3. When the session start says five or more wait, say "run agent-retro".

## What a good line looks like

`date · area · what happened → the rule`

```
- 2026-01-15 · tests · a new test passed before the fix as well, so it proved nothing → run a new test against the old code first and see it fail
- 2026-01-18 · css · I changed a shared button to fix one page and broke three others → search for every use of a shared component before editing it
```

- **Say what happened, not only the rule.** Without the story nobody can judge later if the rule
  still makes sense.
- **Make the rule something you can do or check.** "Be more careful" is not a rule.
- **One line.** A lesson that needs a page is a guide, so write the guide and link it.
- **No secrets, no customer names.** Write as if a stranger will read it.
- A lesson about one project goes into that project's own file (`docs/agents/LESSONS.md`), not here.

## Turning lessons into rules

A list that only grows is never read. The retro gives each lesson the narrowest place that would
have prevented the mistake, and the first one that fits wins:

1. a check that runs by itself: a guard rule, a lint rule, a test;
2. a skill;
3. a role's instructions;
4. the working agreement, last, because every session pays for each line in it.

At most three changes per retro. Drop what happened once and will not happen again.

## Keep it private

Your log will name your projects and your mistakes. Keep your copy of this repository private, or
keep the log out of git: `git rm --cached modules/lessons/LESSONS.md`, then add that path to
`.gitignore`. To share your setup but not your lessons, do what the author does: `origin` is a
private repository with everything, a second remote called `public` is the shared one, and
`~/.agents/publish "<message>"` sends a snapshot with the empty log in place of yours.

## Without tstack

You need three things: a text file with the two headings above, one line in the instructions your
agent always loads ("when I correct you, add a line to the Inbox of <file>"), and a session-start
hook that prints how many lines wait. Copy `session-note.sh` and change the path in it.
