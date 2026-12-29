#!/usr/bin/env python3
"""freeze_table.py: which control scripts must run again before a commit is frozen for a release.

A control script is as good as its last whole run, and that run can only be changed by a file that it opened. So the suite is
run under "watch", which notes the files of the harness that each control script opens, and "table" compares them with what
has changed since. (Going by the names in the scripts does not work: through scripts/lib.sh, scripts/formal_task.py and
fuzz/run_fuzz.sh nearly every script names nearly every file.)

  watch TO SCRIPT OUTDIR LOG -- CMD...   run CMD in the harness root (the current directory, a deployment of a commit), as
                                         the run of the control script SCRIPT with the output directory OUTDIR (it must not
                                         exist yet) and its output in LOG; note what is opened in the new file TO. Exits as CMD
                                         does, or 125 if the notes are not complete
  record COMMIT TO...                    print the record from such notes, made on COMMIT; a later file replaces a script's
                                         earlier run, which then counts as the run before it. Do not make a record again from
                                         notes that HEAD's record has already: each run would be its own run before, and what the real
                                         one had opened would be lost. Exit 1 if the last run of a script was not OK: the record says so,
                                         keeps the whole run before it, if there is one, and "table" asks for the script
  merge OLD NEW                          print the record OLD with the scripts of the record NEW in place of its own; a run in OLD
                                         counts as the run before the one in NEW, and a last run in NEW that was not OK stays one
  table [REV [TO...]]                    the table for REV (default HEAD): exit 0 if no script has to run again, 1 if one has. With
                                         notes TO of runs that are in no record yet, for each script oldest first (else exit 2; notes of
                                         v0.4.6 have no time and are taken as given), made on any commits: each
                                         stands in place of its script's run in the record, and one that was not OK asks for
                                         another. So before a suite: the last lines name the scripts that changed themselves
                                         and have no whole run since, or whose last run was not OK
  readers FILE...                        the control scripts that opened each FILE in one of their last two runs

Exit 2: the question could not be answered (no git checkout, no record, a commit that is not there); never "nothing to do".

The record is tests/harness_fv_controls/evidence/last-runs.txt. "S NUMBER SCRIPT COMMIT IDS..." is a control script, the commit of
its last whole run and the controls whose OK line it printed; "F FILE NUMBERS" a file and the scripts that opened it in that run,
"P FILE NUMBERS" one and the scripts that opened it in the whole run before that alone; "N SCRIPT COMMIT WHY" a script whose last
run was not OK (its S line, if it has one, is an older run). "table" asks for both: what a script opens
can depend on time (c155 interrupts a gate run), and a file too many costs a run, one too few a wrong "0 to run again". A name
that ends in "/" is a directory whose list of files was read: a file that is added there or taken away counts as a change, and so
does one in a new directory below it. "record" takes a run only if the script gave an OK line for each control that it had in the
record of HEAD, if there is one (a control that its text no longer names is left out).

How "watch" tells the scripts apart: a runner sends the output of each script that it starts to OUTDIR/NAME.out. From the
creation of that file to its last close, what is opened is that script's. inotify reports the opens, from inside the jails
too, and needs no privilege. A script that is given a result of its runner (c1's directory, c39's bundle) counts as having
opened all that the runner had opened before.

A copy of the harness is no reading, if tests/harness_fv_controls/lib_copy.sh made it. Under "watch" that script takes the files from
a second copy of the tree, which "watch" makes before the start and compares at its end, and it waits until the new copy is
watched too. What is opened in the copy then counts as opened, under the name that the file has in the harness, whoever wrote it
last; so do all files of a directory that is made anew there or moved in, and whatever is moved out of its place there. A copy
made in any other way counts as reading every file. The kernel holds one watch for each directory of the harness and of each such
copy (the notes name their number): 201 for the harness, with c129's 56 copies about 11,500, and the parts of the suite that run
beside each other share the user's limit (fs.inotify.max_user_watches; below 20,000 a suite can fail). If the limit is
reached, or more events wait than fs.inotify.max_queued_events, the notes are not complete, and "watch" says why.

Left out: the digest that formal_task.py takes over all files of the harness, or of a copy, at AUDIT, COUPLE and CLOSE. It opens
every file, and the result of a control does not depend on what is in them. It is known by its order, that of
DEPLOYED_MANIFEST.sha256, and only if it comes to its end; anything else, such as a copy of the harness made in that order, counts
as opened by its script. So are the evidence directories, which are written after the runs. A text (README.md, CHANGELOG.md,
THIRD-PARTY.md, docs/*.md) counts for a script that opened it, unless the script opened every one of them, as one does that copies the
whole tree in another way. The table names the changed files that it leaves out.
Not said: a script that has to run again because FILE has changed may not open FILE in its new run. The table is then content, and no
run has seen the new FILE.
Not seen: a test whether a file exists, its mode or its size; a file of a copy that is opened through a hard link outside it; and
anything outside the harness (toolchains; they are pinned)."""
import collections
import ctypes
import errno
import hashlib
import json
import os
import re
import select
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import time

CDIR = "tests/harness_fv_controls/"
RECORD = CDIR + "evidence/last-runs.txt"
VERDICT = re.compile(r"^\s*(c\d+[a-z]*_\w+)\s+(OK|WRONG|ERROR|SKIP|SKIPPED|PART)\b")
EVIDENCE = re.compile(r"^tests/([^/]+/)*evidence/")
TEXT = re.compile(r"(^|/)(README|CHANGELOG|THIRD-PARTY)\.md$|^docs/[^/]+\.md$|" + EVIDENCE.pattern)
# Started by another control script alone, inside its run: that script answers for them, if its run opened them.
PART_OF = {"c132_probe.sh": "c132_rehearsal.sh", "c132_probe_write.sh": "c132_rehearsal.sh"}
CODE = ("config", "fuzz", "prover", "scripts")   # formal_task.py HARNESS_CODE: listed after the digest
CLOSE_WRITE, OPEN, MOVED_FROM, MOVED_TO, CREATE, OVERFLOW, ISDIR = 0x8, 0x20, 0x40, 0x80, 0x100, 0x4000, 0x40000000


class Failed(Exception):
    pass


# ---- watch

def walk(root):
    """os.walk that does not pass over a directory it cannot read, or a root that is not there: no notes on it is no "nothing"."""
    def stop(e):
        raise e
    return os.walk(root, onerror=stop)


class Tree:
    """The harness, or a copy of it: the files that its manifest lists, in the order of the digest, and its directories, each as
    often as the digest lists it."""

    def __init__(self, root, copy):
        self.root, self.copy, self.order, self.dirs = root, copy, [], []
        self.all = [x[0] for x in walk(root)]   # the whole list before the first watch: the walk itself opens the directories
        for d in self.all:
            rel = self.name(d)
            self.dirs += [rel] * (3 if rel.split("/")[0] in CODE else 2)
        m = os.path.join(root, "DEPLOYED_MANIFEST.sha256")
        if os.path.isfile(m):
            with open(m) as f:
                self.order = sorted(ln[66:].rstrip("\n") for ln in f)

    def name(self, d):
        rel = os.path.relpath(d, self.root)
        return "" if rel == "." else rel + "/"

    def has(self, rel):
        return os.path.isfile(os.path.join(self.root, rel))


class Digest:
    """One pass of formal_task.py over a tree (harness_state), made by one script: the listed files in their order, the
    list of every directory, twice (rglob, for files that are not listed), that of each code directory, config/hosts.env last.
    A copy of the harness can begin like one: what a pass that did not come to its end took is given back to the script."""

    def __init__(self, tree, script):   # sites: how often it opens config/hosts.env, 0 if there is none
        self.tree, self.order = tree, tree.order if not tree.copy else [f for f in tree.order if tree.has(f)]
        self.dirs, self.pos, self.site, self.at = collections.Counter(tree.dirs), 0, 0, time.monotonic()
        self.script, self.took, self.others, self.sites = script, set(), set(), 2 if tree.has("config/hosts.env") else 0

    def done(self):
        # "": the top directory, listed twice in a row; inotify joins two equal events if the first is not read yet
        return self.pos == len(self.order) and self.site == self.sites and not set(self.dirs) - {""}

    def live(self):
        return not self.done() and time.monotonic() - self.at < 20

    def takes(self, name, script, tree, joined=False):
        """JOINED: two passes at one place open the same file one after the other, and inotify joins two equal events; so this one
        may have had the files up to NAME that another pass has taken meanwhile. Not so the directories: each pass needs its own."""
        if script != self.script or tree is not self.tree or not self.live():
            return False
        if joined:
            pos = self.pos
            while pos < len(self.order) and self.order[pos] != name and self.order[pos] in self.others:
                pos += 1
            if pos == self.pos or name != (self.order[pos] if pos < len(self.order) else name):
                return False
            if pos == len(self.order) and name != "config/hosts.env" and name not in self.dirs:
                return False
            self.took.update(self.order[self.pos:pos])
            self.pos = pos
        if self.pos < len(self.order) and name == self.order[self.pos]:
            self.pos += 1
        elif self.pos == len(self.order) and name == "config/hosts.env":
            self.site += 1
        elif self.pos == len(self.order) and name in self.dirs:
            self.dirs[name] -= 1
            self.dirs += collections.Counter()   # without those at 0
        else:
            return False
        self.at = time.monotonic()
        self.took.add(name or "/")
        return True


def limit(name):
    try:
        with open(f"/proc/sys/fs/inotify/{name}") as f:
            return f.read().strip()
    except OSError:
        return "not known"


class Notes:
    def __init__(self, root, top, out, ask=None):   # ask: the directory in which lib_copy.sh asks for notes on a copy
        self.root, self.out, self.bad = root, out, []
        self.handed = set()   # the scripts that a runner gives a result of its own (c1's directory, c39's bundle)
        self.starts = {}   # an output file's name -> the script that a runner sends there
        for f in os.listdir(os.path.join(root, CDIR)):
            if re.fullmatch(r"run_\w*controls\.sh", f):
                text = open(os.path.join(root, CDIR, f)).read()
                for s, args, o in re.findall(r'^[^#\n]*harness_fv_controls/(\w+\.sh)"([^\n]*?)>\s*"\$OUT/(\w+)\.out"', text, re.M):
                    if s == f"run_{o}_controls.sh" or s.startswith(o.rstrip("b") + "_"):   # else a control starts a runner (c20)
                        self.starts[o + ".out"] = s
                        if len(re.findall(r"\$OUT/|\$\{OUT:\?\}/|\$X39/", args)) > 1:
                            self.handed.add(s)
        self.tree = Tree(root, False)
        self.order, self.dirs = self.tree.order, self.tree.dirs
        self.known = set(self.order)
        self.stack, self.units, self.passes = [(None, top)], collections.OrderedDict(), []
        self.unit(top, None)
        self.libc = ctypes.CDLL(None, use_errno=True)
        self.fd = self.libc.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
        if self.fd < 0:
            raise Failed(f"inotify: {os.strerror(ctypes.get_errno())} (the user's limit fs.inotify.max_user_instances is {limit('max_user_instances')})")
        self.wd = {}
        for d in self.tree.all:
            self.add(d, OPEN, ("in", self.tree.name(d), self.tree))
        self.add(out, CREATE | CLOSE_WRITE, ("out", out, None))
        if ask:
            self.add(ask, MOVED_TO, ("ask", ask, None))

    def copied(self, ask, name):
        """lib_copy.sh has made a copy of the harness and waits: notes on each directory of the copy, then the answer."""
        with open(os.path.join(ask, name)) as f:
            tree = Tree(f.read(), True)
        for d in tree.all:
            self.add(d, OPEN | CREATE | MOVED_TO | MOVED_FROM, ("in", tree.name(d), tree))
        with open(os.path.join(ask, "ok" + name[3:]), "x"):
            pass

    def add(self, d, mask, what):
        w = self.libc.inotify_add_watch(self.fd, os.fsencode(d), mask)
        if w < 0:
            e = ctypes.get_errno()
            raise Failed(f"inotify: {d}: {os.strerror(e)}" + (f" (the user's limit fs.inotify.max_user_watches is {limit('max_user_watches')}, this "
                         f"run has {len(self.wd)}, other runs beside it have theirs)" if e == errno.ENOSPC else ""))
        self.wd[w] = what

    def unit(self, script, path):
        if script in self.units:
            self.bad.append(f"{script} ran twice")
        self.units[script] = {"reads": {CDIR + script} if os.path.isfile(os.path.join(self.root, CDIR, script)) else set(),
                              "log": path, "ended": path is None}
        if script in self.handed and path:
            top = self.stack[-1][1]
            self.units[script]["reads"] |= self.units[top]["reads"].union(*(p.took for p in self.passes if p.script == top and not p.done()))

    def give_back(self, passes):
        for p in passes:
            if not p.done():
                self.units[p.script]["reads"] |= p.took

    def event(self, w, mask, name):
        if mask & OVERFLOW:
            self.bad.append(f"the kernel's queue of events ran over (fs.inotify.max_queued_events is {limit('max_queued_events')})")
            return
        kind, d, tree = self.wd.get(w, (None, None, None))
        if kind == "out":
            path = os.path.join(d, name)
            if mask & CREATE and mask & ISDIR:
                if name == "fuzz":   # run_fuzz_controls.sh inside run_controls.sh starts scripts of its own
                    self.add(path, CREATE | CLOSE_WRITE, ("out", path, None))
            elif mask & CREATE and name in self.starts:
                self.unit(self.starts[name], path)
                self.stack.append((path, self.starts[name]))
            elif mask & CLOSE_WRITE and name in self.starts:
                if not any(p == path for p, _ in self.stack):   # a second run into the same file: nothing told its start
                    self.bad.append(f"{self.starts[name]} ran twice")
                self.units[self.starts[name]]["ended"] = True
                self.stack = [x for x in self.stack if x[0] != path]
        elif kind == "ask" and name.startswith("ask."):
            try:
                self.copied(d, name)
            except (Failed, OSError, ValueError) as e:
                self.bad.append(f"no notes on a copy of the harness: {e}")
        elif kind == "in" and mask & MOVED_FROM and not mask & ISDIR:   # in a copy: opened under another name, it has no notes
            self.units[self.stack[-1][1]]["reads"] |= {d + name} & self.known
        elif kind == "in" and mask & (CREATE | MOVED_TO | MOVED_FROM):   # a directory made anew has none either, so all its files count
            if mask & ISDIR and d + name + "/" in self.dirs:
                self.units[self.stack[-1][1]]["reads"] |= {f for f in [*self.known, *self.dirs] if f.startswith(d + name + "/")}
        elif kind == "in" and mask & OPEN and (name or not d):   # the open of a directory is told by its parent's watch too
            rel, script = d + name + ("/" if mask & ISDIR and name else ""), self.stack[-1][1]
            if rel == "DEPLOYED_MANIFEST.sha256":
                self.give_back(p for p in self.passes if not p.live())
                self.passes = [p for p in self.passes if p.live()] + [Digest(tree, script)]
                return
            took = next((p for joined in (False, True) for p in self.passes if p.takes(rel, script, tree, joined)), None)
            if took:
                for p in self.passes:
                    if p is not took and p.tree is tree:
                        p.others.add(rel)
            elif rel in self.known or not rel or rel.endswith("/"):
                self.units[script]["reads"].add(rel or "/")

    def drain(self, wait):
        while select.select([self.fd], [], [], wait)[0]:
            data, p = os.read(self.fd, 1 << 20), 0
            while p < len(data):
                w, mask, _, n = struct.unpack_from("iIII", data, p)
                self.event(w, mask, os.fsdecode(data[p + 16:p + 16 + n].rstrip(b"\0")))
                p += 16 + n


def verdicts(path):
    """control -> its verdict: the first that is not OK, if it has several lines."""
    out = {}
    with open(path, errors="replace") as f:
        for m in filter(None, map(VERDICT.match, f)):
            if out.get(m[1], "OK") == "OK":
                out[m[1]] = m[2]
    return out


def contents(root):
    """Each file of a tree with its mode and digest, each link with its target, each directory."""
    out = {}
    for d, dirs, files in walk(root):
        for f in [*dirs, *files]:
            p = os.path.join(d, f)
            rel, st = os.path.relpath(p, root), os.lstat(p)
            if stat.S_ISREG(st.st_mode):
                with open(p, "rb") as fh:
                    out[rel] = (st.st_mode, hashlib.file_digest(fh, "sha256").hexdigest())
            else:
                out[rel] = (st.st_mode, os.readlink(p) if stat.S_ISLNK(st.st_mode) else "")
    return out


def watch(to, top, out, log, cmd):
    root = os.path.realpath(".")
    if os.path.exists(to) or os.path.exists(out):
        raise Failed(f"{to} or {out} exists")
    if not os.path.isfile("DEPLOYED_MANIFEST.sha256"):
        raise Failed("the current directory is no deployment (no DEPLOYED_MANIFEST.sha256)")
    if any((os.path.realpath(x) + "/").startswith(root + "/") for x in (to, out)):
        raise Failed("OUTDIR or TO lies in the harness")
    os.makedirs(out)
    ask = tempfile.mkdtemp(prefix=os.path.basename(to) + ".copies.", dir=os.path.dirname(os.path.realpath(to)))
    twin = os.path.join(ask, "tree")
    shutil.copytree(root, twin, symlinks=True)
    with open(os.path.join(ask, "root"), "x") as f:
        f.write(root)
    state = contents(twin)
    if state != contents(root):
        raise Failed("the copy that lib_copy.sh takes the files from is not the harness")
    n = Notes(root, top, os.path.realpath(out), ask)
    with open(log, "wb") as lf:
        p = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT, env={**os.environ, "HARNESS_COPIES": ask})
        while p.poll() is None:
            n.drain(0.2)
    n.drain(0.5)
    n.give_back(n.passes)
    n.bad += [f"{s} did not end" for s, u in n.units.items() if not u["ended"]]
    n.bad += ["the tree that lib_copy.sh takes the files from has changed"] if contents(twin) != state else []
    own = {i for s, u in n.units.items() if u["log"] for i in verdicts(u["log"])}
    for s, u in n.units.items():
        v = verdicts(u["log"] or log)
        u["ids"] = v if u["log"] else {i: x for i, x in v.items() if i not in own}
        u["reads"] = sorted(u["reads"])
    with open("DEPLOYED_COMMIT") as f:
        commit = f.read().strip()
    with open(to, "x") as f:
        json.dump({"commit": commit, "time": time.time(), "exit": p.returncode, "bad": n.bad, "watches": len(n.wd), "units": n.units}, f, indent=1)
    try:   # after the notes: a tree that cannot be removed does not cost the run
        for x in [ask, *(os.path.join(d, x) for d, dirs, _ in os.walk(ask) for x in dirs)]:
            if not os.path.islink(x):
                os.chmod(x, 0o700)
        shutil.rmtree(ask)
    except OSError as e:
        print(f"freeze_table: {ask} is left behind: {e}", file=sys.stderr)
    for b in n.bad:
        print(f"freeze_table: the notes are not complete: {b}", file=sys.stderr)
    return 125 if n.bad else p.returncode


# ---- the record

def git(*a):
    p = subprocess.run(["git", *a], capture_output=True)
    if p.returncode:
        raise Failed(f"git {' '.join(a[:3])}: {p.stderr.decode(errors='replace').strip()[:200]}")
    return p.stdout.decode()


def commit_of(rev):
    return git("rev-parse", "--verify", "--quiet", rev + "^{commit}").strip()


def show(runs, failed):
    """runs: script -> (commit, ids, files, files that only the run before opened); failed: script -> (commit, why)."""
    print("# The last whole run of each control script, and what it opened: scripts/freeze_table.py (its head says how to read this).")
    num, files = {}, {"F": {}, "P": {}}
    for k, s in enumerate(sorted(runs), 1):
        num[s] = k
        print("S", k, s, runs[s][0], *sorted(runs[s][1]))
        for x, fs in zip("FP", runs[s][2:]):
            for f in fs:
                files[x].setdefault(f, []).append(k)
    for x, f in sorted((x, f) for x in files for f in files[x]):
        ks, out = sorted(files[x][f]), []
        for k in ks:   # 1 2 3 7 -> 1-3 7
            if out and out[-1][1] == k - 1:
                out[-1][1] = k
            else:
                out.append([k, k])
        print(f"{x} {json.dumps(f) if re.search(r'[^!-~]', f) else f}", *(f"{a}-{b}" if a < b else a for a, b in out))
    for s, (c, why) in sorted(failed.items()):
        print("N", s, c, " ".join(why.split()))
    return 0


def parse(text, what):
    runs, byno, failed = {}, {}, {}
    for ln in text.splitlines():
        try:
            if ln.startswith("S "):
                _, k, s, c, *ids = ln.split()
                if not re.fullmatch(r"[0-9a-f]{40}", c) or s in runs or int(k) in byno:
                    raise ValueError
                runs[s] = byno[int(k)] = (c, ids, set(), set())
            elif ln[:2] in ("F ", "P "):
                f, ks = json.JSONDecoder().raw_decode(ln[2:]) if ln[2] == '"' else (ln.split()[1], None)
                ks = ln[2 + ks:].split() if ks is not None else ln.split()[2:]
                for k in ks:
                    a, _, b = k.partition("-")
                    for i in range(int(a), int(b or a) + 1):
                        byno[i]["FP".index(ln[0]) + 2].add(f)
            elif ln.startswith("N "):
                _, s, c, why = ln.split(None, 3)
                if not re.fullmatch(r"[0-9a-f]{40}", c) or s in failed:
                    raise ValueError
                failed[s] = (c, why)
            elif ln and not ln.startswith("#"):
                raise ValueError
        except (ValueError, KeyError, IndexError):
            raise Failed(f"{what}: this line cannot be read: {ln[:100]}") from None
    if not (runs or failed) or not all(r[2] for r in runs.values()):
        raise Failed(f"{what} names no control script, or one without a file")
    return runs, failed


def noted(p, full, old):
    """The runs in the notes P, made on the commit FULL: script, its run as parse() gives it or None, and why it is no whole one."""
    with open(p) as f:
        d = json.load(f)
    full = full or commit_of(d["commit"])
    if d["bad"] or not full.startswith(d["commit"]) or len(d["commit"]) < 7:
        raise Failed(f"{p}: " + ("; ".join(d["bad"]) or f"made on {d['commit']}, not on {full[:7]}"))
    bad = [i for u in d["units"].values() for i, v in u["ids"].items() if v != "OK"]
    for k, (s, u) in enumerate(d["units"].items()):
        wrong = sorted(f"{i} {v}" for i, v in u["ids"].items() if v != "OK")
        if k == 0 and d["exit"] and not bad:   # the script that watch itself started
            wrong.append(f"exit {d['exit']} without a verdict that says why")
        gone = sorted(set(old[s][1]) - set(u["ids"])) if s in old else []
        if gone:   # unless the script has them no more
            text = git("show", f"{full}:{CDIR}{s}") if not s.endswith("rehearsal.sh") else ""
            wrong += [f"{i} no line, which its run before had" for i in gone if i in text]
        if not wrong and not (u["ids"] or s.endswith("rehearsal.sh") and d["exit"] == 0):
            wrong = ["no verdict line"]
        reads = set(u["reads"])
        yield s, None if wrong else (full, list(u["ids"]), reads, old[s][2] - reads if s in old else set()), (full, ", ".join(wrong))


def in_order(notes):
    """Refuses notes of two runs of one script of which the later one stands first, which would lose its place to the older one, and
    one run given twice, which would be its own run before."""
    last = {}
    for p in notes:
        with open(p) as f:
            d = json.load(f)
        for s in d["units"]:
            if "time" in d and s in last and d["time"] <= last[s][0]:   # notes of v0.4.6 have no time
                raise Failed(f"{p}: its run of {s} did not end after that of {last[s][1]}; give the notes of a script oldest first, and each once")
            if "time" in d:
                last[s] = (d["time"], p)


def record(commit, notes):
    full, runs, old, failed = commit_of(commit), {}, {}, {}
    if subprocess.run(["git", "cat-file", "-e", f"HEAD:{RECORD}"], capture_output=True).returncode == 0:
        old = parse(git("show", f"HEAD:{RECORD}"), RECORD)[0]
    in_order(notes)
    for p in notes:
        for s, run, why in noted(p, full, old):
            if run:
                runs[s] = old[s] = run   # of two runs of one script the first is the run before
                failed.pop(s, None)
            else:
                print(f"freeze_table: {s} in {p} is no whole run on {why[0][:7]}: {why[1]}", file=sys.stderr)
                failed[s] = why   # the table asks for the script; the whole run before it stays, for the next one to be held against
                if s in old:
                    runs[s] = old[s]
    return show(runs, failed) or int(bool(failed))


def tree(rev):
    """The directories of a commit ("/": the top, "a/b/"), its empty files and its texts."""
    dirs, empty, texts = {"/"}, set(), set()
    for x in filter(None, git("ls-tree", "-r", "-l", "-z", rev).split("\0")):
        head, f = x.split("\t", 1)
        if head.split()[3] == "0":
            empty.add(f)
        if TEXT.search(f) and not EVIDENCE.search(f):
            texts.add(f)
        while "/" in f:
            f = f.rpartition("/")[0]
            dirs.add(f + "/")
    return dirs, empty, texts


def reasons(run, diff, then, now):
    """What has changed among the files of a run. DIFF: file -> the letter of git diff --name-status; THEN and NOW: tree() of
    the run's commit and of this one."""
    out, both = [], run[2] | run[3]
    for f, how in sorted(diff.items()):   # who opened every text has copied the tree, and reads none of them
        if EVIDENCE.search(f) or TEXT.search(f) and (f not in both or then[2] <= (run[2] if f in run[2] else both)):
            continue
        if f in both:
            out.append(f if f in run[2] else f"{f} (opened in the run before the last)")
        elif how in "AD":   # the listing of its directory has changed; if that is new or gone too, the one above it, and so on
            up, other, ups = f, then[0] if how == "A" else now[0], []
            while not ups or ups[-1] not in other:
                up = up.rpartition("/")[0]
                ups.append(up + "/")
            ups = [u for u in ups if u in both]
            if ups:
                out.append(f"{f} ({'added' if how == 'A' else 'gone'}; it had listed {ups[0]})")
        elif f in then[1] and f.rpartition("/")[0] + "/" in both:
            out.append(f"{f} (it was empty: tar copies such a file without an open)")
    return out


def table(rev, notes=()):
    head = commit_of(rev)
    runs, failed = parse(git("show", f"{head}:{RECORD}"), RECORD)
    in_order(notes)
    for p in notes:
        for s, run, w in noted(p, None, runs):
            failed.pop(s, None)
            if run:
                runs[s] = run
            else:
                failed[s] = w
    names = git("ls-tree", "-r", "--name-only", head, "--", CDIR).split("\n")
    scripts = {n[len(CDIR):] for n in names if re.fullmatch(re.escape(CDIR) + r"(c\d+|run_|multihost)\w*\.sh", n)}
    scripts -= {p for p, s in PART_OF.items() if s in runs and CDIR + p in runs[s][2] | runs[s][3]}
    there = {os.path.basename(n) for n in git("ls-tree", "-r", "--name-only", head, "--", "tests").split("\n")}
    failed = {s: w for s, w in failed.items() if s in there}   # a script that is gone is not asked for
    print(f"freeze table for {head}")
    again, diffs, trees, now, told, own = 0, {}, {}, tree(head), set(), []
    for s in sorted(scripts | set(runs) | set(failed)):
        if s not in runs:
            why = ["no whole run in the record"]
        else:
            c = runs[s][0]
            if c not in diffs:
                z = git("diff", "--name-status", "--no-renames", "-z", commit_of(c), head).split("\0")
                diffs[c], trees[c] = dict(zip(z[1::2], z[0::2])), tree(c)
            why = reasons(runs[s], diffs[c], trees[c], now) if s in scripts or s.endswith("rehearsal.sh") else []
        if s in failed or any(w.split(" (")[0] in (CDIR + s, "tests/" + s) for w in why) or s not in runs:
            own.append(s)
        if s in failed:
            why = [f"its last run was no whole one, on {failed[s][0][:7]}: {failed[s][1]}", *why]
        again += bool(why)
        told |= {w.split(" (")[0] for w in why if s not in failed or w != why[0]}
        print(f"{'AGAIN' if why else 'ok   '} {s}" + (f": last whole run on {runs[s][0][:7]}, {len(runs[s][1])} control(s)" if s in runs else ""))
        for w in why[:12]:
            print(f"        {w}")
        if len(why) > 12:
            print(f"        and {len(why) - 12} more")
    texts = sorted({f for d in diffs.values() for f in d if TEXT.search(f)} - told)
    if texts:
        print(f"left out: {len(texts)} text or evidence file(s) changed: {' '.join(texts[:8])}{' ...' if len(texts) > 8 else ''}")
    opened = set().union(*(r[2] | r[3] for r in runs.values()))
    for f in sorted({f for d in diffs.values() for f in d} - opened):
        if not TEXT.search(f) and f not in told:
            print(f"note  {f} has changed, and no run in the record opened it")
    others = {n for n in git("ls-tree", "-r", "--name-only", head, "--", "tests").split("\n") if re.fullmatch(r"tests/([^/]+/)?[^/]+\.sh", n)}
    others -= {CDIR + s for s in scripts} | {CDIR + s for s in PART_OF} | {n for n in others if os.path.basename(n) in runs or n.startswith(CDIR + "lib_")}
    if others:
        print(f"note  not asked for, no run of them in the record: {' '.join(sorted(others))}")
    print("note  not seen by a run's record: a test whether a file exists, and anything outside the harness")
    if own:
        print(f"changed themselves without a whole run since, or not OK in their last run: {' '.join(own)}")
    print(f"freeze table: {len(scripts | set(runs) | set(failed))} scripts, {again} to run again")
    return 1 if again else 0


def readers(files):
    with open(RECORD) as f:
        runs = parse(f.read(), RECORD)[0]
    for f in files:
        got = [s for s in sorted(runs) if f in runs[s][2] | runs[s][3]]
        print(f"{f}: {len(got)} of {len(runs)}", *got)
    return 0


def main(a):
    if a[:1] == ["watch"] and len(a) > 6 and a[5] == "--":
        return watch(*a[1:5], a[6:])
    if a[:1] == ["record"] and len(a) > 2:
        return record(a[1], a[2:])
    if a[:1] == ["merge"] and len(a) == 3:
        with open(a[1]) as f, open(a[2]) as g:
            (old, was), (new, bad) = parse(f.read(), a[1]), parse(g.read(), a[2])   # OLD's run is the run before, if it is in no commit yet
            runs = {**old, **{s: (*r[:3], r[3] | old[s][2] - r[2]) if s in old else r for s, r in new.items()
                           if s not in bad or s not in old or r[0] != old[s][0]}}   # not OK in NEW after a whole run on a later commit: that run is the last whole one
            return show(runs, {**{s: w for s, w in was.items() if s not in new}, **bad})
    if a[:1] == ["table"]:
        return table(a[1] if len(a) > 1 else "HEAD", a[2:])
    if a[:1] == ["readers"] and len(a) > 1:
        return readers(a[1:])
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (Failed, OSError, ValueError, KeyError) as e:
        print(f"freeze_table: ERROR {type(e).__name__ if not isinstance(e, Failed) else ''} {e}", file=sys.stderr)
        sys.exit(2)
