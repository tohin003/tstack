#!/usr/bin/env python3
"""~/.agents/modules/verify/stop-gate.py: asks an agent once to verify code it changed before it finishes.

Stop hook for four coding agents, with the hook JSON on stdin. The agent is chosen by one flag and
an unknown flag is ignored (DIALECTS below holds the three differences):
  (none) or --codex  Claude Code (Stop) and Codex: stdin has `stop_hook_active` and `cwd`; the
                     answer is {"decision": "block", "reason": "..."}; the transcript is read.
  --gemini           Gemini CLI (AfterAgent): the same input and answer, but its `transcript_path`
                     is not Claude's format, so it is never read.
  --agy              Antigravity CLI (Stop): stdin has `continuationActive` (true once a stop hook
                     has continued the agent) and `cwd`; the answer is {"decision": "continue",
                     "reason": "..."}; the transcript is never read.
It allows the stop (prints nothing, exits 0) when: the folder is not a git
repository; the project has its own gate (scripts/agent/stop-gate.sh); no code file has an
uncommitted change; the hook is already active; `verify` has recorded a run for exactly this tree
(whatever its result was: the agent has seen it and must report it); it already asked about
exactly this tree; or the session's transcript shows that nothing was written, or that a check ran
after the last write. Otherwise it prints the answer above, which makes the agent
carry on and either run ~/.agents/modules/verify/verify and report its table, or say in one line
why verification does not apply. It never asks twice for the same tree and exits 0 on any internal
error.

The transcript is read only in Claude Code's format, where a write is an Edit or Write call or a
delegated agent that can edit; a file changed through the shell alone is not seen. In any other
tool (and always with --gemini and --agy) the gate falls back to the git state alone, so it may ask
once even though a check ran.

The tree's identity, the code-file rule and the file locations come from treestate.py next to this
file. Self-test: ~/.agents/modules/verify/test.sh. To switch it off, run
`~/.agents/setup disable verify`.
"""

import json
import os
import re
import sys

try:
    sys.dont_write_bytecode = True  # keep this folder to its five files
    sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
    import treestate
except Exception:
    treestate = None

# flag -> (input key that is true once a stop hook already continued the agent, whether the
# transcript is Claude's format and may be read, the word that makes the agent carry on)
DIALECTS = {"--claude": ("stop_hook_active", True, "block"), "--codex": ("stop_hook_active", True, "block"),
            "--gemini": ("stop_hook_active", False, "block"), "--agy": ("continuationActive", False, "continue")}

WRITE_TOOLS = {"Edit", "Write", "MultiEdit", "NotebookEdit"}
DELEGATE_TOOLS = {"Agent", "Task"}
READ_ONLY_AGENT_RE = re.compile(r"review|explore|plan|guide|fetch|search", re.I)
CHECK_RE = re.compile(
    r"\b(tests?|spec|pytest|vitest|jest|mocha|playwright|cypress|tsc|typecheck|type-check|lint|eslint"
    r"|ruff|mypy|pyright|flake8|clippy|check|verify|build|compile|gradlew|xcodebuild|rspec|phpunit|mvn)\b"
    r"|(^|[;&|]\s*)make\b")


def transcript_says_skip(path, root, cwd):
    """True when a Claude Code transcript shows no write to code here, or a check after the last one."""
    last_write = last_check = -1
    is_claude = False
    with open(path, encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh):
            try:
                message = json.loads(line).get("message")
            except Exception:
                continue
            if not isinstance(message, dict):
                continue
            is_claude = True
            content = message.get("content")
            for item in content if isinstance(content, list) else []:
                if not isinstance(item, dict) or item.get("type") != "tool_use":
                    continue
                name, inp = item.get("name"), item.get("input") or {}
                if name in WRITE_TOOLS:
                    target = os.path.realpath(os.path.join(cwd, str(inp.get("file_path") or inp.get("notebook_path") or "")))
                    rel = os.path.relpath(target, root)
                    if not rel.startswith("..") and treestate.is_code(rel):
                        last_write = n
                elif name in DELEGATE_TOOLS:
                    kind = str(inp.get("subagent_type", ""))
                    if "verif" in kind.lower():
                        last_check = n
                    elif not READ_ONLY_AGENT_RE.search(kind):
                        last_write = n
                elif name == "Bash" and CHECK_RE.search(str(inp.get("command", ""))):
                    last_check = n
    if not is_claude:
        return False  # not a transcript this reads: decide on the git state alone
    return last_write < 0 or last_check > last_write


def main():
    if treestate is None:
        return
    try:
        data = json.load(sys.stdin)
    except Exception:
        data = {}
    active_key, reads_transcript, decision = DIALECTS[next((a for a in sys.argv[1:] if a in DIALECTS), "--claude")]
    if not isinstance(data, dict) or data.get(active_key) is True:
        return
    cwd = data.get("cwd") if isinstance(data.get("cwd"), str) else os.getcwd()
    root = treestate.repo_root(cwd)
    if not root or os.path.exists(os.path.join(root, "scripts", "agent", "stop-gate.sh")):
        return
    changed = treestate.changed_files(root)
    if not changed:
        return
    gitdir, tree = treestate.git_dir(root), treestate.tree_identity(root)
    if not gitdir or not tree:
        return
    if tree in treestate.recorded_trees(gitdir):
        return  # verify ran on exactly this tree; the agent has the result
    transcript = data.get("transcript_path")
    if reads_transcript and isinstance(transcript, str) and os.path.isfile(transcript) and transcript_says_skip(
            transcript, os.path.realpath(root), cwd):
        return
    asked = treestate.asked_path(gitdir)
    os.makedirs(os.path.dirname(asked), exist_ok=True)
    if os.path.isfile(asked) and tree in open(asked).read().split():
        return
    with open(asked, "a") as fh:
        fh.write(tree + "\n")

    names = ", ".join(changed[:5]) + (" and %d more" % (len(changed) - 5) if len(changed) > 5 else "")
    reason = ("%d changed code file(s) have no check on this exact tree (%s). Run "
              "`~/.agents/modules/verify/verify` and report its table. If verification does not apply "
              "here (the changes are not yours, or you are stopping to ask the user a question), say so "
              "in one line and finish." % (len(changed), names))
    print(json.dumps({"decision": decision, "reason": reason}))


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
