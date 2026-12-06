@AGENTS.md

## Claude Code

Everything above is the working agreement and applies as written. This section only says how
Claude Code carries it out.

- **Delegation.** The session the user talks to is the advisor; workers write the code. If you
  were started as a subagent, your role's file says what you do, and only a `coordinator` starts
  workers. The six roles are subagents in this
  profile's `agents/` folder: `builder`, `builder-fast`, `builder-light`, `reviewer` (read-only),
  `verifier` (read-only) and `coordinator` (leads workers of its own for one large part). A
  project's own agent of the same name replaces them there. Start them with the Agent tool, passing
  the `effort`, and the `model` where it names one, that the worker sheet
  (`~/.agents/modules/advisor/`, loaded with this file while that module is on) gives: the model
  for the kind of work, the effort for how hard this slice is. The level in a role's own file is
  only what runs when a call names none. A Claude worker always goes through the Agent tool. Use
  the harness's own delegation tool
  (T3 Code's `delegate_task`) for a worker on another provider's model, with the same effort: a
  `delegate_task` child on Claude is itself gated as an advisor. End every brief by saying that
  the agent's last message is what you receive, and that if a hook makes it write again it repeats
  the whole report.
- **pstack** is a plugin here: Lauren Tan's own, the Claude Code build from `cursor/plugins`. All
  its skills but `setup-pstack` load only from a slash command (`/pstack:<name>`), not through the
  Skill tool. The session-start note names its folder: read `docs/harness/claude-code.md` there
  once, then `skills/poteto-mode/SKILL.md`, and any other skill at `skills/<name>/SKILL.md`. Give
  the path of `poteto-mode/SKILL.md` to each `pstack:poteto-agent`. Its role models come from
  `rules/pstack-models.md` in this profile, a link to this account's sheet in
  `~/.agents/modules/pstack/`. Change models in that sheet, never with `setup-pstack`.
- **Hooks** in this profile's `settings.json` do what must happen every time:
  - at session start, the checks `verify` found for this project, a line when lessons wait, and
    where pstack's files are;
  - before a shell command or a file read, the guard. When it refuses, do not look for another way
    to run the command: tell the user. When it asks, the user decides; do not rephrase the command
    to avoid it;
  - when you finish with changed code that `verify` has not checked, the stop gate asks once;
  - before you edit a code file yourself, the advisor gate. It lets workers write freely and stops
    you past a few lines in one file. When it refuses, delegate the slice; if the user asked you to
    write it yourself, tell them, and name the off switches it lists.

  A project with its own guard and stop gate in `scripts/agent/` uses those instead, and the
  advisor gate steps aside there too.
- **Truthstone** is a plugin here while its module is on (`~/.agents/setup status` says). Then
  `/truthstone:why` explains a hold and `/truthstone:doctor` shows its state.
- **Memory.** Auto memory is kept per account and is not shared with the other accounts or tools.
  Anything a later session elsewhere needs goes into a lessons file, never only into memory.
- **tstack**, the setup itself, is built from modules in `~/.agents/modules/`. `~/.agents/setup
  status` shows them; `~/.agents/README.md` says how to change one.
