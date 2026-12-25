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
                                         earlier run
  merge OLD NEW                          print the record OLD with the scripts of the record NEW in place of its own
  table [REV]                            the table for REV (default HEAD): exit 0 if no script has to run again, 1 if one has
  readers FILE...                        the control scripts whose last run opened each FILE

Exit 2: the question could not be answered (no git checkout, no record, a commit that is not there); never "nothing to do".

The record is tests/harness_fv_controls/evidence/last-runs.txt. "S NUMBER SCRIPT COMMIT IDS..." is a control script, the commit of
its last whole run and the controls whose OK line it printed; "F FILE NUMBERS" a file and the scripts that opened it. A name
that ends in "/" is a directory whose list of files was read: a file that is added there or taken away counts as a change.

How "watch" tells the scripts apart: a runner sends the output of each script that it starts to OUTDIR/NAME.out. From the
creation of that file to its last close, what is opened is that script's. inotify reports the opens, from inside the jails
too, and needs no privilege. A script that is given a result of its runner (c1's directory, c39's bundle) counts as having
opened all that the runner had opened before.

Left out: the digest that formal_task.py takes over all files of the harness at AUDIT, COUPLE and CLOSE. It opens every file, and
the result of a control does not depend on what is in them. It is known by its order, that of DEPLOYED_MANIFEST.sha256.
So are the texts (README.md, CHANGELOG.md, THIRD-PARTY.md, docs/*.md) and the evidence directories, which are written after the
runs: the scripts that copy the whole tree open them, and no control asks what is in them. pretag_check.sh, which does, runs on
the release commit itself. The table names those that have changed.
Not seen: a test whether a file exists, and anything outside the harness (toolchains; they are pinned)."""
import collections
import ctypes
import json
import os
import re
import select
import struct
import subprocess
import sys
import time

CDIR = "tests/harness_fv_controls/"
RECORD = CDIR + "evidence/last-runs.txt"
VERDICT = re.compile(r"^\s*(c\d+[a-z]*_\w+)\s+(OK|WRONG|ERROR|SKIP|SKIPPED|PART)\b")
TEXT = re.compile(r"(^|/)(README|CHANGELOG|THIRD-PARTY)\.md$|^docs/[^/]+\.md$|^tests/([^/]+/)*evidence/")
# Started by another control script alone, inside its run: that script answers for them, if its run opened them.
PART_OF = {"c132_probe.sh": "c132_rehearsal.sh", "c132_probe_write.sh": "c132_rehearsal.sh"}
CODE = ("config", "fuzz", "prover", "scripts")   # formal_task.py HARNESS_CODE: listed after the digest
CLOSE_WRITE, OPEN, CREATE, OVERFLOW, ISDIR = 0x8, 0x20, 0x100, 0x4000, 0x40000000


class Failed(Exception):
    pass


# ---- watch

class Digest:
    """One pass of formal_task.py over the harness (harness_state): the listed files in their order, the list of every
    directory, twice (rglob, for files that are not listed), that of each code directory, config/hosts.env last."""

    def __init__(self, order, dirs):
        self.order, self.dirs, self.pos, self.site, self.at = order, list(dirs), 0, 0, time.monotonic()

    def takes(self, name):
        if self.site == 2 or time.monotonic() - self.at > 20:   # at its end, or stopped on its way
            return False
        if self.pos < len(self.order) and name == self.order[self.pos]:
            self.pos += 1
        elif self.pos == len(self.order) and name == "config/hosts.env":
            self.site += 1
        elif self.pos == len(self.order) and name in self.dirs:
            self.dirs.remove(name)
        else:
            return False
        self.at = time.monotonic()
        return True


class Notes:
    def __init__(self, root, top, out):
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
        with open(os.path.join(root, "DEPLOYED_MANIFEST.sha256")) as f:
            self.order = sorted(ln[66:].rstrip("\n") for ln in f)
        self.known, self.dirs = set(self.order), []
        self.stack, self.units, self.passes = [(None, top)], collections.OrderedDict(), []
        self.unit(top, None)
        self.libc = ctypes.CDLL(None, use_errno=True)
        self.fd = self.libc.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
        self.wd = {}
        for d in [x[0] for x in os.walk(root)]:   # the whole list first: the walk itself opens the directories
            rel = os.path.relpath(d, root)
            rel = "" if rel == "." else rel + "/"
            self.dirs += [rel] * (3 if rel.split("/")[0] in CODE else 2)
            self.add(d, OPEN, ("in", rel))
        self.add(out, CREATE | CLOSE_WRITE, ("out", out))

    def add(self, d, mask, what):
        w = self.libc.inotify_add_watch(self.fd, os.fsencode(d), mask)
        if w < 0:
            raise Failed(f"inotify: {d}: {os.strerror(ctypes.get_errno())}")
        self.wd[w] = what

    def unit(self, script, path):
        if script in self.units:
            self.bad.append(f"{script} ran twice")
        self.units[script] = {"reads": {CDIR + script} if os.path.isfile(os.path.join(self.root, CDIR, script)) else set(),
                              "log": path, "ended": path is None}
        if script in self.handed and path:
            self.units[script]["reads"] |= self.units[self.stack[-1][1]]["reads"]

    def event(self, w, mask, name):
        if mask & OVERFLOW:
            self.bad.append("the kernel's queue of events ran over")
            return
        kind, d = self.wd.get(w, (None, None))
        if kind == "out":
            path = os.path.join(d, name)
            if mask & CREATE and mask & ISDIR:
                if name == "fuzz":   # run_fuzz_controls.sh inside run_controls.sh starts scripts of its own
                    self.add(path, CREATE | CLOSE_WRITE, ("out", path))
            elif mask & CREATE and name in self.starts:
                self.unit(self.starts[name], path)
                self.stack.append((path, self.starts[name]))
            elif mask & CLOSE_WRITE and name in self.starts:
                if not any(p == path for p, _ in self.stack):   # a second run into the same file: nothing told its start
                    self.bad.append(f"{self.starts[name]} ran twice")
                self.units[self.starts[name]]["ended"] = True
                self.stack = [x for x in self.stack if x[0] != path]
        elif kind == "in" and mask & OPEN and (name or not d):   # the open of a directory is told by its parent's watch too
            rel = d + name + ("/" if mask & ISDIR and name else "")
            if rel == "DEPLOYED_MANIFEST.sha256":
                self.passes = [p for p in self.passes if time.monotonic() - p.at < 20] + [Digest(self.order, self.dirs)]
            elif not any(p.takes(rel) for p in self.passes):
                if rel in self.known or rel.endswith("/") or not rel:
                    self.units[self.stack[-1][1]]["reads"].add(rel or "/")

    def drain(self, wait):
        while select.select([self.fd], [], [], wait)[0]:
            data, p = os.read(self.fd, 1 << 20), 0
            while p < len(data):
                w, mask, _, n = struct.unpack_from("iIII", data, p)
                self.event(w, mask, os.fsdecode(data[p + 16:p + 16 + n].rstrip(b"\0")))
                p += 16 + n


def verdicts(path):
    with open(path, errors="replace") as f:
        return {m[1]: m[2] for m in map(VERDICT.match, f) if m}


def watch(to, top, out, log, cmd):
    root = os.path.realpath(".")
    if os.path.exists(to) or os.path.exists(out):
        raise Failed(f"{to} or {out} exists")
    if not os.path.isfile("DEPLOYED_MANIFEST.sha256"):
        raise Failed("the current directory is no deployment (no DEPLOYED_MANIFEST.sha256)")
    if (os.path.realpath(out) + "/").startswith(root + "/"):
        raise Failed("OUTDIR lies in the harness")
    os.makedirs(out)
    n = Notes(root, top, os.path.realpath(out))
    with open(log, "wb") as lf:
        p = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT)
        while p.poll() is None:
            n.drain(0.2)
    n.drain(0.5)
    n.bad += [f"{s} did not end" for s, u in n.units.items() if not u["ended"]]
    own = {i for s, u in n.units.items() if u["log"] for i in verdicts(u["log"])}
    for s, u in n.units.items():
        v = verdicts(u["log"] or log)
        u["ids"] = v if u["log"] else {i: x for i, x in v.items() if i not in own}
        u["reads"] = sorted(u["reads"])
    with open("DEPLOYED_COMMIT") as f:
        commit = f.read().strip()
    with open(to, "x") as f:
        json.dump({"commit": commit, "exit": p.returncode, "bad": n.bad, "units": n.units}, f, indent=1)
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


def show(runs):
    """runs: script -> (commit, ids, files)."""
    print("# The last whole run of each control script, and what it opened: scripts/freeze_table.py (its head says how to read this).")
    num, files = {}, {}
    for k, s in enumerate(sorted(runs), 1):
        num[s] = k
        print("S", k, s, runs[s][0], *sorted(runs[s][1]))
        for f in runs[s][2]:
            files.setdefault(f, []).append(k)
    for f in sorted(files):
        ks, out = sorted(files[f]), []
        for k in ks:   # 1 2 3 7 -> 1-3 7
            if out and out[-1][1] == k - 1:
                out[-1][1] = k
            else:
                out.append([k, k])
        print(f"F {json.dumps(f) if re.search(r'[^!-~]', f) else f}", *(f"{a}-{b}" if a < b else a for a, b in out))
    return 0


def parse(text, what):
    runs, byno = {}, {}
    for ln in text.splitlines():
        try:
            if ln.startswith("S "):
                _, k, s, c, *ids = ln.split()
                if not re.fullmatch(r"[0-9a-f]{40}", c) or s in runs or int(k) in byno:
                    raise ValueError
                runs[s] = byno[int(k)] = (c, ids, set())
            elif ln.startswith("F "):
                f, ks = json.JSONDecoder().raw_decode(ln[2:]) if ln[2] == '"' else (ln.split()[1], None)
                ks = ln[2 + ks:].split() if ks is not None else ln.split()[2:]
                for k in ks:
                    a, _, b = k.partition("-")
                    for i in range(int(a), int(b or a) + 1):
                        byno[i][2].add(f)
            elif ln and not ln.startswith("#"):
                raise ValueError
        except (ValueError, KeyError, IndexError):
            raise Failed(f"{what}: this line cannot be read: {ln[:100]}") from None
    if not runs or not all(r[2] for r in runs.values()):
        raise Failed(f"{what} names no control script, or one without a file")
    return runs


def record(commit, notes):
    full, runs = commit_of(commit), {}
    for p in notes:
        with open(p) as f:
            d = json.load(f)
        if d["bad"] or not full.startswith(d["commit"]) or len(d["commit"]) < 7:
            raise Failed(f"{p}: " + ("; ".join(d["bad"]) or f"made on {d['commit']}, not on {full[:7]}"))
        for s, u in d["units"].items():
            wrong = sorted(f"{i} {v}" for i, v in u["ids"].items() if v != "OK")
            if wrong or not (u["ids"] or s.endswith("rehearsal.sh") and d["exit"] == 0):
                print(f"freeze_table: {s} in {p} is no whole run: {', '.join(wrong) or 'no verdict line'}", file=sys.stderr)
                continue
            runs[s] = (full, list(u["ids"]), set(u["reads"]))
    return show(runs)


def reasons(run, diff):
    """What has changed among the files of a run. DIFF: file -> the letter of git diff --name-status."""
    out = []
    for f, how in sorted(diff.items()):
        up = f.rpartition("/")[0] + "/"
        if TEXT.search(f):
            continue
        if f in run[2]:
            out.append(f)
        elif how in "AD" and up in run[2]:
            out.append(f"{f} ({'added' if how == 'A' else 'gone'}; it had listed {up})")
    return out


def table(rev):
    head = commit_of(rev)
    runs = parse(git("show", f"{head}:{RECORD}"), RECORD)
    names = git("ls-tree", "-r", "--name-only", head, "--", CDIR).split("\n")
    scripts = {n[len(CDIR):] for n in names if re.fullmatch(re.escape(CDIR) + r"(c\d+|run_|multihost)\w*\.sh", n)}
    scripts -= {p for p, s in PART_OF.items() if s in runs and CDIR + p in runs[s][2]}
    print(f"freeze table for {head}")
    again, diffs = 0, {}
    for s in sorted(scripts | set(runs)):
        if s not in runs:
            why = ["no whole run in the record"]
        else:
            c = runs[s][0]
            if c not in diffs:
                z = git("diff", "--name-status", "--no-renames", "-z", commit_of(c), head).split("\0")
                diffs[c] = dict(zip(z[1::2], z[0::2]))
            why = reasons(runs[s], diffs[c]) if s in scripts or s.endswith("rehearsal.sh") else []
        again += bool(why)
        print(f"{'AGAIN' if why else 'ok   '} {s}" + (f": last whole run on {runs[s][0][:7]}, {len(runs[s][1])} control(s)" if s in runs else ""))
        for w in why[:12]:
            print(f"        {w}")
        if len(why) > 12:
            print(f"        and {len(why) - 12} more")
    texts = sorted({f for d in diffs.values() for f in d if TEXT.search(f)})
    if texts:
        print(f"left out: {len(texts)} text or evidence file(s) changed: {' '.join(texts[:8])}{' ...' if len(texts) > 8 else ''}")
    opened = set().union(*(r[2] for r in runs.values()))
    for f in sorted({f for d in diffs.values() for f in d} - opened):
        if not TEXT.search(f) and f.rpartition("/")[0] + "/" not in opened:
            print(f"note  {f} has changed, and no run in the record opened it")
    print(f"freeze table: {len(scripts | set(runs))} scripts, {again} to run again")
    return 1 if again else 0


def readers(files):
    with open(RECORD) as f:
        runs = parse(f.read(), RECORD)
    for f in files:
        got = [s for s in sorted(runs) if f in runs[s][2]]
        print(f"{f}: {len(got)} of {len(runs)}", *got)
    return 0


def main(a):
    if a[:1] == ["watch"] and len(a) > 6 and a[5] == "--":
        return watch(*a[1:5], a[6:])
    if a[:1] == ["record"] and len(a) > 2:
        return record(a[1], a[2:])
    if a[:1] == ["merge"] and len(a) == 3:
        with open(a[1]) as f, open(a[2]) as g:
            return show({**parse(f.read(), a[1]), **parse(g.read(), a[2])})
    if a[:1] == ["table"] and len(a) < 3:
        return table(a[1] if len(a) == 2 else "HEAD")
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
