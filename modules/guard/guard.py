#!/usr/bin/env python3
"""~/.agents/modules/guard/guard.py: refuses, or asks the human about, shell commands the agreement forbids.

PreToolUse hook for the shell tool, in Claude Code (settings.json) and in Codex (hooks.json, with
--codex). Both send JSON on stdin with {"tool_input": {"command": "..."}, "cwd": "..."}; the
command may be a list of words. Claude Code's Read tool ({"tool_name": "Read", "tool_input":
{"file_path": "..."}}) is checked too, for secret files only; any other tool without a command is
allowed. Exit 0 with no output allows the command. A refusal prints the
reason on stderr and exits 2; both tools then block the call and show the reason to the model. An
ask prints one JSON object on stdout ({"hookSpecificOutput": {"hookEventName": "PreToolUse",
"permissionDecision": "ask", ...}}) and exits 0; the tool then asks the human. Codex cannot ask, so
with --codex an ask becomes a refusal that tells the agent to stop and ask the user. A refusal on
any command of the line wins over an ask on another.

Built in (always on, not data): a force-push or a deletion aimed at a shared branch, skipping git
hooks (--no-verify, commit -n, HUSKY=0 git ..., core.hooksPath), and rm -rf of the home folder, its
parent or /. Every simple command on the line is checked (after `cd`, `&&`, `bash -c`, wrappers
like sudo and env), so `cd infra && terraform apply` is seen.

Rules are data, in two files with the same keys. rules.json sits beside this script; a project adds
its own in the nearest .agents/guard.json, looked for from the cwd upward and stopping at the first
folder that has a .git entry (the home folder's own ~/.agents is never read as a project). A project
file only adds: it cannot remove or weaken anything. A missing, unreadable or malformed file, or a
malformed rule in a good file, is ignored; the built-ins always stay.
  "shared_branches": branch names that may not be force-pushed or deleted.
  "refuse": rules; a match refuses.
  "ask": rules; a match makes the tool ask the human.
  "secrets": globs for secret files; printing one with cat, grep, head and the like, or opening it
             with the Read tool, is refused (rule 1 of the agreement). The default globs (.env, keys,
             .netrc ...) live in rules.json, so every repository is covered without a project file;
             a project adds its own. A name ending in .example, .sample, .template or .dist never
             matches. Loading a secret into a command (source .env) is not printing it and is allowed.
A rule is {"cmd": "terraform", "args": ["apply"], "unless": ["--dry-run"], "why": "..."}: a simple
command with that name (after wrappers and package runners such as npx or pnpm exec) whose
arguments contain every "args" word, in order; any "unless" word among the arguments stops the
match. Or {"run": "scripts/server/*", "why": "..."}: the command word is a path, or the first
non-flag argument of a shell or interpreter is, and that file, relative to the project root,
matches the glob. Reading the file is not running it.

It is a seat belt against mistakes, not a sandbox: a command hidden in a variable, a script or
$(...) is not seen. Anything it cannot parse is allowed, and any internal error allows (fail open).
It steps aside when an ancestor of the cwd or CLAUDE_PROJECT_DIR has scripts/agent/guard-bash.py.

Self-test: sh ~/.agents/modules/guard/test.sh
To switch it off: ~/.agents/setup disable guard
"""

import fnmatch
import json
import os
import re
import shlex
import subprocess
import sys

HOME = os.path.expanduser("~")
AGREEMENT = "~/.agents/modules/agreement/AGENTS.md"
TAIL = " Do not look for another way to run this; tell the user what you wanted to run and why."
# Used only when rules.json cannot be read; rules.json is the normal source.
DEFAULT_SHARED = {"main", "master", "develop", "development", "production", "prod", "release", "staging", "trunk"}
SEPARATORS = {"&&", "||", ";", "|", "&", "(", ")", ";;", "|&"}
WRAPPERS = {"sudo", "env", "command", "exec", "time", "nohup", "nice", "caffeinate"}
SHELLS = {"bash", "sh", "zsh", "dash"}
INTERPRETERS = SHELLS | {"python", "python3", "node", "ruby", "perl", "deno", "bun"}
RUNNERS = [("npx",), ("pnpm", "exec"), ("pnpm", "dlx"), ("pnpm",), ("yarn", "exec"), ("yarn", "dlx"), ("yarn",),
           ("bun", "x"), ("bun",), ("bunx",), ("npm", "exec"), ("uvx",), ("uv", "run"), ("poetry", "run"),
           ("pipx", "run")]
SECRET_READERS = set("cat less more head tail bat batcat nl tac strings xxd od hexdump base64 grep rg egrep fgrep "
                     "awk sed cut sort uniq diff open code vim vi nano".split())
GREPLIKE = {"grep", "rg", "egrep", "fgrep"}
PATTERN_FLAGS = {"-e", "-f", "--regexp", "--file"}
TEMPLATE_SUFFIXES = (".example", ".sample", ".template", ".dist")
ASSIGN_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
HEREDOC_RE = re.compile(r"(?<!<)<<-?\s*(?:(['\"])([^'\"\n]+)\1|\\?([A-Za-z_][A-Za-z0-9_.-]*))")
NEWLINE = "\x1f"  # stands for a line break while the command is split into words
OPERATOR_CHARS = set("();&|")
GIT_GLOBAL_WITH_ARG = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path"}
PUSH_OPTS_WITH_ARG = {"-o", "--push-option", "--repo", "--receive-pack", "--exec"}
# In `git commit -xyz`, these letters take the rest of the word as their value.
COMMIT_VALUE_FLAGS = set("mFCctSu")


class Refuse(Exception):
    def __init__(self, message, rule="2 or 3"):
        super().__init__(message)
        self.rule = rule


class Rules:
    """What the data files add up to: shared branches, and (item, project root) pairs."""

    def __init__(self):
        self.shared = set()
        self.refuse, self.ask, self.secrets = [], [], []
        self.asks = []  # descriptions of the ask rules that matched, filled while checking

    def add(self, data, root):
        for key, dest in (("refuse", self.refuse), ("ask", self.ask)):
            dest += [(r, root) for r in as_list(data.get(key)) if valid_rule(r)]
        self.secrets += [(g, root) for g in as_list(data.get("secrets")) if isinstance(g, str) and g]
        self.shared |= {b for b in as_list(data.get("shared_branches")) if isinstance(b, str) and b}


def as_list(value):
    return value if isinstance(value, list) else []


def is_str_list(value):
    return isinstance(value, list) and all(isinstance(v, str) for v in value)


def strip_heredocs(text):
    """Drops here-document bodies so text being written to a file is not read as commands."""
    out, lines, i = [], text.split("\n"), 0
    while i < len(lines):
        line = lines[i]
        out.append(line)
        i += 1
        for m in HEREDOC_RE.finditer(line):
            while i < len(lines):
                cur = lines[i].strip()
                i += 1
                if cur == (m.group(2) or m.group(3)):
                    break
    return "\n".join(out)


def simple_commands(text):
    text = strip_heredocs(text.replace("\\\n", " ")).replace("\n", " %s " % NEWLINE)
    lex = shlex.shlex(text, posix=True, punctuation_chars=True)
    lex.whitespace_split = True
    lex.commenters = ""  # shlex would start a comment inside a word; a shell does not
    cur, in_comment = [], False
    for tok in lex:
        if tok == NEWLINE:
            in_comment = False
        elif in_comment:
            continue
        elif tok.startswith("#"):
            in_comment = True
        elif not (tok in SEPARATORS or set(tok) <= OPERATOR_CHARS):
            cur.append(tok)
            continue
        if cur:
            yield cur
        cur = []
    if cur:
        yield cur


def strip_redirects(argv):
    """Drops shell redirections (2>&1, > file) so they are not read as arguments. The file after a
    plain < stays: the command reads it, so it counts as an argument."""
    out, skip = [], False
    for tok in argv:
        if skip:
            skip = False
        elif set(tok) <= set("<>&|") and ("<" in tok or ">" in tok):
            if out and out[-1].isdigit():  # the file descriptor in front of the operator
                out.pop()
            skip = tok != "<"  # the word after an output operator is its target
        else:
            out.append(tok)
    return out


def expand(path, cwd):
    """The absolute form of a path, or None for a relative path when the folder is not known."""
    p = os.path.expanduser(re.sub(r"^\$\{?HOME\}?", HOME, path))
    if not os.path.isabs(p) and cwd is None:
        return None
    return os.path.normpath(os.path.join(cwd or "/", p))


def current_branch(cwd):
    if cwd is None:
        return ""
    try:
        r = subprocess.run(["git", "-C", cwd, "symbolic-ref", "--short", "-q", "HEAD"],
                           capture_output=True, text=True, timeout=3)
        return r.stdout.strip()
    except Exception:
        return ""


def check_push(rest, cwd, shared):
    force = delete = False
    words, i = [], 0
    while i < len(rest):
        a = rest[i]
        i += 1
        if a in PUSH_OPTS_WITH_ARG:
            i += 1
        elif a in ("--force", "--mirror", "--force-if-includes") or a.startswith("--force-with-lease"):
            force = True
        elif a == "--delete":
            delete = True
        elif a.startswith("--"):
            pass
        elif a.startswith("-") and len(a) > 1:
            force = force or "f" in a
            delete = delete or "d" in a
        else:
            words.append(a)
    refspecs = words[1:]
    for spec in refspecs:
        plus = spec.startswith("+")
        dst = spec.lstrip("+").rsplit(":", 1)[-1]
        if dst.startswith("refs/heads/"):
            dst = dst[len("refs/heads/"):]
        if dst in ("HEAD", "@"):
            dst = current_branch(cwd) or dst
        if dst in shared and (force or plus):
            raise Refuse("a force-push to the shared branch '%s'" % dst)
        if dst in shared and (delete or spec.lstrip("+").startswith(":")):
            raise Refuse("deleting the shared branch '%s' on the remote" % dst)
    if force and not refspecs and "--tags" not in rest:
        branch = current_branch(cwd)
        if branch in shared:
            raise Refuse("a force-push of the shared branch '%s'" % branch)


def check_git(args, cwd, husky_off, shared):
    i = 0
    while i < len(args) and args[i].startswith("-"):
        if args[i] == "-c" and i + 1 < len(args) and args[i + 1].lower().startswith("core.hookspath"):
            raise Refuse("pointing git at another hooks folder (core.hooksPath)")
        if args[i] == "-C" and i + 1 < len(args):
            cwd = expand(args[i + 1], cwd)
        i += 2 if args[i] in GIT_GLOBAL_WITH_ARG else 1
    if i >= len(args):
        return
    sub, rest = args[i], args[i + 1:]
    if sub in ("commit", "push", "merge", "rebase", "cherry-pick", "revert", "am"):
        if husky_off:
            raise Refuse("skipping the git hooks (HUSKY=0)")
        if "--no-verify" in rest:
            raise Refuse("skipping the git hooks (--no-verify)")
    if sub == "commit":
        for a in rest:
            if not re.match(r"^-[A-Za-z]+$", a):
                continue
            for ch in a[1:]:
                if ch in COMMIT_VALUE_FLAGS:
                    break
                if ch == "n":
                    raise Refuse("skipping the commit hooks (git commit -n)")
    if sub == "push":
        check_push(rest, cwd, shared)


def check_rm(args, cwd):
    flags = "".join(a[1:] for a in args if a.startswith("-") and not a.startswith("--"))
    recursive = "r" in flags or "R" in flags or "--recursive" in args
    forced = "f" in flags or "--force" in args
    if not (recursive and forced):
        return
    for a in args:
        if a.startswith("-"):
            continue
        target = expand("." if a == "*" else a[:-1] if a.endswith("/*") else a, cwd)
        if target in ("/", HOME, os.path.dirname(HOME)):
            raise Refuse("rm -rf of '%s'" % a)


# ---- data rules: one matcher per rule form, one table ----

def variants(argv, depth=0):
    """(name, args) of the command, then of what a package runner (npx, pnpm exec, uv run...) runs."""
    head = [os.path.basename(argv[0])] + argv[1:]
    yield head[0], head[1:]
    if depth < 3:
        for prefix in RUNNERS:
            if tuple(head[:len(prefix)]) == prefix:
                rest = head[len(prefix):]
                while rest and rest[0].startswith("-"):
                    rest = rest[1:]
                if rest:
                    yield from variants(rest, depth + 1)


def in_order(needles, words):
    it = iter(words)
    return all(n in it for n in needles)


def rel_to_root(word, cwd, root):
    """The path word relative to the project root, or None when it is unknown or outside it."""
    p = expand(word, cwd)
    if p is None:
        return None
    rel = os.path.relpath(p, root)
    return None if rel == ".." or rel.startswith("../") else rel


def match_cmd(value, rule, argv, cwd, root):
    return any(name == value and in_order(rule.get("args", []), args) and not set(rule.get("unless", [])) & set(args)
               for name, args in variants(argv))


def match_run(value, rule, argv, cwd, root):
    targets = [argv[0]] if "/" in argv[0] else []
    if os.path.basename(argv[0]) in INTERPRETERS and "-c" not in argv:  # -c scripts are checked as lines
        targets += [a for a in argv[1:] if not a.startswith("-")][:1]
    rels = [rel_to_root(t, cwd, root) for t in targets]
    return any(r is not None and fnmatch.fnmatch(r, value) for r in rels)


RULE_FORMS = {"cmd": match_cmd, "run": match_run}


def valid_rule(rule):
    forms = [k for k in RULE_FORMS if isinstance(rule, dict) and k in rule]
    return (len(forms) == 1 and isinstance(rule[forms[0]], str) and bool(rule[forms[0]])
            and is_str_list(rule.get("args", [])) and is_str_list(rule.get("unless", []))
            and isinstance(rule.get("why", ""), str))


def rule_matches(rule, argv, cwd, root):
    return any(fn(rule[key], rule, argv, cwd, root) for key, fn in RULE_FORMS.items() if key in rule)


def describe(argv, rule):
    why = rule.get("why", "").strip().rstrip(".")
    return "'%s'%s" % (" ".join(argv)[:100], " (%s)" % why if why else "")


def secret_hit(word, cwd, root, glob):
    base = os.path.basename(word)
    if base.endswith(TEMPLATE_SUFFIXES):
        return False
    rel = rel_to_root(word, cwd, root)
    return fnmatch.fnmatch(base, glob) or (rel is not None and fnmatch.fnmatch(rel, glob))


def check_secret_file(word, cwd, ctx, verb):
    for glob, root in ctx.secrets:
        if secret_hit(word, cwd, root, glob):
            raise Refuse("%s the secret file '%s' (matches '%s')" % (verb, word, glob), rule="1")


def check_secrets(argv, cwd, ctx):
    name = os.path.basename(argv[0])
    if not ctx.secrets or name not in SECRET_READERS:
        return
    words = [a for a in argv[1:] if not a.startswith("-")]
    if name in GREPLIKE and not PATTERN_FLAGS & set(argv[1:]):
        words = words[1:]  # the first word is the pattern, not a file
    for word in words:
        check_secret_file(word, cwd, ctx, "printing")


def check_rules(argv, cwd, ctx):
    for rule, root in ctx.refuse:
        if rule_matches(rule, argv, cwd, root):
            raise Refuse("the command %s" % describe(argv, rule))
    check_secrets(argv, cwd, ctx)
    for rule, root in ctx.ask:
        if rule_matches(rule, argv, cwd, root):
            item = describe(argv, rule)
            if item not in ctx.asks:
                ctx.asks.append(item)


def check_line(text, cwd, ctx, depth=0):
    for argv in simple_commands(text):
        husky_off = False
        while argv and (ASSIGN_RE.match(argv[0]) or os.path.basename(argv[0]) in WRAPPERS
                        or (argv[0].startswith("-") and len(argv) > 1)):
            husky_off = husky_off or argv[0] in ("HUSKY=0", "HUSKY=false")
            argv = argv[1:]
        argv = strip_redirects(argv)
        if not argv:
            continue
        name, args = os.path.basename(argv[0]), argv[1:]
        if name in ("cd", "pushd", "popd"):
            known = name != "popd" and args and not re.match(r"^(-|.*[$`*?])", args[0])
            cwd = expand(args[0], cwd) if known else HOME if name == "cd" and not args else None
        elif name == "git":
            check_git(args, cwd, husky_off, ctx.shared)
        elif name == "rm":
            check_rm(args, cwd)
        elif name in SHELLS and "-c" in args and depth < 3:
            script = args[args.index("-c") + 1:args.index("-c") + 2]
            if script:
                check_line(script[0], cwd, ctx, depth + 1)
        check_rules(argv, cwd, ctx)


# ---- loading ----

def ancestors(d):
    while True:
        yield d
        parent = os.path.dirname(d)
        if parent == d:
            return
        d = parent


def read_json(path):
    try:
        with open(path) as f:
            data = json.load(f)
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def project_dir(cwd):
    """The nearest folder with .agents/guard.json, looking up to and including the first with a .git."""
    for d in ancestors(cwd):
        if d != HOME and os.path.isfile(os.path.join(d, ".agents", "guard.json")):
            return d
        if os.path.exists(os.path.join(d, ".git")):
            return None
    return None


def load_rules(cwd):
    cwd = os.path.abspath(cwd)
    ctx = Rules()
    git_root = next((d for d in ancestors(cwd) if os.path.exists(os.path.join(d, ".git"))), cwd)
    ctx.add(read_json(os.path.join(os.path.dirname(os.path.realpath(__file__)), "rules.json")), git_root)
    ctx.shared = ctx.shared or set(DEFAULT_SHARED)
    proj = project_dir(cwd)
    if proj:
        ctx.add(read_json(os.path.join(proj, ".agents", "guard.json")), proj)
    return ctx


def has_project_guard(start):
    d = start
    while d and d != os.path.dirname(d):
        if os.path.isfile(os.path.join(d, "scripts", "agent", "guard-bash.py")):
            return True
        d = os.path.dirname(d)
    return False


def main():
    data = json.load(sys.stdin)
    if not isinstance(data, dict):
        return 0
    tool_input = data.get("tool_input") if isinstance(data.get("tool_input"), dict) else {}
    command = tool_input.get("command", data.get("command"))
    if isinstance(command, list):
        command = shlex.join(str(c) for c in command)
    read = tool_input.get("file_path") if data.get("tool_name") == "Read" else None
    read = read if isinstance(read, str) and read else None
    if not read and (not isinstance(command, str) or not command.strip()):
        return 0
    cwd = data.get("cwd") if isinstance(data.get("cwd"), str) else os.getcwd()
    if has_project_guard(os.environ.get("CLAUDE_PROJECT_DIR") or cwd) or has_project_guard(cwd):
        return 0
    try:
        ctx = load_rules(cwd)
    except Exception:  # the built-ins must survive a broken rules file
        ctx = Rules()
        ctx.shared = set(DEFAULT_SHARED)
    try:
        if read:
            check_secret_file(read, cwd, ctx, "reading")
        else:
            check_line(command, cwd, ctx)
    except Refuse as r:
        sys.stderr.write("Refused by the working agreement (rule %s in %s): %s.%s\n" % (r.rule, AGREEMENT, r, TAIL))
        return 2
    if not ctx.asks:
        return 0
    what = "; ".join(ctx.asks)
    if "--codex" in sys.argv[1:]:
        sys.stderr.write("Refused by the working agreement (rule 3 in %s): %s needs the user's approval and this tool "
                         "cannot ask. Stop and ask the user to run the command or to confirm it. Do not look for "
                         "another way to run it.\n" % (AGREEMENT, what))
        return 2
    reason = "The working agreement (rule 3 in %s) asks the human before this runs: %s." % (AGREEMENT, what)
    sys.stdout.write(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "ask",
                                                        "permissionDecisionReason": reason}}) + "\n")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        sys.exit(0)
