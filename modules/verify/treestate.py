"""~/.agents/modules/verify/treestate.py: the facts `verify` and `stop-gate.py` share.

This is a library, not a command. It decides what counts as a code file, lists the changed code
files of a git work tree, computes the tree's identity (a hash that stays the same while nothing
that matters changes) and says where the verify record and the "asked once" file live. Both scripts
import it, so each fact has one owner.

The identity is built from HEAD and the path, size and modification time of every changed code
file (tracked files that differ from HEAD, and untracked files that are not ignored). Docs and the
caches a check leaves behind (node_modules, .pytest_cache, __pycache__ and the like) are not code
files, so editing a README or running the checks does not change the identity.

Every git call has a timeout and returns None when git fails. To switch the module off, run
`~/.agents/setup disable verify`.
"""

import hashlib
import json
import os
import subprocess
import tempfile

GIT_TIMEOUT = 8

NOT_CODE_EXT = (".md", ".mdx", ".txt", ".rst", ".adoc", ".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg",
                ".ico", ".pdf", ".mp4", ".mov", ".zip", ".log", ".ds_store")
# Only at the top of the repository.
NOT_CODE_DIRS = ("docs/", ".claude/", ".agents/", ".codex/", ".github/")
# At any depth: generated or vendored folders that checks write into.
NOT_CODE_ANYWHERE = {"node_modules", ".venv", "venv", "dist", "build", "coverage", "target", "__pycache__",
                     ".pytest_cache", ".mypy_cache", ".ruff_cache", ".next", ".turbo"}


def git(cwd, *args):
    """Run git in cwd. Returns its output, or None when it fails, times out or cannot start."""
    try:
        r = subprocess.run(["git", "-C", cwd] + list(args), capture_output=True, encoding="utf-8",
                           errors="replace", timeout=GIT_TIMEOUT,
                           env=dict(os.environ, GIT_OPTIONAL_LOCKS="0"))
    except (OSError, subprocess.SubprocessError):
        return None
    return r.stdout if r.returncode == 0 else None


def repo_root(cwd):
    """The git top-level folder of cwd, or None outside a repository."""
    return (git(cwd, "rev-parse", "--show-toplevel") or "").strip() or None


def git_dir(root):
    """The absolute git directory of the repository at root, or None."""
    return (git(root, "rev-parse", "--absolute-git-dir") or "").strip() or None


def is_code(path):
    """True for a repository-relative path (with / separators) that is code, not docs, media, logs or generated."""
    if path.lower().endswith(NOT_CODE_EXT) or path.startswith(NOT_CODE_DIRS):
        return False
    return not NOT_CODE_ANYWHERE.intersection(path.split("/")[:-1])


def _base(root):
    """HEAD, or the empty tree in a repository with no commit yet."""
    return (git(root, "rev-parse", "--verify", "-q", "HEAD")
            or git(root, "hash-object", "-t", "tree", "/dev/null") or "HEAD").strip()


def _untracked(root):
    out = git(root, "ls-files", "--others", "--exclude-standard", "-z")
    return None if out is None else [p for p in out.split("\0") if p]


def _changed(root, base):
    """Sorted code files with an uncommitted change, or None when git could not say."""
    diff = git(root, "diff", "--name-only", "--no-renames", "-z", base, "--")
    untracked = _untracked(root)
    if diff is None or untracked is None:
        return None
    return sorted(p for p in set(diff.split("\0")) | set(untracked) if p and is_code(p))


def changed_files(root):
    """Sorted code files with an uncommitted change: tracked ones that differ from HEAD, and untracked ones."""
    return _changed(root, _base(root)) or []


def tree_identity(root):
    """A hash of the tree's state, or None when git could not say."""
    base = _base(root)
    changed = _changed(root, base)
    if changed is None:
        return None
    h = hashlib.sha256()
    h.update((base + "\n").encode("utf-8", "replace"))
    for p in changed:
        try:
            st = os.lstat(os.path.join(root, p))
            state = "%d %d" % (st.st_size, st.st_mtime_ns)
        except OSError:
            state = "gone"
        h.update(("%s %s\n" % (p, state)).encode("utf-8", "replace"))
    return h.hexdigest()


def _agent_dir(gitdir):
    return os.path.join(gitdir, "agent-global")


def record_path(gitdir):
    """Where `verify` leaves the result of its last run."""
    return os.path.join(_agent_dir(gitdir), "verify.json")


def asked_path(gitdir):
    """Where the stop gate remembers the trees it has already asked about."""
    return os.path.join(_agent_dir(gitdir), "stop-asked")


def write_record(gitdir, record):
    """Write the record by writing a temp file in the same folder and renaming it."""
    path = record_path(gitdir)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix="verify.json.tmp")
    try:
        with os.fdopen(fd, "w") as fh:
            json.dump(record, fh, indent=2)
            fh.write("\n")
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def recorded_trees(gitdir):
    """The tree identities the last `verify` run covers: the tree it started on and the tree it left."""
    try:
        with open(record_path(gitdir), encoding="utf-8") as fh:
            record = json.load(fh)
        return {t for t in (record.get("tree"), record.get("tree_after")) if isinstance(t, str)}
    except (OSError, ValueError, AttributeError):
        return set()
