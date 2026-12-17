#!/usr/bin/env python3
"""~/.agents/modules/advisor/advisor-gate.py: keeps the main session to advising; workers write the code.

PreToolUse hook for Claude Code's file tools (Edit, Write, MultiEdit, NotebookEdit), with the hook
JSON on stdin. The session the user talks to is the advisor: it plans, briefs workers and checks
their diffs. It may still make a small code edit itself, within a budget per session: at most 1
distinct code file and at most 12 changed lines in total. An edit counts max(lines of old_string,
lines of new_string) for Edit, the sum of that over the edits for MultiEdit, the lines of content
for Write and the lines of new_source for NotebookEdit. An edit that fits is recorded and allowed
(exit 0, no output). One that would go over is not recorded and is denied: one JSON object on
stdout ({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", ...}})
and exit 0, which blocks the call and tells the model to delegate it to a worker.

It allows without counting when: the call comes from a subagent (the hook JSON has a non-empty
agent_id, which Claude Code sends only inside a subagent); the session is a delegated worker
(T3 Code's delegate_task starts a top-level session without agent_id: the first real user message
of its transcript, read from the first megabyte only, starts with `[T3 Code: the agent in T3 thread "`
and the first non-empty line after that header line (T3's own `Act as the ... sub-agent` line may come
first) is `Role: builder`, `Role: builder-fast` or `Role: builder-light`; a coordinator or reviewer role, or a missing, unreadable or broken transcript,
does not count); the environment has AGENTS_ADVISOR=off;
there is no session_id; the target is not code; or the project has opted out with a file
.agents/advisor-off, or has its own guard (scripts/agent/guard-bash.py, the marker guard.py
follows; an unrelated scripts/agent/ folder does not count), at its root: the git root, or outside
git the git root of the cwd, or the
cwd itself when that is not in a repository. Whether a file is code is treestate.is_code from the
verify module, on the repository-relative path inside git. Outside git it must also have a known
source extension (SOURCE_EXT), so scratch pages, settings.json and data files never count.

The budget lives in one JSON file per session in <tempdir>/agents-advisor/. Any internal error
allows (fail open), and so does a missing verify module.

Self-test: bash ~/.agents/modules/advisor/test.sh
To switch it off: ~/.agents/setup disable advisor
"""

import json
import os
import re
import sys
import tempfile

try:
    sys.dont_write_bytecode = True  # keep the module folders free of __pycache__
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.realpath(__file__))), "verify"))
    import treestate
except Exception:
    treestate = None

FILE_TOOLS = {"Edit", "Write", "MultiEdit", "NotebookEdit"}
MAX_FILES = 1
MAX_LINES = 12
SOURCE_EXT = {".py", ".js", ".mjs", ".cjs", ".ts", ".tsx", ".jsx", ".sh", ".bash", ".zsh", ".go", ".rs",
              ".java", ".kt", ".kts", ".swift", ".rb", ".php", ".c", ".h", ".cc", ".cpp", ".hpp", ".cs",
              ".m", ".mm", ".scala", ".lua", ".pl", ".sql", ".vue", ".svelte", ".dart"}
T3_HEADER = '[T3 Code: the agent in T3 thread "'
WORKER_ROLE = re.compile(r"Role: builder(-fast|-light)?([. ]|$)")
T3_ACT = re.compile(r"Act as the [a-z -]+ sub-agent for this task\.$")
STATE_DIR = os.path.join(tempfile.gettempdir(), "agents-advisor")


def count(text):
    return len(text.splitlines()) if isinstance(text, str) else 0


def edit_lines(tool, inp):
    if tool == "Edit":
        return max(count(inp.get("old_string")), count(inp.get("new_string")))
    if tool == "MultiEdit":
        edits = inp.get("edits") if isinstance(inp.get("edits"), list) else []
        return sum(edit_lines("Edit", e) for e in edits if isinstance(e, dict))
    if tool == "Write":
        return count(inp.get("content"))
    return count(inp.get("new_source"))


def existing_dir(path):
    d = os.path.dirname(path)
    while d and not os.path.isdir(d) and d != os.path.dirname(d):
        d = os.path.dirname(d)
    return d or "/"


def classify(target, cwd):
    """(is code, name to show, folder that may hold .agents/advisor-off)."""
    root = treestate.repo_root(existing_dir(target))
    if root:
        rel = os.path.relpath(target, os.path.realpath(root))
        if not rel.startswith(".."):
            return treestate.is_code(rel), rel, root
    base = os.path.basename(target)
    code = os.path.splitext(base)[1].lower() in SOURCE_EXT and treestate.is_code(base)
    return code, base, treestate.repo_root(existing_dir(os.path.join(cwd, "x"))) or cwd


def message_text(entry):
    content = entry.get("message", {}).get("content")
    if isinstance(content, list):
        content = "\n".join(c.get("text", "") for c in content if isinstance(c, dict) and c.get("type") == "text")
    return content if isinstance(content, str) else ""


def is_worker(transcript):
    """True when the first real user message is a T3 Code delegation that names a builder role."""
    try:
        with open(transcript, encoding="utf-8", errors="replace") as fh:
            head = fh.read(1 << 20)  # only the start: a transcript can be tens of megabytes
        for line in head.splitlines():
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            if isinstance(entry, dict) and entry.get("type") == "user" and not entry.get("isMeta"):
                lines = message_text(entry).splitlines()
                rest = [x.strip() for x in lines[1:] if x.strip()]
                if rest and T3_ACT.match(rest[0]):
                    rest = rest[1:]
                return bool(lines and rest and lines[0].startswith(T3_HEADER) and WORKER_ROLE.match(rest[0]))
    except Exception:
        pass
    return False


def state_path(session):
    return os.path.join(STATE_DIR, re.sub(r"[^A-Za-z0-9_.-]", "_", session)[:120] + ".json")


def load(path):
    try:
        with open(path) as fh:
            data = json.load(fh)
        files, lines = data.get("files"), data.get("lines")
        if isinstance(files, list) and isinstance(lines, int):
            return files, lines
    except Exception:
        pass
    return [], 0


def save(path, files, lines):
    # shortcut: two edits racing in one session may lose one count; fine for a seat belt.
    os.makedirs(STATE_DIR, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=STATE_DIR, prefix=".tmp")
    with os.fdopen(fd, "w") as fh:
        json.dump({"files": files, "lines": lines}, fh)
    os.replace(tmp, path)


def reason(name, files, lines):
    return (
        "You are the advisor in this session: code beyond a few lines in one file is written by a worker. "
        "This edit to %s would bring your own code edits this session to %d changed line(s) in %d code file(s); "
        "your budget is %d file and %d lines. Delegate it with the Agent tool to builder-light (Haiku, mechanical "
        "edits), builder-fast (Sonnet, work inside one area) or builder (Opus, cross-module or risky work); in "
        "T3 Code a background worker is started with delegate_task and a brief whose first line is "
        "`Role: builder-fast` (or the role that fits). Pass the effort (and the model, where the worker sheet names one) from the "
        "worker sheet, with a brief that gives the goal, the files owned, the check to pass and what not to touch; then read the worker's diff and verify it yourself. Do not make "
        "this edit another way (shell, sed, heredoc). If the user asked you in this session to write the code "
        "yourself, tell them the gate stopped you and that it is switched off for a session with the environment "
        "variable AGENTS_ADVISOR=off, for a project with a .agents/advisor-off file, or everywhere with "
        "`~/.agents/setup disable advisor`; never create that file yourself."
        % (name, lines, len(files), MAX_FILES, MAX_LINES))


def main():
    if treestate is None or os.environ.get("AGENTS_ADVISOR", "").strip().lower() == "off":
        return 0
    data = json.load(sys.stdin)
    if not isinstance(data, dict) or data.get("agent_id") or data.get("tool_name") not in FILE_TOOLS:
        return 0
    session = data.get("session_id")
    inp = data.get("tool_input") if isinstance(data.get("tool_input"), dict) else {}
    path = inp.get("file_path") or inp.get("notebook_path")
    if not isinstance(session, str) or not session or not isinstance(path, str) or not path:
        return 0
    cwd = data.get("cwd") if isinstance(data.get("cwd"), str) else os.getcwd()
    target = os.path.realpath(os.path.join(cwd, os.path.expanduser(path)))
    code, name, root = classify(target, cwd)
    if not code or os.path.exists(os.path.join(root, ".agents", "advisor-off")) \
            or os.path.isfile(os.path.join(root, "scripts", "agent", "guard-bash.py")):
        return 0
    if is_worker(data.get("transcript_path")):
        return 0
    spath = state_path(session)
    files, lines = load(spath)
    files = files if target in files else files + [target]
    lines += edit_lines(data["tool_name"], inp)
    if len(files) <= MAX_FILES and lines <= MAX_LINES:
        # shortcut: the budget is charged here at PreToolUse, so an edit that later fails or is rejected
        # still counts; upgrade by recording in a PostToolUse hook if that bites.
        save(spath, files, lines)
        return 0
    sys.stdout.write(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse", "permissionDecision": "deny",
        "permissionDecisionReason": reason(name, files, lines)}}) + "\n")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        sys.exit(0)
