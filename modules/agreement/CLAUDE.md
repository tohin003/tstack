@AGENTS.md

## Claude Code

Everything above is the working agreement and applies as written. This section only says how
Claude Code carries it out.

- **Delegation.** The session the user talks to is the lead, called the advisor in the hooks;
  workers write the code. If you were started as a subagent, or your first message starts with
  `Role: <name>`, your role's file says what you do, and only a `coordinator` starts workers. The
  six roles are subagents in this profile's `agents/` folder: `builder`, `builder-fast`,
  `builder-light`, `reviewer` (read-only), `verifier` (read-only) and `coordinator`. A project's own
  agent of the same name replaces them there. How to start one, on which model and at which effort,
  is in the worker sheet (`~/.agents/modules/advisor/`, loaded with this file while that module is
  on). End every brief by saying that the agent's last message is what you receive, and that if a
  hook makes it write again it repeats the whole report.
- **pstack** is a plugin here: Lauren Tan's own Claude Code build from `cursor/plugins`. Six of its
  skills load by themselves through the Skill tool; the list is
  `~/.agents/modules/pstack/model-started.txt`. The others wait for the user's
  `/pstack:<name>`, except in a run you were told to finish alone: there `skill-guide` says when you
  may choose one yourself.
  When the user asks for one by name, read it from the folder the session-start note gives. Inside
  `/pstack:poteto-mode` each `pstack:poteto-agent` gets the path of `poteto-mode/SKILL.md`. Its role
  models come from this account's sheet in `~/.agents/modules/pstack/`: change them there, never
  with `setup-pstack`.
- **Hooks** in this profile's `settings.json` do what must happen every time:
  - at session start, the checks `verify` found for this project, the NOW note of this branch, a
    line when lessons wait, and where pstack's files are;
  - before a shell command or a file read, the guard. When it refuses, do not look for another way
    to run the command: tell the user. When it asks, the user decides; do not rephrase the command
    to avoid it;
  - when you finish with changed code that `verify` has not checked, the stop gate asks once;
  - before you edit a code file yourself, the advisor gate. It lets workers write freely and stops
    you past a few lines in one file. When it refuses, delegate the slice; if the user asked you to
    write it yourself, tell them, and name the off switches it lists. A `delegate_task` worker may
    write when its brief starts with `Role: builder`, `builder-fast` or `builder-light`.

  A project with its own guard and stop gate in `scripts/agent/` uses those instead, and the
  advisor gate steps aside there too.
- **Truthstone** is a plugin here while its module is on (`~/.agents/setup status` says). Then
  `/truthstone:why` explains a hold and `/truthstone:doctor` shows its state.
- **Memory.** Auto memory is shared: each account's memory folder for a project is a link to
  `~/.agents/memory/<project>/`. Write to it as usual. Other accounts write there too, so read a
  file before you change it, and fix an entry that is wrong instead of adding a second one. The
  `handoff` skill keeps `now/<branch>.md` there: where the work stands, for whoever goes on.
- **tstack**, the setup itself, is built from modules in `~/.agents/modules/`. `~/.agents/setup
  status` shows them; `~/.agents/README.md` says how to change one.
