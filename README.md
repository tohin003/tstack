# tstack: the shared agent setup

tstack is the name for everything in `~/.agents`: one working agreement, a lead session with
six worker and review roles, a command guard, a verify runner with a stop gate, one memory for all
accounts, a lessons log, pstack and Truthstone, shared by every coding-agent profile on this machine. "Change X in tstack" means: edit the module that holds X, as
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

tstack stands on its own in any repository: it needs no project setup to guard, verify and review.
A project's own setup, where there is one, always wins over this one.

## The modules

| Module | What it adds |
|---|---|
| `agreement` | `AGENTS.md`, the working agreement, and `CLAUDE.md`, which says how Claude Code carries it out. Loaded by every tool. |
| `roles` | `builder`, `builder-fast`, `builder-light`, `reviewer`, `verifier` and `coordinator` as subagents for Claude Code (Codex gets `builder`, `reviewer` and `verifier`). The model and effort in a role's file are only what runs when a call names none. |
| `advisor` | The session the user talks to is the lead (the advisor); workers write the code. A worker sheet (how to stay free for the user, which worker, model and effort, when a second lead is worth it) loaded into Claude's `CLAUDE.md`, and a gate that refuses the lead's own code edits past a few lines in one file. A T3 Code `delegate_task` worker may write when its brief starts with `Role: builder`, `builder-fast` or `builder-light`. Off for one session with `AGENTS_ADVISOR=off`, for one project with a `.agents/advisor-off` file; a project with its own guard (`scripts/agent/guard-bash.py`) is skipped. |
| `guard` | A hook that refuses, or asks you about, shell commands the agreement forbids, and refuses printing or reading a secret file (`.env`, key files, `.netrc`). Its rules are data in `rules.json`; a project adds its own in `.agents/guard.json`. |
| `verify` | `modules/verify/verify` runs a project's checks and records the result for the exact tree; a tree that passed in the last hour is not checked again (`--force` does). The stop gate reads that record. `modules/verify/prove -- <test command>` shows that new tests fail without the change and pass with it, in a clean copy. A project lists its checks in `.agents/checks`; without that file `verify` finds them for Node, Python, Rust, Go, Swift, Gradle, Maven, .NET, Dart and Flutter, Ruby, PHP, Elixir and Makefiles, at the root, or else in the subfolders your changes are in. |
| `memory` | One memory folder per project for every Claude Code account, in `~/.agents/memory/` (git ignores it). A session-start note with the branch's NOW note, and the `handoff` skill that writes it. `modules/memory/memory.py last` shows the last session's requests and report from any account. |
| `lessons` | `LESSONS.md`, a session-start reminder when lessons wait, and the `agent-retro` skill. In the public repository the log is empty: `modules/lessons/README.md` says how to build your own. |
| `pstack` | Lauren Tan's pstack: her own Claude Code build from `cursor/plugins`, held at one commit, with its role models set to the agreement's tiers and a session-start note that says where its files are. Six of its skills start by themselves (`modules/pstack/model-started.txt`); the user starts the rest. Codex gets the community port `michael-denyer/pstack-claude`, because the original has no Codex build. `modules/pstack/SKILLS.md` says in plain words what each skill is for. `modules/pstack/README.md` says how this was checked, what her workflow is and where tstack carries it. |
| `truthstone` | The Truthstone plugin (AgentGuard under its current name). Switched off in this repository: `setup enable truthstone` turns it on. |
| `lean` | Keeps plugins that are rarely used switched off in every account: Vercel, modern-web-guidance, swift-lsp. Turn one on where it is needed, in that project's `.claude/settings.local.json`: `{"enabledPlugins": {"vercel@claude-plugins-official": true}}`. |
| `code-graph` | Refreshes a project's code-review-graph after each edit. |
| `skill-guide` | The `skill-guide` skill: what every installed skill does, when it helps and what it costs. A session-start note names the moments where a skill that waits for the user would help, and one line with each message keeps it in mind; the agent offers it, or chooses by itself in a run the user told it to finish alone, after `modules/skill-guide/skill-guide usage` says enough of the limit is left. The list is read from disk, so new skills are in it at once; the plain-words rows are in `modules/skill-guide/skills/skill-guide/guide.md`. |
| `project-setup` | The `agent-project-setup` skill, which gives a project its own layer. The user starts it. |

Folders in `skills/` were installed by other tools and are not part of this setup.
`~/.agents/LESSONS.md` is a link to the log in `modules/lessons/`, kept for sessions that learned
the older path. `~/.agents/AGENTS.md` is a link to the agreement, for tools that read that path.

## Which tool gets what

| Tool | `kind` in `profiles.json` | Agreement | Guard, stop gate, session notes | Roles | The four skills |
|---|---|---|---|---|---|
| Claude Code | `claude` | yes | yes, plus the advisor gate | six | yes |
| Codex | `codex` | yes | yes | three | yes |
| Antigravity | `antigravity` | yes | yes, in its CLI | no | yes, in `~/.gemini/config/skills/` |
| OpenCode | `opencode` | yes | no | no | no |
| Kiro | `kiro` | yes | no | no | no |
| Amp, Copilot CLI, Goose, Qwen Code, Windsurf, Cline, Roo Code | `other` | yes | no | no | no |
| Warp | none needed | yes, it reads `~/.agents/AGENTS.md` | no | no | no |

- **T3 Code** runs Claude Code or Codex with their own profiles, so it gets what that tool gets.
- **A tool with no row** is one line in `profiles.json`: `{"kind": "other", "dir": "<its config
  folder>", "file": "<the file it reads there>"}`, then `setup apply`. `file` defaults to `AGENTS.md`.
  If the tool already has its own file by that name, `setup` reports it and leaves it alone: add the
  agreement to that file by hand.
- **Where no hook runs, nothing enforces the rules.** The agreement still tells the agent to follow
  them, and `verify` is a plain command any agent can run.
- pstack is the original in Claude Code and a community port in Codex (see the `pstack` row above).
  Other tools install it their own way.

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
      "plugins": [{"id": "pstack@cursor-plugins", "source": "owner/repo", "ref": "<commit>"}],
      "settings_lists": [{"key": "claudeMdExcludes", "value": "~/.claude/CLAUDE.md", "not_default": true}]
    },
    "codex": {}, "antigravity": {}, "opencode": {}, "kiro": {}, "other": {}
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
- **`hooks`** run a file from the module at a hook event. For Claude Code the entry
  goes into the profile's `settings.json`. For Codex and Antigravity all enabled modules' entries are
  written to one file under `.generated/`, and the profile's `hooks.json` links to it. `timeout` is
  in seconds. Each tool names its own events and
  tools, and a hook script is told whose format to speak by a flag in `args` (`--codex`,
  `--agy`; none means Claude Code). Every hook command is built the same way and allows the action
  when the file or its interpreter is missing.
- **`plugins`** name a plugin the module needs. `setup apply` turns the plugin on where it is
  installed and reports where it is not; `setup install-plugins` installs it, held at `ref`.
  Switching the module off turns the plugin off without uninstalling it. An entry with
  `"retired": true` names a plugin this setup used to install: it is switched off wherever it is
  still installed, and never installed again.
- **`settings_lists`** make sure a list in a Claude `settings.json` holds a value. A
  dotted `key` is a path into nested objects. `default` is the tool's own value
  when the key is missing: the list starts from it, and when taking our value out leaves only the
  default, the key is removed. With `not_default` the entry skips the profile marked `default` in
  `profiles.json`.
- **`{variant}`** in `from` and `text` becomes the profile's `variant` (`pinned` or `inherit`).
  **`{file}`** in `to` becomes the profile's `file`.

`profiles.json` lists the profiles: `kind` (`claude`, `codex`, `antigravity`, `opencode`,
`kiro`, `other`), `dir`, for Claude a `variant`, and for `other` a `file`. `inherit` is for an
account that may use one model only: its roles run on the session's model. `skip` names modules a
profile leaves out. A profile whose folder does not exist is ignored, so the file can list tools
and accounts that only some machines have.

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
  folder and run `~/.agents/setup apply`. The switch is a `.disabled` file in the module folder,
  and git tracks it: once committed and pulled, the module is off on every machine.
- **Edit a rule, a role or a guard pattern.** Edit the file in its module. Links mean every profile
  sees the change at once; no `apply` is needed unless you added or renamed a file, or edited a
  Claude role in `roles/claude-pinned/`. Its single-model copy in `roles/claude-inherit/` is
  rebuilt only by `apply`, and `check` fails while a copy is stale.
- **Add a guard rule.** Everywhere: `modules/guard/rules.json`. One project: `.agents/guard.json` in
  that project. Add a case to `modules/guard/test.sh`.
- **Tell verify what a project's checks are.** Put one command per line in `.agents/checks` in that
  project. Without it, `verify` works them out from the project's build files (the `verify` row
  above lists the kinds). Where only subfolders have checks, it runs those of every folder your
  uncommitted changes are in, or of the folder you are in when nothing has changed.
- **Add a profile.** Add it to `profiles.json`, then `setup apply` and `setup install-plugins`.
- **Add a tool.** See "Which tool gets what": one line of kind `other` in `profiles.json`.
- **Change which files count as secret.** Everywhere: `secrets` in `modules/guard/rules.json`. One
  project: `secrets` in its `.agents/guard.json`.
- **Check tstack itself.** `~/.agents/modules/verify/verify` from `~/.agents` runs every module's
  test and the setup self-test (`.agents/checks`).
- **Send a change to GitHub.** When the user asks: commit, `git push` (that is the private
  repository), then `~/.agents/publish "<message>"` for the public one. Never push a branch to
  `public` by hand and never merge the two: the lessons would travel along in the history.
- **Add a module.** Make a folder with a `module.json`, then `setup apply`. Do not give a skill the
  name of a project skill: in Claude Code a personal skill hides a project skill.
- **Let another pstack skill start by itself, or stop one.** Edit `modules/pstack/model-started.txt`,
  then `setup apply`. Every name there puts its description into every session.
- **Undo the shared memory.** `setup disable memory` first, or the next session links it again. Then,
  per account and project, remove the link `projects/<project>/memory` and rename the old folder
  beside it, `memory.before-shared`, back. Delete those old folders when you no longer want them.
- **Change pstack's role models.** Edit `modules/pstack/models.pinned.md`. Do not run
  `/pstack:setup-pstack`: from any account it writes `~/.claude/rules/pstack-models.md`, which is a
  link to that file.
- **Move pstack to a newer version.** Compare first with the commands in `modules/pstack/README.md`,
  then follow the next entry. `setup apply` and the next session set its skill flags again.
- **Move a plugin to a newer version.** Read the changes, set the new commit as `ref` in the
  module's `module.json`, then remove the plugin's marketplace in each profile and run
  `setup install-plugins`.
- Always finish with `~/.agents/setup check`.

## Another machine

`~/.agents` is a git repository with two homes on GitHub:

| Remote | Repository | What it has |
|---|---|---|
| `origin` | `tohin003/tstack-private` (private) | everything, the author's lessons log included |
| `public` | `tohin003/tstack` (public) | everything but the lessons, as one snapshot per update |

`skills/`, `.skill-lock.json`, `.generated/` and `memory/` are in neither (see `.gitignore`), so the
shared memory is on this machine only and has no backup there. The author's own machines clone
`tstack-private`; everyone else clones the public one:

```bash
git clone https://github.com/tohin003/tstack.git ~/.agents   # needs git, python3 3.9+, a GitHub login
~/.agents/setup apply             # a profile in profiles.json whose folder is missing is skipped
~/.agents/setup install-plugins   # needs the claude (and codex) command
~/.agents/setup check
```

Start each tool, and each account of it, once before `setup apply`, so that its folder exists.
`setup status` must then list every tool you use; `apply` says so when it finds none. Run
`setup apply` again after you add a tool or an account.

If `~/.agents` is already there, do not delete it: `git init -b main`, add the remote, `git fetch`,
then `git checkout -t origin/main`. A profile that exists on one machine only still goes in
`profiles.json`; the other machine skips it. To carry a change across, commit and push it here
when the user asks, then `git -C ~/.agents pull --rebase --autostash` and `setup install-plugins`
on the other machine: it installs any plugin the change added, then applies. A plain `apply` there
would switch a retired plugin off before its replacement is installed. When an install fails the
retired plugin is switched off all the same, so run `setup install-plugins` again. Sessions on every machine add lines to `modules/lessons/LESSONS.md`, so a plain
`pull` stops on that file. Settle a conflict in its Inbox by keeping both sides' lines.

## One-time steps

- **Codex.** Run `/hooks` once in each Codex home (here `~/.codex` and `~/.codex-personal`) and trust the hooks listed.
  Until then they do not run. Trust is by content, so do it again after a change to the Codex hooks.
- **Claude Code.** Nothing is required. `/hooks` shows the entries.

## Known limits

- The guard is a seat belt against mistakes, not a sandbox. It reads a command line; it cannot see
  inside a script, a variable or `$(...)`. For secret files it checks the shell and the tool that
  reads one file; a search tool that prints matching lines is not checked. In Codex it cannot ask,
  so an "ask" is a refusal there and you run the command yourself.
- A secret is known by its file name (`.env`, `*.pem`, `*.key`, `credentials.json` and the rest of
  `secrets` in `modules/guard/rules.json`). A harmless file with such a name is refused too; names
  ending in `.example`, `.sample`, `.template` or `.dist` are let through.
- An Antigravity `hooks.json` that is not ours is reported and left alone, so tstack's hooks do not
  run there until you move it away.
- Without a verify record, the stop gate reads the transcript, which only Claude Code provides. In
  Codex and Antigravity it then goes by the git state alone and may ask once even
  though a check ran.
- In Codex the reviewer and verifier are read-only by instruction only.
- A Codex home that already has its own `AGENTS.md` gets the agreement as `AGENTS.override.md`.
  Codex then reads the agreement and no longer reads the older file (`~/.codex` is such a home).
- `setup apply` turns a module's plugin on wherever it is installed, even if you turned it off by
  hand. To keep one off in a single profile, name the module in that profile's `skip`.
- What each tool gets is in "Which tool gets what". The roles and the advisor gate need subagents
  and exist only where that table says.
- Truthstone acts only inside a git repository, and only in Claude Code and Codex.
- A worker can start workers of its own only in Claude Code, and tstack uses one layer of that:
  the session may start a `coordinator`, and none of tstack's other roles can start anyone
  (`disallowedTools: Agent` in their files, checked by the roles test). That lock covers tstack's
  own roles only. A coordinator, pstack's `poteto-agent` and `general-purpose` keep the Agent
  tool, so for them "no deeper than session, lead, workers" is a rule in the worker sheet. To
  make it a lock, set `CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH` to `2` under `env` in a profile's
  `settings.json`; tstack does not set it. Every agent pays for its whole starting context again,
  about 49,000 tokens on this machine in December 2026, and each layer loses detail, so the
  worker sheet keeps the shape flat unless one large part needs a coordinator.
- Nothing checks the effort or the model a lead picks for a worker, or counts its retries or its
  reviews. The worker sheet and "Review once" in the agreement are instructions, and Claude Code
  quietly lowers a level the model or an organization cap does not allow.
- `prove` links the real checkout's dependency folders into its clean copy. In a monorepo whose
  packages reach each other through `node_modules` it can therefore say NOT PROVEN wrongly.
- The shared memory covers projects in the home folder that are not in a hidden folder. T3 Code's
  scratch threads (`~/.t3/scratch/`) keep a memory per account. Codex does not load the memory by
  itself: its session note tells it where to read.
- The session that opens a project for the very first time in any account gets its memory linked at
  its next start.
- The original pstack was written for Cursor. In Claude Code a step that needs a Cursor-only
  feature (`/deslop`, `control-ui`, Bugbot, Automations) is skipped with a line in the reply. The
  community port in Codex differs from the original in about a fifth of its files.
- The pstack skill flags are set in each Claude Code profile's installed copy. After an update they
  are wrong for one session: that session's start note puts them right for the next.
- The advisor gate is Claude Code only. It sees the file tools, not the shell, and charges an edit
  before it runs, so a failed edit still counts. A T3 Code `delegate_task` child is a top-level
  session: without a `Role: builder...` first line in its brief the gate treats it as a lead.
