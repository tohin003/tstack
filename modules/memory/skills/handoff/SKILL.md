---
name: handoff
description: Keep one short NOW note per branch, so any account or tool can go on without the old chat. Use at the end of a slice, when usage is low, before switching account, or when the user says "handoff", "save where we are", "continue from the other account", "catch up" or "take over".
---

# Handoff

One note per branch says where the work stands. It lives in the project's shared memory, which every
account reads. A handoff is this note. It is never a copy of the chat.

## Write it

When a slice is done, the user is about to switch, or usage is low.

1. Run `~/.agents/modules/memory/memory.py now`. It prints the note's path and the facts (branch,
   commit, account, uncommitted files).
2. Write the whole note again at that path, at most 60 lines. Do not append to the old one.

```
# <branch>: <the goal in one line>
commit: <short sha>
written: <date and time>, <account>

## Where it stands
What works now, and the command or screen that showed it.

## Next
1. The very next step, exact enough to start without asking: file, command, expected result.

## Decided
- What was decided and why, in one line each. Mark what the USER decided.

## Open
- What is broken, unknown or waiting, and on whom. Worker threads still running, by link.

## Do not redo
- What was tried and failed, with the reason.
```

3. Leave out what the code, git or the pull request already say. No secrets, no pasted logs: name
   the file that holds them.
4. A fact that outlives the branch (how the project works, what the user prefers) goes into the
   shared memory as its own file with a line in `MEMORY.md`, not into this note.

## Pick it up

When a session starts on a branch with a note, or the user says to continue someone's work.

1. Read the note. The session start already printed it when there is one for this branch.
2. Check it against the repository, read-only: `git status`, `git log --oneline -5`, the pull
   request's state if it has one. The repository wins where they disagree.
3. If the note is missing or older than the last work, run
   `~/.agents/modules/memory/memory.py last`. It prints the last session's final requests and
   report from any account. Do not read the old transcript itself.
4. Tell the user in at most six lines: the goal, what is done, what is next, what does not match.
   Then go on with the next step. Ask only if two sources disagree on what the user wants.

Taking over never closes a pull request, force-pushes, resets or stashes: the other session may
still be working in the same folder. If it is, say so first.

---

The picking-up half is adapted from `catch-up` and `takeover` in Theo Browne's skills
(github.com/t3dotgg/tstack, MIT, (c) 2026 Theo Browne).
