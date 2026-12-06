# tstack: the shared agent setup

tstack is the name for everything in `~/.agents`: one working agreement, an advisor session with
five worker and review roles, a command guard, a verify runner with a stop gate, a lessons log,
pstack and Truthstone, shared by every coding-agent profile on this machine. "Change X in tstack" means: edit the module that holds X, as
this file describes, then run `~/.agents/setup check`. It is built from modules. Each module is one folder under `modules/`; remove the folder or switch it off and
everything it added to your profiles goes with it.

```bash
~/.agents/setup status            # which modules are on, and whether every profile matches
~/.agents/setup apply             # make every profile match the modules that are on
~/.agents/setup check             # change nothing: report drift and run each module's tests
~/.agents/setup disable guard     # switch a module off (and take its parts out of every profile)
~/.agents/setup enable guard      # switch it back on
~/.agents/setup install-plugins   # install the plugins that enabled modules name, where missing
```

A project's own setup always wins over this one (`~/Projects/offbook` is the model).

## The modules

| Module | What it adds |
|---|---|
| `agreement` | `AGENTS.md`, the working agreement, and `CLAUDE.md`, which says how Claude Code carries it out. Loaded by every tool. |
| `roles` | `builder`, `builder-fast`, `builder-light`, `reviewer`, `verifier` as subagents for Claude Code (Codex gets all but `builder-fast` and `builder-light`). |
| `advisor` | The session the user talks to is the advisor; workers write the code. A worker sheet (model and effort per kind of slice) loaded into Claude's `CLAUDE.md`, and a gate that refuses the advisor's own code edits past a few lines in one file. Off for one session with `AGENTS_ADVISOR=off`, for one project with a `.agents/advisor-off` file; a project with its own `scripts/agent/` setup is skipped. |
| `guard` | A hook that refuses, or asks you about, shell commands the agreement forbids. Its rules are data in `rules.json`; a project adds its own in `.agents/guard.json`. |
| `verify` | `modules/verify/verify` runs a project's checks and records the result for the exact tree. The stop gate reads that record. A project lists its checks in `.agents/checks`. |
| `lessons` | `LESSONS.md`, a session-start reminder when lessons wait, and the `agent-retro` skill. |
| `pstack` | The pstack plugin and its role models, set to the agreement's tiers. |
| `truthstone` | The Truthstone plugin (AgentGuard under its current name). |
| `code-graph` | Refreshes a project's code-review-graph after each edit. |
| `project-setup` | The `agent-project-setup` skill, which gives a project its own layer. |

Folders in `skills/` were installed by other tools and are not part of this setup.
`~/.agents/LESSONS.md` is a link to the log in `modules/lessons/`, kept for sessions that learned
the older path.

## How a module works

A module is a folder with a `module.json`. The file says what the module adds to each kind of
profile. `setup` is the only thing that touches a profile.

```json
{
  "description": "One line, shown by `setup status`.",
  "prepare": "prepare",
  "test": "test.sh",
  "targets": {
    "claude": {
      "links":   [{"from": "claude-{variant}/*.md", "to": "agents/"}],
      "lines":   [{"file": "CLAUDE.md", "text": "@~/.agents/modules/agreement/CLAUDE.md"}],
      "hooks":   [{"event": "PreToolUse", "matcher": "Bash", "run": "guard.py", "args": "", "timeout": 10, "status": ""}],
      "plugins": [{"id": "pstack@pstack-claude", "source": "owner/repo", "ref": "<commit>"}],
      "settings_lists": [{"key": "claudeMdExcludes", "value": "~/.claude/CLAUDE.md", "not_default": true}]
    },
    "codex": {}, "antigravity": {}, "opencode": {}, "kiro": {}
  }
}
```

- **`prepare`** names an executable in the module folder. `setup apply` runs it before linking. It
  must be safe to run again. **`test`** names a script that `setup check` runs.
- **`links`** make a symlink in the profile that points at a file or folder in the module. `from`
  is relative to the module and may be a glob. A `to` that ends in `/` is a folder and keeps the
  file's name; otherwise it is the exact name. `fallback_to` is used when `to` already holds a file
  that is not ours.
- **`lines`** make sure a file in the profile holds one exact line. The line must start with
  `@~/.agents/modules/`.
- **`hooks`** run a file from the module at a hook event. For Claude Code the entry goes into the
  profile's `settings.json`. For Codex all enabled modules' entries are written to
  `.generated/<home>/hooks.json`, and the home's `hooks.json` links to it. Every hook command is
  built the same way and allows the action when the file or its interpreter is missing.
- **`plugins`** name a plugin the module needs. `setup apply` turns the plugin on where it is
  installed and reports where it is not; `setup install-plugins` installs it, held at `ref`.
  Switching the module off turns the plugin off without uninstalling it.
- **`settings_lists`** make sure a list in a Claude `settings.json` holds a value. With
  `not_default` the entry skips the profile marked `default` in `profiles.json`.
- **`{variant}`** in `from` and `text` becomes the profile's `variant` (`pinned` or `inherit`).

`profiles.json` lists the profiles: `kind` (`claude`, `codex`, `antigravity`, `opencode`, `kiro`),
`dir`, and for Claude a `variant`. `inherit` is for an account that may use one model only: its
roles run on the session's model. `skip` names modules a profile leaves out. A profile whose
folder does not exist is ignored.

### What `setup` owns

`setup` recognises its own work by where it points, so it needs no record of what it did:

- a symlink whose target is under `~/.agents/modules/` or `~/.agents/.generated/`;
- a line that starts with `@~/.agents/modules/`;
- a hook whose command names `/.agents/modules/`;
- a `settings_lists` value or a plugin that some module's `module.json` names.

`apply` adds what the enabled modules ask for and removes anything it owns that no enabled module
asks for. It never replaces or removes anything else: a file that is in the way is reported and
left alone. A module is on when its folder has a `module.json` and no `.disabled` file. The first
time `setup` changes a `settings.json` or a Codex `config.toml` it keeps a copy beside it named
`<file>.before-agents-setup`.

## Common changes

- **Switch a part off.** `~/.agents/setup disable <module>`. To remove it for good, delete its
  folder and run `~/.agents/setup apply`.
- **Edit a rule, a role or a guard pattern.** Edit the file in its module. Links mean every profile
  sees the change at once; no `apply` is needed unless you added or renamed a file.
- **Add a guard rule.** Everywhere: `modules/guard/rules.json`. One project: `.agents/guard.json` in
  that project. Add a case to `modules/guard/test.sh`.
- **Tell verify what a project's checks are.** Put one command per line in `.agents/checks` in that
  project. Without it, `verify` works them out from `package.json`, `pyproject.toml`, `Cargo.toml`,
  `go.mod` or a `Makefile`.
- **Add a profile.** Add it to `profiles.json`, then `setup apply` and `setup install-plugins`.
- **Add a module.** Make a folder with a `module.json`, then `setup apply`. Do not give a skill the
  name of a project skill: in Claude Code a personal skill hides a project skill.
- **Change pstack's role models.** Edit `modules/pstack/models.pinned.md`, not `/setup-pstack`.
- **Move a plugin to a newer version.** Read the changes, set the new commit as `ref` in the
  module's `module.json`, then remove the plugin's marketplace in each profile and run
  `setup install-plugins`.
- Always finish with `~/.agents/setup check`.

## Another machine

`~/.agents` is a git repository, kept in the private repo `github.com/tohin003/tstack`. `skills/`,
`.skill-lock.json` and `.generated/` stay out of it (see `.gitignore`).

```bash
git clone https://github.com/tohin003/tstack.git ~/.agents   # needs git, python3 3.9+, a GitHub login
~/.agents/setup apply             # a profile in profiles.json whose folder is missing is skipped
~/.agents/setup install-plugins   # needs the claude (and codex) command
~/.agents/setup check
```

If `~/.agents` is already there, do not delete it: `git init -b main`, add the remote, `git fetch`,
then `git checkout -t origin/main`. A profile that exists on one machine only still goes in
`profiles.json`; the other machine skips it. To carry a change across, commit and push it here
when the user asks, then `git -C ~/.agents pull` and `setup apply` on the other machine.

## One-time steps

- **Codex.** Run `/hooks` once in each home (`codex` and `codex-p`) and trust the hooks listed.
  Until then they do not run. Trust is by content, so do it again after a change to the Codex hooks.
- **Claude Code.** Nothing is required. `/hooks` shows the entries.

## Known limits

- The guard is a seat belt against mistakes, not a sandbox. It reads a command line; it cannot see
  inside a script, a variable or `$(...)`.
- Without a verify record, the stop gate reads the transcript, which only Claude Code provides. In
  Codex it then goes by the git state alone and may ask once even though a check ran.
- In Codex the reviewer and verifier are read-only by instruction only.
- A Codex home that already has its own `AGENTS.md` gets the agreement as `AGENTS.override.md`.
  Codex then reads the agreement and no longer reads the older file (`~/.codex` is such a home).
- `setup apply` turns a module's plugin on wherever it is installed, even if you turned it off by
  hand. To keep one off in a single profile, name the module in that profile's `skip`.
- Antigravity gets the agreement and pstack. OpenCode and Kiro get the agreement only.
- Truthstone acts only inside a git repository, and only in Claude Code and Codex.
- The advisor gate is Claude Code only. It sees the file tools, not the shell, and charges an edit
  before it runs, so a failed edit still counts. A T3 Code `delegate_task` child on a Claude target
  is a top-level session, so the gate treats it as an advisor too.
