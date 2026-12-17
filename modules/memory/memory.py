#!/usr/bin/env python3
"""modules/memory/memory.py: one memory folder per project, shared by every Claude Code account.

  memory.py link              merge each project's memory folders into ~/.agents/memory/<slug>/ and
                              make every claude profile's projects/<slug>/memory a link to it
  memory.py hook [--codex|--agy]
                              SessionStart hook: where the shared memory is, the NOW note of this
                              branch, and the last session of another account
  memory.py now               path of this branch's NOW note, and the facts to copy into it
  memory.py last [-n N] [--all]
                              the last requests and report of earlier sessions of this project

Everything takes the home folder from $HOME and the profiles from ~/.agents/profiles.json. Standard
library only. The hook never fails: on any error it prints nothing.
"""
import datetime
import fcntl
import filecmp
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import time

HOME = os.environ.get("HOME") or os.path.expanduser("~")
STORE = os.path.normpath(os.path.join(HOME, ".agents", "memory"))
J = os.path.join


# ---- shared helpers --------------------------------------------------------------------------

def slug(path):
    return re.sub(r"[^A-Za-z0-9]", "-", path)


def eligible(s):
    h = slug(HOME)
    return len(s) <= 180 and (s == h or (s.startswith(h + "-") and not s.startswith(h + "--")))


def profiles(kind):
    try:
        with open(J(HOME, ".agents", "profiles.json"), encoding="utf-8") as fh:
            entries = json.load(fh)["profiles"]
    except (OSError, ValueError, KeyError):
        return []
    dirs = [HOME + p["dir"][1:] if p["dir"].startswith("~/") else p["dir"]
            for p in entries if p.get("kind") == kind]
    return [d for d in dirs if os.path.isdir(d)]


def git(cwd, *args):
    try:
        r = subprocess.run(["git", "-C", cwd] + list(args), stdout=subprocess.PIPE,
                           stderr=subprocess.DEVNULL, universal_newlines=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return None
    return r.stdout.rstrip("\n") if r.returncode == 0 else None


def worktrees(cwd):
    """Paths of the repository's worktrees, the main checkout first; just cwd outside git."""
    out = git(cwd, "worktree", "list", "--porcelain") or ""
    paths = [ln[9:] for ln in out.splitlines() if ln.startswith("worktree ")]
    return paths or [cwd]


def branch(cwd):
    b = git(cwd, "symbolic-ref", "--short", "-q", "HEAD")
    if b:
        return b
    return "detached" if git(cwd, "rev-parse", "--git-dir") is not None else "main"


def safe(name):
    return re.sub(r"[^A-Za-z0-9._-]", "-", name)


def account(codex=False):
    d = (os.environ.get("CODEX_HOME") or os.environ.get("CLAUDE_CONFIG_DIR")) if codex else \
        (os.environ.get("CLAUDE_CONFIG_DIR") or os.environ.get("CODEX_HOME"))
    return os.path.basename(d.rstrip("/")) if d else (".codex" if codex else ".claude")


def age(t):
    s = max(0, time.time() - t)
    if s < 3600:
        return "%dm" % max(1, s // 60)
    return "%dh" % (s // 3600) if s < 172800 else "%dd" % (s // 86400)


# ---- link ------------------------------------------------------------------------------------

def has_files(d):
    return any(files for _, _, files in os.walk(d))


def copy(src, dst):
    """Copy src over dst through a temporary file in dst's folder; keeps the mtime."""
    tmp = J(os.path.dirname(dst), ".tmp-memory-%d" % os.getpid())
    try:
        shutil.copy2(src, tmp)
        os.replace(tmp, dst)
    except BaseException:
        if os.path.lexists(tmp):
            os.unlink(tmp)
        raise


def read(path):
    with open(path, encoding="utf-8", errors="surrogateescape") as fh:
        return fh.read()


def merge_lines(src, dst):
    """MEMORY.md: keep dst's lines, append src's lines that dst lacks, in order."""
    have = {ln.rstrip() for ln in read(dst).splitlines()}
    add = []
    for ln in read(src).splitlines():
        if ln.strip() and ln.rstrip() not in have:
            have.add(ln.rstrip())
            add.append(ln.rstrip())
    if not add:
        return 0
    text = read(dst)
    text += ("" if text.endswith("\n") or not text else "\n") + "\n".join(add) + "\n"
    tmp = J(os.path.dirname(dst), ".tmp-memory-%d" % os.getpid())
    with open(tmp, "w", encoding="utf-8", errors="surrogateescape") as fh:
        fh.write(text)
    t = max(os.stat(src).st_mtime, os.stat(dst).st_mtime)
    os.utime(tmp, (t, t))
    os.replace(tmp, dst)
    return 1


def keep_older(old, folder, name, who, out, label):
    """Save the file `old` beside the winner as <stem>.older-<who><ext>; True when it did."""
    stem, ext = os.path.splitext(name)
    for have in os.listdir(folder):
        if have.startswith(stem + ".older-") and have.endswith(ext) and filecmp.cmp(J(folder, have), old, shallow=False):
            return False
    i = 1
    while True:
        n = "%s.older-%s%s%s" % (stem, who, "" if i == 1 else "-%d" % i, ext)
        p = J(folder, n)
        if not os.path.lexists(p):
            copy(old, p)
            out.append("CONFLICT %s and %s: the newer keeps the name" % (label, J(os.path.dirname(label), n)))
            return True
        if filecmp.cmp(p, old, shallow=False):
            return False
        i += 1


def merge(src, dst, who, label, out):
    """Merge the files of folder src into folder dst; returns how many files changed."""
    os.makedirs(dst, exist_ok=True)
    n = 0
    for name in sorted(os.listdir(src)):
        s, d, lab = J(src, name), J(dst, name), J(label, name)
        if os.path.islink(s):
            line = "SKIPPED symlink %s (not copied)" % lab
            if line not in out:
                out.append(line)
            continue
        if os.path.isdir(s):
            if os.path.lexists(d) and not os.path.isdir(d):
                raise OSError("%s is a file in the store" % lab)
            n += merge(s, d, who, lab, out)
        elif not os.path.isfile(s):
            continue
        elif not os.path.lexists(d):
            copy(s, d)
            n += 1
        elif filecmp.cmp(s, d, shallow=False):
            continue
        elif name == "MEMORY.md":
            n += merge_lines(s, d)
        elif os.stat(s).st_mtime > os.stat(d).st_mtime:
            n += keep_older(d, dst, name, who, out, lab)
            copy(s, d)
            n += 1
        else:
            n += keep_older(s, dst, name, who, out, lab)
    return n


def alias_target(target, pdirs):
    """The slug of another project's memory folder (in some profile) that `target` names, or None."""
    t = os.path.normpath(target)
    if os.path.basename(t) != "memory":
        return None
    proj = os.path.dirname(os.path.dirname(t))
    return os.path.basename(os.path.dirname(t)) if proj in [J(p, "projects") for p in pdirs] else None


def replace_link(path, target):
    tmp = path + ".tmp-link"
    if os.path.lexists(tmp):
        os.unlink(tmp)
    os.symlink(target, tmp)
    os.replace(tmp, path)


def link_slug(sl, pdirs, out, seen):
    if sl in seen:
        return
    seen.add(sl)
    store = J(STORE, sl)
    state, alias = {}, None  # state: profile dir -> real | redirect | missing | ours
    for pd in pdirs:
        m = J(pd, "projects", sl, "memory")
        name = os.path.basename(pd)
        if os.path.islink(m):
            t = os.readlink(m)
            t = t if os.path.isabs(t) else J(os.path.dirname(m), t)
            other = alias_target(t, pdirs)
            if os.path.normpath(t) == store:
                state[pd] = "ours"
            elif other and other != sl and eligible(other):
                alias, state[pd] = alias or other, "redirect"
            else:
                out.append("%s: %s points to %s, left alone" % (name, m, t))
        elif os.path.isdir(m):
            state[pd] = "real"
        elif os.path.lexists(m):
            out.append("%s: %s is not a folder, left alone" % (name, m))
        else:
            state[pd] = "missing"
    real = [pd for pd in pdirs if state.get(pd) == "real" and has_files(J(pd, "projects", sl, "memory"))]
    if not (real or alias or os.path.lexists(store)):
        return
    if alias:
        link_slug(alias, pdirs, out, seen)
        os.makedirs(J(STORE, alias), exist_ok=True)
        if not os.path.lexists(store):
            os.symlink(alias, store)
            out.append("store: %s is an alias of %s" % (sl, alias))
    os.makedirs(store, exist_ok=True)
    for pd in [p for p in pdirs if state.get(p) == "real"]:
        m, who = J(pd, "projects", sl, "memory"), os.path.basename(pd).lstrip(".")
        try:
            n = merge(m, store, who, sl, out)
        except OSError as err:
            out.append("PROBLEM %s: %s: %s; left %s as it was" % (sl, os.path.basename(pd), err, sl))
            return
        if n:
            out.append("merged %d file(s) of %s into the store of %s" % (n, os.path.basename(pd), sl))
    for pd in [p for p in pdirs if state.get(p) == "missing"]:  # left by a crash before the late merge
        m = J(pd, "projects", sl, "memory")
        for old in sorted(glob.glob(glob.escape(m) + ".before-shared*")):
            if os.path.isdir(old) and not os.path.islink(old):
                try:
                    late = merge(old, store, os.path.basename(pd).lstrip("."), sl, out)
                except OSError as err:
                    out.append("PROBLEM %s: %s: %s; left %s as it was" % (sl, os.path.basename(pd), err, sl))
                    return
                if late:
                    out.append("merged %d file(s) of %s into the store of %s" % (late, os.path.basename(old), sl))
    for pd in pdirs:
        if state.get(pd) not in ("real", "redirect", "missing"):
            continue
        m = J(pd, "projects", sl, "memory")
        if state[pd] == "real":
            if not os.listdir(m):
                os.rmdir(m)
            else:
                dest, i = m + ".before-shared", 1
                while os.path.lexists(dest):
                    i += 1
                    dest = "%s.before-shared-%d" % (m, i)
                os.rename(m, dest)
                try:  # a session may have written into the old folder since the merge
                    late = merge(dest, store, os.path.basename(pd).lstrip("."), sl, out)
                except OSError as err:
                    out.append("PROBLEM %s: %s: %s" % (sl, os.path.basename(pd), err))
                else:
                    if late:
                        out.append("merged %d late file(s) of %s into the store of %s" % (late, os.path.basename(pd), sl))
                out.append("%s: kept the original %s as %s" % (os.path.basename(pd), m, os.path.basename(dest)))
        os.makedirs(os.path.dirname(m), exist_ok=True)
        replace_link(m, store)
        out.append("%s: %s is now a link to the shared store" % (os.path.basename(pd), m))


def link(only=None):
    """Link every eligible project (or just `only`); returns the lines to print."""
    pdirs = profiles("claude")
    slugs = set()
    for pd in pdirs:
        try:
            names = os.listdir(J(pd, "projects"))
        except OSError:
            continue
        for n in names:
            m = J(pd, "projects", n, "memory")
            if eligible(n) and (os.path.islink(m) or (os.path.isdir(m) and has_files(m))):
                slugs.add(n)
    try:
        slugs.update(n for n in os.listdir(STORE) if eligible(n))
    except OSError:
        pass
    if only:
        slugs &= {only}
    if not slugs:
        return []
    os.makedirs(STORE, exist_ok=True)
    fd = os.open(J(STORE, ".lock"), os.O_CREAT | os.O_RDWR, 0o600)
    try:
        for _ in range(30):
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except OSError:
                time.sleep(0.1)
        else:
            return []
        out, seen = [], set()
        for sl in sorted(slugs):
            try:
                link_slug(sl, pdirs, out, seen)
            except OSError as err:
                out.append("PROBLEM %s: %s" % (sl, err))
        return out
    finally:
        os.close(fd)


# ---- sessions --------------------------------------------------------------------------------

def codex_cwd(path):
    with open(path, "rb") as fh:
        m = re.search(rb'"cwd":\s*"((?:[^"\\]|\\.)*)"', fh.read(20000))
    return json.loads('"%s"' % m.group(1).decode("utf-8", "replace")) if m else None


def find_sessions(wts, exclude, codex_limit=None):
    """Earlier sessions of this project, newest first: (mtime, kind, account, path). Looks at mtimes."""
    found, slugs = [], {slug(w) for w in wts}
    for pd in profiles("claude"):
        for sl in slugs:
            d = J(pd, "projects", sl)
            try:
                names = os.listdir(d)
            except OSError:
                continue
            for n in names:
                if n.endswith(".jsonl") and not n.startswith("agent-") and not any(e and e in n for e in exclude):
                    found.append((os.stat(J(d, n)).st_mtime, "claude", os.path.basename(pd), J(d, n)))
    cands = []
    for ch in profiles("codex"):
        for k in range(15):
            day = datetime.date.today() - datetime.timedelta(days=k)
            d = J(ch, "sessions", day.strftime("%Y/%m/%d"))
            try:
                names = os.listdir(d)
            except OSError:
                continue
            cands += [(os.stat(J(d, n)).st_mtime, "codex", os.path.basename(ch), J(d, n)) for n in names
                      if n.startswith("rollout-") and n.endswith(".jsonl") and not any(e and e in n for e in exclude)]
    cands.sort(reverse=True)
    for c in cands[:codex_limit]:
        try:
            cwd = codex_cwd(c[3])
        except (OSError, ValueError):
            continue
        if cwd and any(cwd == w or cwd.startswith(w.rstrip("/") + "/") for w in wts):
            found.append(c)
    return sorted(found, reverse=True)


def current_ids(extra=""):
    ids = [os.environ.get(k, "") for k in ("CLAUDE_CODE_SESSION_ID", "CODEX_THREAD_ID", "CODEX_SESSION_ID")]
    return [i for i in ids + [extra] if i]


# ---- hook ------------------------------------------------------------------------------------

def hook_text(data, flags):
    cwd = data.get("cwd") or os.getcwd()
    wts = worktrees(cwd)
    sl = slug(wts[0])
    if not eligible(sl):
        return ""
    try:
        link(sl)
    except Exception:
        pass
    store, b = J(STORE, sl), branch(cwd)
    parts = []
    if os.path.isdir(store):
        line = "Shared memory of this project, the same in every account: ~/.agents/memory/%s/" % sl
        parts.append(line + (". Read MEMORY.md there first." if flags & {"--codex", "--agy"} else ""))
    if data.get("source") in ("resume", "compact"):
        return "\n".join(parts)[:4000]
    note, note_t, body, tail = J(store, "now", safe(b) + ".md"), None, [], []
    if os.path.isfile(note):
        note_t, text = os.stat(note).st_mtime, read(note)
        head = "NOW note for %s, written %s ago" % (b, age(note_t))
        sha = re.search(r"^commit:\s*([0-9a-f]{4,40})\s*$", text, re.M)
        n = git(cwd, "rev-list", "--count", "%s..HEAD" % sha.group(1)) if sha else None
        if n and n.isdigit():
            head += ", %s commit%s since" % (n, "" if n == "1" else "s")
        parts.append(head)
        body = text.splitlines()[:60]
    others = []
    try:
        for f in os.listdir(J(store, "now")):
            p = J(store, "now", f)
            if f.endswith(".md") and f != safe(b) + ".md" and time.time() - os.stat(p).st_mtime <= 14 * 86400:
                others.append((os.stat(p).st_mtime, f[:-3]))
    except OSError:
        pass
    if others:
        others.sort(reverse=True)
        tail.append("Other branches with a note: " + ", ".join("%s (%s ago)" % (n, age(t)) for t, n in others[:5]))
    me = account("--codex" in flags)
    stem = os.path.splitext(os.path.basename(data.get("transcript_path") or ""))[0]
    sessions = find_sessions(wts, current_ids(stem), codex_limit=20)
    if note_t is not None:
        sessions = [s for s in sessions if s[2] != me and s[0] > note_t]
    last = next((s for s in sessions[:15] if person(s)), None)
    if last:
        tail.append("Last session here: %s, %s ago. For its last requests and report: "
                    "~/.agents/modules/memory/memory.py last" % (last[2], age(last[0])))
    room = 4000 - len("\n".join(parts + tail)) - 3
    text = "\n".join(body)
    if len(text) > room:
        text = text[:max(room, 0)].rstrip() + "…"
    return "\n".join(parts + ([text] if text else []) + tail)[:3999]


def agy_json(text):
    """The Antigravity JSON line, with the text cut until the whole line is at most 4000 characters."""
    while True:
        line = json.dumps({"injectSteps": [{"systemMessage": {"systemMessage": text}}]}, ensure_ascii=False)
        if len(line) <= 4000 or not text:
            return line
        text = text[:max(0, len(text) - (len(line) - 4000))]


def cmd_hook(argv):
    try:
        text = hook_text(json.load(sys.stdin), set(argv))
        if text and "--agy" in argv:
            text = agy_json(text)
        if text:
            print(text)
    except Exception:
        pass


# ---- now -------------------------------------------------------------------------------------

def cmd_now():
    cwd = os.getcwd()
    sl = slug(worktrees(cwd)[0])
    if not eligible(sl):
        sys.stderr.write("memory.py: %s is not inside the home folder; no shared memory here\n" % cwd)
        return 1
    b = branch(cwd)
    try:
        link(sl)
    except Exception:
        pass
    os.makedirs(J(STORE, sl, "now"), exist_ok=True)
    print(J(STORE, sl, "now", safe(b) + ".md"))
    print("branch: " + b)
    sha = git(cwd, "rev-parse", "--short", "HEAD")
    if sha:
        print("commit: " + sha.strip())
    print("date: " + time.strftime("%Y-%m-%d %H:%M"))
    print("account: " + account())
    status = git(cwd, "status", "--porcelain")
    if status is not None:
        files = [ln[3:] for ln in status.splitlines()]
        more = ", and %d more" % (len(files) - 20) if len(files) > 20 else ""
        print("uncommitted: " + (", ".join(files[:20]) + more if files else "none"))
    return 0


# ---- last ------------------------------------------------------------------------------------

SECRETS = [re.compile(p, re.S) for p in (
    r"-----BEGIN [A-Z ]*PRIVATE KEY-----.*?(?:-----END [A-Z ]*PRIVATE KEY-----|\Z)",
    r"sk-[A-Za-z0-9_-]{16,}", r"gh[pousr]_[A-Za-z0-9]{20,}", r"github_pat_[A-Za-z0-9_]{20,}",
    r"xox[a-z]-[A-Za-z0-9-]{10,}", r"AKIA[0-9A-Z]{16}", r"eyJ[A-Za-z0-9_.-]{20,}",
    r"sk_(?:live|test)_[A-Za-z0-9]{10,}", r"AIza[A-Za-z0-9_-]{30,}")]
# these keep a name or a user, so they replace a group, not the whole match
KEEPING = [(re.compile(p, re.I), r) for p, r in (
    (r"(://[^/\s:@]+:)[^@\s/]+(@)", r"\1[redacted]\2"),
    (r"(\bBearer\s+)[A-Za-z0-9._~+/=-]+", r"\1[redacted]"),
    (r"""((?:secret|token|password|passwd|api[ _-]?key|private[ _-]?key)[\w.-]*["']?\s*[=:]\s*)"""
     r"""(?:"[^"\n]*"|'[^'\n]*'|[^\s"',;}&]+)""", r"\1[redacted]"))]
SKIP = ("<command-", "<local-command", "<task-notification", "<environment_context", "[Request interrupted",
        "Stop hook feedback", "# AGENTS.md instructions")
EDITS = ("Edit", "Write", "MultiEdit", "NotebookEdit")
TAIL = 4 * 1024 * 1024
PERSON = re.compile(rb'"(?:type|role)":\s*"user"')
KEEP = re.compile(rb'"type":\s*"(user|assistant|custom-title|response_item|session_meta)"')
WORKER = "[T3 Code: the agent in T3 thread"


def redact(s):
    for rx in SECRETS:
        s = rx.sub("[redacted]", s)
    for rx, repl in KEEPING:
        s = rx.sub(repl, s)
    return s


def cut(s, n):
    return s if len(s) <= n else s[:n].rstrip() + "…"


def text_of(content):
    if isinstance(content, list):
        content = "\n".join(b.get("text", "") for b in content
                            if isinstance(b, dict) and b.get("type") in ("text", "input_text", "output_text"))
    return re.sub(r"<system-reminder>.*?</system-reminder>", "", content or "", flags=re.S).strip()


def parse(blob, info):
    """Fold the JSONL lines of blob (bytes) into info: users, files, final, title, branch."""
    for raw in blob.split(b"\n"):
        if not KEEP.search(raw):
            continue
        try:
            d = json.loads(raw)
        except ValueError:
            continue
        t, role, content = d.get("type"), None, None
        if t in ("user", "assistant") and not info.get("entry"):
            info["entry"] = d.get("entrypoint")
        if t == "custom-title":
            info["title"] = d.get("customTitle") or info["title"]
        elif t in ("user", "assistant"):
            if d.get("isSidechain"):
                continue
            info["branch"] = d.get("gitBranch") or info["branch"]
            if t == "assistant" or not (d.get("isMeta") or d.get("isCompactSummary")):
                role, content = t, (d.get("message") or {}).get("content")
        elif t == "response_item":
            p = d.get("payload") or {}
            if p.get("type") == "message":
                role, content = p.get("role"), p.get("content")
            elif b"apply_patch" in raw:
                info["files"] += re.findall(r"\*\*\* (?:Add|Update) File: ([^\\\"\n]+)", raw.decode("utf-8", "replace"))
        elif t == "session_meta":
            info["branch"] = ((d.get("payload") or {}).get("git") or {}).get("branch") or info["branch"]
        if role == "user":
            text = text_of(content)
            if not text and isinstance(content, list) and any(isinstance(b, dict) and b.get("type") in ("image", "input_image") for b in content):
                text = "[image]"
            if text and not text.startswith(SKIP):
                info["users"].append(text)
        elif role == "assistant":
            text = text_of(content)
            if text:
                info["final"] = text
            for b in content if isinstance(content, list) else []:
                if isinstance(b, dict) and b.get("type") == "tool_use" and b.get("name") in EDITS:
                    f = (b.get("input") or {}).get("file_path") or (b.get("input") or {}).get("notebook_path")
                    if f:
                        info["files"].append(f)


def read_session(path):
    info = {"users": [], "files": [], "final": "", "title": None, "branch": None}
    size = os.path.getsize(path)
    with open(path, "rb") as fh:
        if size <= TAIL:
            parse(fh.read(), info)
        else:
            head = {"users": [], "files": [], "final": "", "title": None, "branch": None}
            parse(fh.read(512 * 1024).rsplit(b"\n", 1)[0], head)
            fh.seek(size - TAIL)
            parse(fh.read().split(b"\n", 1)[1], info)
            info["title"], info["branch"] = info["title"] or head["title"], info["branch"] or head["branch"]
            fh.seek(0)
            seen = {"users": [], "files": [], "final": "", "title": None, "branch": None}
            for raw in fh:
                if PERSON.search(raw) and b'"tool_result"' not in raw:
                    parse(raw, seen)
            info["users"] = seen["users"]
    return info


def person(session):
    """False for a headless (sdk) or T3 worker Claude session; reads only the first 512 KB."""
    if session[1] != "claude":
        return True
    info = {"users": [], "files": [], "final": "", "title": None, "branch": None}
    try:
        with open(session[3], "rb") as fh:
            parse(fh.read(512 * 1024).rsplit(b"\n", 1)[0], info)
    except OSError:
        return True
    return not ((info.get("entry") or "").startswith("sdk") or (info["users"][:1] or [""])[0].startswith(WORKER))


def show(session, info):
    mt, kind, acct, _ = session
    files = list(dict.fromkeys(reversed(info["files"])))[:20]
    title = ', "%s"' % redact(cut(info["title"], 120)) if info["title"] else ""
    out = ["== %s (%s), %s, %s ago, branch %s%s ==" % (
        acct, kind, time.strftime("%Y-%m-%d %H:%M", time.localtime(mt)), age(mt), info["branch"] or "unknown", title)]
    if info["users"]:
        out.append("Last requests from the user, oldest first:")
        out += ["- " + cut(redact(u), 600).replace("\n", "\n  ") for u in info["users"][-8:]]
    if files:
        out.append("Files edited last, newest first: " + ", ".join(files))
    if info["final"]:
        out += ["Last assistant text:", cut(redact(info["final"]), 3000)]
    return redact("\n".join(out))[:9000]


def cmd_last(argv):
    n, every = 1, "--all" in argv
    if "-n" in argv and argv.index("-n") + 1 < len(argv):
        n = int(argv[argv.index("-n") + 1])
    shown = 0
    for s in find_sessions(worktrees(os.getcwd()), current_ids()):
        if not every and not person(s):
            continue
        try:
            info = read_session(s[3])
        except OSError:
            continue
        print(show(s, info) + "\n")
        shown += 1
        if shown >= n:
            break
    if not shown:
        print("No earlier session of this project found.")
    return 0


def main(argv):
    cmd, rest = (argv[0] if argv else ""), argv[1:]
    if cmd == "hook":
        return cmd_hook(rest) or 0
    if cmd == "link":
        lines = link()
        if lines:
            print("\n".join(lines))
        return 0
    if cmd == "now":
        return cmd_now()
    if cmd == "last":
        return cmd_last(rest)
    sys.stderr.write("usage: memory.py link | hook [--codex|--agy] | now | last [-n N] [--all]\n")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
