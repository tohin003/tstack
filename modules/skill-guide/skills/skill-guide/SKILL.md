---
name: skill-guide
description: Every skill installed here - what it does, when it helps, what it costs, and whether it starts by itself or waits for the user. Use when the user asks about skills ("which skill", "what skills do I have", "is there a skill for this"), when the work reaches a moment the session-start list names, at the start of any run the user told you to finish alone (a goal, a loop, "don't stop until it is done"), and when a skill was added or removed.
---

# Skill guide

Some skills start by themselves. Others wait for the user, who cannot remember sixty names. Your job
is to notice the moment one of those would help, and to say so.

    ~/.agents/modules/skill-guide/skill-guide list --ask     the skills that wait for the user
    ~/.agents/modules/skill-guide/skill-guide list           every skill
    ~/.agents/modules/skill-guide/skill-guide list <name>    one skill: what, when, price, file
    ~/.agents/modules/skill-guide/skill-guide usage          how much of the account's limit is left

`usage` reads the account this chat runs on, and only the limits that account has: one may have a 5-hour
and a weekly limit, another only a weekly one.

The list is read from disk each time, so a new skill is in it at once.
Price: **1** a page of advice, **2** extra work in this chat, **3** starts several agents, **?** not
known yet: read its file, and treat it as 3 when it starts agents or loops.

Skills that start by themselves (`auto`) need nothing from this page. Use them, never ask about them.

## The user is here: offer, and let the user decide

When the work reaches a moment where an `ask` skill would change the result:

1. Pick the one skill that fits best. Not a menu.
2. Ask with the question tool where there is one, otherwise as the last line of your message. Say the
   skill, what it would do for this exact part, and its price. For price 3 run `usage` first and say
   what is left. Two answers: use it, or go on without it.

   > This change touches payments. `interrogate` lets several models attack it before it ships. It
   > starts several agents; 49% of the week is left. Use it?

3. On yes, start it as below. On no, go on at once and do not offer that skill again in this chat.

Offer at the moment it helps. Before your last message, look at the list once more: a moment you
missed is offered there. Never write general advice like "you may want a second review" when a skill
does that: name the skill and ask.

At most one offer for each part of the work. A small change gets none, unless it touches money, data
or access. After two refusals in one chat, offer only before something risky.

## The user is away: decide yourself

This holds only when the user gave a goal, started a loop, or said to go on until it is finished. It
ends with that run. Then you may start an `ask` skill without asking, when all of this is true:

1. It changes the result of this run, and you can say how in one line.
2. Price 1: its moment came, so start it. It costs almost nothing, and "the text is short" is no
   reason to skip it. Price 2: go when it helps. Price 3 or `?`: run `usage` first, every time.
   `enough`: go. `low` or `unknown`: do not start it, take the cheaper way below.
3. It is not one of these, which always need the user: `agent-project-setup`, `setup-pstack`,
   anything that uses the user's logins or writes to other people, unless the user ordered exactly
   that (see below). `poteto-mode` only at the start of a run, never in the middle.

| Instead of | When usage is low |
|---|---|
| `interrogate` | the one `reviewer` |
| `arena` | `architect` |
| `swarm` | one search agent |
| `figure-it-out` | a plan in the NOW note, and `show-me-your-work` |
| `maintain-verification-skill` | repair only the step that fails |
| `create-formal-verification-skill` | a test that runs the operation twice and at the same time |
| `no-prose` | cut the file by hand |

Take the cheaper way, do not only name it: on `low`, start the stand-in. Reading your own diff is not a
stand-in for a change to money, data or access, however small it is.

`interrogate` takes the place of the one review a pull request gets. Never both.

A skill gives you a method, not permission. The agreement's rules still hold inside it: no merge, no
deploy, no force-push, no message to real people that the user did not order.

**A message the user ordered is part of the job.** "Tell Ravi when it is done" is the yes: do not
stop to ask again, and do not end the run without it.

- Send it to the person named, by the way named, saying what the user asked you to say. Nobody else.
- Send it once. Look first whether it went out already, also after a restart of the run.
- Send it when its condition is true. "When it is done" means the checks passed; when they did not,
  do not send "done": leave the message as a draft in the report and say why.
- When you cannot tell which person or account is meant, do not guess. Finish the rest, and leave
  the draft in the report.
- The report quotes what you sent, to whom and when.

In the final report, name each `ask` skill you started, why, and the usage before and after a price 3
one. Name the ones you skipped because usage was low.

## Start one

The Skill tool refuses an `ask` skill. Read the file that `list <name>` prints and follow it, with
the paths in it relative to its folder. That is the same as the user typing its command.

## Keep the guide true

The list updates itself. What a person has to write is the plain-words row. When the session start or
`list` says a skill is new, read its file and add one row to `guide.md` beside this file: what it
does, when to use it, its price, in easy English. When it waits for the user and has a clear moment,
add a line under Moments too. Remove a row only when the skill is gone from every account. Say in one
line that you did it. Rows for pstack live in `~/.agents/modules/pstack/SKILLS.md`.

## You are a worker

When your first message starts with `Role:`, or another agent started you, offer nothing and start
nothing from this page. Name the skill in your report, and the lead decides.
