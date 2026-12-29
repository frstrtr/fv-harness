#!/usr/bin/env python3
"""oracle_mutants.py — does the campaign notice when a rule of the model is changed?

  scripts/oracle_mutants.py --lean-project DIR --cmake-dir DIR --target NAME --runs N --out DIR
        [--lang L] [--impl-dir DIR] [--time SECONDS] [--cmake-arg -DNAME=VALUE ...]   as for fuzz/run_fuzz.sh
        [--tries N]       campaigns for each change (default 1), each with a seed of its own
        [--corpus DIR]    start each campaign from a copy of these inputs (default: from none)
        [--only NAME,...] these mutants alone (as in the mutation module: transfer_mut2)

For the owner of a spec, before a binding is signed. A PASS says that the implementation and the oracle gave the same
answers. It does not say that the campaign could have seen a difference. So: take the mutants of the spec's own mutation
module, build the oracle from the model with one of them in place, leave everything else as it is, and run a short
campaign. It has to end with the comparison's mismatch.

The result of a change is one of
  SEEN               the comparison reported a mismatch;
  STOPPED            noticed, but not by the comparison: a campaign ended on an input for another reason, which is printed
                     (the binding cannot write the changed answer, `same` calls two states equal that differ, a crash,
                     an input over its time). A campaign that somebody
                     else ended (killed, no memory left on the host), or a TVM executor over its time, is ERROR;
  NOT SEEN           not shown by this campaign: no mismatch within the budget. This is a fact about the campaign and its
                     budget; it does not say that the binding is wrong;
  NOT IN THE ORACLE  no export uses the changed function, or the oracle's compiled code is the same: nothing was run;
  EQUIVALENT         the owner lists the mutant in mutation.equivalent: nothing was run;
  ERROR              no result: the changed model does not build, a campaign did not finish, or the like.
Without a change the same campaign has to PASS first; else nothing else is run.

It gives a report and no verdict: OUT/oracle-mutants.XXXXXXXX/report.txt and report.json, and beside them each campaign's
records. All campaigns are drafts of fuzz/run_fuzz.sh (--draft), on a copy of the project without spec/coupling.pins. The
project, the fuzz directory, the implementation and the given corpus are only read. An input found with a changed oracle
stays in the run directory: it is not one for the project's corpus. At the end each is tried once more without a change: if one
differs then too, the project has a fault that the first campaign missed; a line of its own says so, and the exit is 33. scripts/evidence_guard.py refuses the report.

What it does not show: a change that the generator has no pattern for (`*`, `/`, most numbers: the line "passed over" counts them);
a mistake that the model and the implementation share; a rule that the model does not have; how well a
rule is explored, since one input is enough for SEEN.

Exit, never one of the gate's (0 PASS, 1 FAIL, 2 BLOCKED, 3 ERROR):
  30  every change that reaches the oracle was SEEN; with --only, every one of those asked for, and the last line and
      report.json ("asked") say how many of the module's mutants that is
  31  the report is complete, and at least one change is NOT SEEN or STOPPED
  32  REFUSED before anything ran: usage, or a project without a mutation module that is up to date
  33  ERROR: the unchanged campaign did not PASS, the project itself differs on an input that was found, at least one change has no result, or the command was stopped
"""
import argparse
import hashlib
import json
import os
import pathlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time


def no_report(kind, e, _):
    """Whatever nobody caught, a full disk or a closed output among it: 33, since Python's own 1 is the gate's FAIL."""
    try:
        print(f"ORACLE-MUTANTS ERROR: no complete report: {kind.__name__}: {e}", file=sys.stderr, flush=True)
    finally:
        os._exit(33)


sys.excepthook = no_report

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.dont_write_bytecode = True
import spec_mutate  # noqa: E402  (the generator's own reading of the model: sites, headers, names)

MARK = "DEVELOPMENT RUN — NOT COUNTABLE"   # evidence_guard.py refuses a file with a line that starts with it
ENDED = {128 + s for s in (signal.SIGHUP, signal.SIGINT, signal.SIGKILL, signal.SIGTERM)}   # the exit of a process that somebody else ended
REPLAYS = ("regression replay failed", "retention replay ")   # the driver's words: before the campaign, and after it with the inputs made for the classes
SEEN, STOPPED, NOT_SEEN, OUTSIDE, EQUIV, ERROR = "SEEN", "STOPPED", "NOT SEEN", "NOT IN THE ORACLE", "EQUIVALENT", "ERROR"
HEAD = re.compile(r"^/-- mutant (\d+) of `([^`]+)`: (\S+) at (\S+):(\d+): `.*` -/$", re.M)

# Which definitions the exports use, from the compiled environment: every constant in the type or the value of one, and so on.
# A project constant without a value to follow (opaque, partial, an implemented_by) prints OPAQUE: then nothing is left out.
REACH = """import Lean
%s
open Lean
run_cmd do
  let env ← getEnv
  let mine (n : Name) : Bool := match env.getModuleIdxFor? n with
    | some i => %s.contains env.header.moduleNames[i.toNat]!
    | none => false
  let mut todo : Array Name := #[]
  for (n, _) in env.constants.map₁.toList do
    if mine n then IO.println s!"NAME {n}"
    if (getExportNameFor? env n).isSome && mine n then
      todo := todo.push n
      IO.println s!"EXPORT {n}"
  let mut seen : NameSet := {}
  while !todo.isEmpty do
    let n := todo.back!
    todo := todo.pop
    if seen.contains n then continue
    seen := seen.insert n
    if mine n then IO.println s!"REACHED {n}"
    let some c := env.find? n | continue
    let value := match c with
      | .defnInfo v => some v.value
      | .thmInfo v => some v.value
      | _ => none
    if mine n && ((Compiler.getImplementedBy? env n).isSome || (match c with | .opaqueInfo _ | .axiomInfo _ => true | _ => false)) then
      IO.println s!"OPAQUE {n}"
    for m in c.type.getUsedConstants ++ (value.map (·.getUsedConstants)).getD #[] do
      unless seen.contains m do todo := todo.push m
  IO.println "END"
"""


class Refused(Exception):
    pass


class NoResult(Exception):
    pass


def line(text, n=300):   # one line, whatever the text holds
    return re.sub(r"[\x00-\x1f\x7f]+", " ", str(text)).strip()[:n]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def mutants(project):
    """The list of the mutation module, each with the model's text that has this one change in place. The module must be what
    the generator prints now, and a change must be the module's own: the changed definition, renamed, stands in it."""
    try:
        cfg = json.loads((project / "comparator.json").read_text())["mutation"]
        module = project / "spec/challenge" / (cfg["module"].replace(".", "/") + ".lean")
        listed, src = module.read_text(), (project / cfg["model_file"]).read_text()
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as e:
        raise Refused(f"comparator.json has no mutation section with a module and a model that can be read ({type(e).__name__}: {e})")
    p = subprocess.run([sys.executable, "-I", "-B", str(HERE / "spec_mutate.py"), str(project)], capture_output=True, text=True)
    if p.returncode != 0:
        raise Refused(line(p.stderr))
    if p.stdout != listed:
        raise Refused(f"{module.relative_to(project)} is not what scripts/spec_mutate.py prints for this model: make it again first")
    equivalent = {e["mutant"] for e in cfg.get("equivalent") or []}
    out = []
    for h in HEAD.finditer(listed):
        k, fn, kind, path, no = int(h[1]), h[2], h[3], h[4], int(h[5])
        start, end = spec_mutate.def_block(src, fn)
        block = src[start:end].rstrip() + "\n"
        i, pid, old, new = spec_mutate.sites(block, spec_mutate.header_end(block))[k - 1]
        text = src[:start + i] + new + src[start + i + len(old):]
        name = f"{fn}_mut{k}"
        a, b = src.split("\n"), text.split("\n")
        if pid != kind or path != cfg["model_file"] or [n for n in range(1, len(a) + 1) if len(a) != len(b) or a[n - 1] != b[n - 1]] != [no] \
                or not listed.startswith(spec_mutate.rename(block[:i] + new + block[i + len(old):], {fn: name}), h.end() + 1):
            raise Refused(f"{name}: the change in the model is not the one in {module.relative_to(project)}")
        out.append({"name": name, "function": f"{cfg['namespace']}.{fn}", "kind": kind, "line": no, "was": a[no - 1].strip(),
                    "now": b[no - 1].strip(), "equivalent": name in equivalent, "text": text})
    if not out:
        raise Refused("the mutation module lists no mutant")
    return cfg, out


def result(rc, detail, on_input):
    """What a campaign with a changed oracle says. RC and DETAIL are the driver's; ON_INPUT: a process of it ended on an input."""
    if rc == 0:
        return NOT_SEEN
    if rc == 1:
        return SEEN if re.search(r"(^|: )oracle/implementation mismatch", detail) else STOPPED
    if rc == 3 and detail.startswith("setup: `same` must be bit-exact"):
        return STOPPED   # `same` missed the change, and the driver, which looks behind it, did not
    killed = re.fullmatch(r"fuzzer exited (\d+)", detail)
    if rc != 3 or not on_input or killed and int(killed[1]) in ENDED or detail.endswith("the executor's time, not a finding"):
        return ERROR   # nobody noticed the change: the machine or somebody else ended the campaign
    return STOPPED


class Runs:
    def __init__(self, a, top, cfg):
        self.a, self.top, self.cfg, self.child = a, top, cfg, None
        self.spec = top / "project"   # what a lock of the project would list, without the signed facts of a binding
        manifest = top / "project.manifest"
        self.call([str(HERE / "spec_lock.sh"), "lock", str(a.lean_project), str(manifest)], top / "manifest.log", Refused, "spec_lock.sh refuses this tree")
        for rel in (l.split("  ", 1)[1] for l in manifest.read_text().splitlines()):
            if rel != "spec/coupling.pins":
                (self.spec / rel).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(a.lean_project / rel, self.spec / rel)
        self.model = self.spec / cfg["model_file"]

    def call(self, cmd, log, error=None, what=""):
        """Run CMD in a session of its own, so that all of it can be stopped; its exit status."""
        with open(log, "ab") as f:
            self.child = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=f, stderr=subprocess.STDOUT, start_new_session=True)
            rc = self.child.wait()
            self.child = None
        if rc != 0 and error:
            raise error(f"{what}: {line(' '.join(log.read_text(errors='replace').splitlines()[-2:]))}")
        return rc

    def stop(self):
        if self.child:
            for s in (signal.SIGTERM, signal.SIGKILL):
                try:
                    os.killpg(self.child.pid, s)
                    self.child.wait(20)
                except (ProcessLookupError, subprocess.TimeoutExpired):
                    pass

    def code(self, run):
        """A digest of the C code that Lean made of the project's modules, the mutation module and the challenge aside."""
        aside = {self.cfg["module"], json.loads((self.spec / "comparator.json").read_text()).get("challenge_module")}
        ir, h, n = run / "oracle_project/.lake/build/ir", hashlib.sha256(), 0
        for p in sorted(ir.rglob("*.c")):
            rel = p.relative_to(ir)
            if ".".join(rel.with_suffix("").parts) not in aside:
                h.update(f"{rel} {sha(p)}\n".encode())
                n += 1
        return h.hexdigest() if n else None

    def campaign(self, name, text, keep=False, corpus=None, inputs=None):
        """One draft campaign with TEXT as the model, from a copy of CORPUS and with INPUTS (else the owner's): (result, record)."""
        a, d = self.a, self.top / name
        d.mkdir()
        self.model.write_text(text)
        self.call([str(HERE / "spec_lock.sh"), "lock", str(self.spec), str(d / "draft.sha256")], d / "manifest.log", NoResult, "no manifest")
        if corpus or a.corpus:
            shutil.copytree(corpus or a.corpus, d / "corpus")
        else:
            (d / "corpus").mkdir()
        run, t0 = d / "run", time.monotonic()
        cmd = [str(HERE.parent / "fuzz/run_fuzz.sh"), "--draft", "--no-merge", "--lang", a.lang, "--lean-project", str(self.spec), "--lock", str(d / "draft.sha256"),
               "--cmake-dir", str(a.cmake_dir), "--target", a.target, "--runs", str(inputs or a.runs), "--corpus", str(d / "corpus"), "--out", str(run)]
        cmd += ["--time", str(a.time)] if a.time else []
        cmd += ["--impl-dir", str(a.impl_dir)] if a.impl_dir else []
        for x in a.cmake_arg:
            cmd += ["--cmake-arg", x]
        rc = self.call(cmd, d / "run_fuzz.out")
        try:
            j = json.loads((run / "fuzz.json").read_text())
        except (OSError, ValueError):
            j = {}
        try:   # 1: a process of the campaign ended on an input
            on_input = json.loads((run / "merge.json").read_text()).get("rc") == 1
        except (OSError, ValueError):
            on_input = False
        detail = line(j.get("detail") or f"no fuzz.json (exit {rc}): {(d / 'run_fuzz.out').read_text(errors='replace')[-200:]}")
        rec = {"exit": rc, "detail": detail, "seed": j.get("seed"), "inputs": j.get("total_executions"), "seconds": round(time.monotonic() - t0),
               "code": self.code(run) if run.is_dir() else None, "records": str(d.relative_to(self.top))}
        if j.get("exit") != rc or not str(j.get("verdict", "")).startswith("DRAFT "):
            res = ERROR
        else:
            res = result(rc, detail, on_input)
        if res == SEEN and not detail.startswith(REPLAYS):   # the driver does not count a batch that failed: the last count printed in it
            try:
                n = re.findall(r"(?m)^#(\d+)", (run / "campaign.log").read_text(errors="replace"))
            except OSError:
                n = []
            rec["inputs"], rec["at_least"] = (rec["inputs"] or 0) + (int(n[-1]) if n else 0), True
        if not keep:
            self.slim(d)
        return res, rec

    def slim(self, d):
        """Keep the logs, the records and the failing inputs of a campaign, not what it built."""
        def again(f, path, _):
            os.chmod(os.path.dirname(path), 0o700)
            if not os.path.islink(path):   # not what it points to
                os.chmod(path, 0o700)
            f(path)
        for p in [d / "corpus", *(d / "run").glob("*")]:
            if p.is_dir() and not p.is_symlink() and p.name not in ("artifacts", "kept"):
                shutil.rmtree(p, onerror=again)

    def again(self, results, model):
        """Every input that a changed campaign ended on, once more, without a change. One that differs then too was no answer to the
        change: the project itself has the fault, and the unchanged campaign had missed it. None: no such input."""
        found, self.without = self.top / "found-inputs", 0
        for x in (x for m in results for x in m["campaigns"] if x["result"] in (SEEN, STOPPED) and not x["detail"].startswith(REPLAYS[0])):
            self.without, left = self.without + 1, False
            for p in sorted((self.top / x["records"] / "run/artifacts").glob("*")):
                if p.is_file() and not p.is_symlink() and "slow-unit-" not in p.name:
                    found.mkdir(exist_ok=True)
                    shutil.copyfile(p, found / hashlib.sha1(p.read_bytes()).hexdigest())
                    left = True
            self.without -= left
        return (len(list(found.iterdir())), *self.campaign("found-again", model, corpus=found, inputs=1)) if found.is_dir() else None

    def reached(self, run):
        """The names of all definitions of the project, and of those that an export uses; None for these: cannot be told, so none
        is left out."""
        lib = run / "oracle_project/.lake/build/lib/lean"
        mods = sorted(".".join(p.relative_to(lib).with_suffix("").parts) for p in lib.rglob("*.olean"))
        d = self.top / "reach"
        d.mkdir()
        (d / "Reach.lean").write_text(REACH % ("\n".join(f"import {m}" for m in mods), "#[" + ", ".join(f"`{m}" for m in mods) + "]"))
        self.call(["/bin/bash", "-c", 'set -u; . "$1/lib.sh"; export TMPDIR="$2"; sbx --ro "$2" --ro "$3" --env LEAN_PATH "$3" -- "$LEAN_TC/bin/lean" "$2/Reach.lean"',
                   "reach", str(HERE), str(d), str(lib)], d / "reach.log", NoResult, "the exports of the oracle cannot be read (reach/reach.log)")
        lines = (d / "reach.log").read_text().splitlines()
        if "END" not in lines or not any(l.startswith("EXPORT ") for l in lines):
            raise NoResult("the exports of the oracle cannot be read (reach/reach.log)")
        names, used = ({l.split(" ", 1)[1] for l in lines if l.startswith(k)} for k in ("NAME ", "REACHED "))
        return names, None if any(l.startswith("OPAQUE ") for l in lines) else used


def main():
    ap = argparse.ArgumentParser(prog="oracle_mutants.py", allow_abbrev=False, usage=__doc__.split("\n\n")[1], add_help=False)
    for f in ("--lean-project", "--cmake-dir", "--out"):
        ap.add_argument(f, required=True, type=pathlib.Path)
    ap.add_argument("--target", required=True)
    ap.add_argument("--runs", required=True, type=int)
    ap.add_argument("--impl-dir", type=pathlib.Path)
    ap.add_argument("--corpus", type=pathlib.Path)
    ap.add_argument("--lang", default="cpp")
    ap.add_argument("--time", type=int)
    ap.add_argument("--tries", type=int, default=1)
    ap.add_argument("--only")
    ap.add_argument("--cmake-arg", action="append", default=[])
    ap.error = lambda m: (_ for _ in ()).throw(Refused(m))
    runs, out, results, base, left = None, None, [], None, {}

    def say(text):
        print(text, flush=True)
        if out:
            with open(out / "report.txt", "a") as f:
                f.write(text + "\n")

    def end(code, why):
        for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            signal.signal(s, signal.SIG_IGN)
        if runs:
            runs.stop()
        part = f" OF THOSE ASKED FOR ({len(todo)} of {listed} mutants)" if code in (30, 31) and len(todo) < listed else ""
        say(f"ORACLE-MUTANTS {({30: 'ALL SEEN', 31: 'COMPLETE', 32: 'REFUSED'}).get(code, 'ERROR')}{part}: {why}")
        if out:
            (out / "report.json").write_text(json.dumps({"development": {"countable": False, "kind": "oracle mutants"}, "exit": code, "why": why,
                "asked": {"mutants": len(todo), "of": listed, "all": len(todo) == listed},
                "passed_over": left, "budget": {"runs": a.runs, "time": a.time, "tries": a.tries, "corpus": str(a.corpus) if a.corpus else None}, "lang": a.lang, "target": a.target,
                "unchanged": base, "changes": results}, indent=1, ensure_ascii=False) + "\n")
            print(f"report {out}/report.txt")
        return code

    def stopped(signum, _):
        raise NoResult(f"stopped by {signal.Signals(signum).name}")
    for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(s, stopped)
    say(f"{MARK} (scripts/oracle_mutants.py): a report about a campaign, no verdict")
    try:
        a = ap.parse_args()
        for f in ("lean_project", "cmake_dir", "out", "impl_dir", "corpus"):
            v = getattr(a, f)
            if v is not None:
                if not v.is_dir():
                    raise Refused(f"--{f.replace('_', '-')} {v} is not a directory")
                setattr(a, f, v.resolve())
        if a.runs < 1 or a.tries < 1 or (a.time is not None and a.time < 1):
            raise Refused("--runs, --time and --tries take whole numbers from 1")
        for d in (a.lean_project, a.cmake_dir, a.impl_dir, a.corpus):
            if d and (a.out == d or d in a.out.parents):
                raise Refused(f"--out is inside {d}, which is only read")
        cfg, todo = mutants(a.lean_project)
        if a.only:
            unknown = set(a.only.split(",")) - {m["name"] for m in todo}
            if unknown:
                raise Refused(f"--only: no mutant {' '.join(sorted(unknown))} in the mutation module")
        listed, todo = len(todo), [m for m in todo if not a.only or m["name"] in a.only.split(",")]
        out = pathlib.Path(tempfile.mkdtemp(prefix="oracle-mutants.", dir=a.out))
        (out / "report.txt").write_text(f"{MARK} (scripts/oracle_mutants.py): a report about a campaign, no verdict\n")
        runs = Runs(a, out, cfg)
        model = runs.model.read_text()
        say(f"{len(todo)} of {listed} mutants of {cfg['model_file']}; for each {a.tries} campaign(s) of {a.runs} inputs, target {a.target} ({a.lang}), "
            + (f"from a copy of {a.corpus}" if a.corpus else "from an empty corpus"))
        for fn in spec_mutate.model_functions(model):
            block = model[slice(*spec_mutate.def_block(model, fn))]
            for kind, k in spec_mutate.passed(block, spec_mutate.header_end(block)).items():
                left[kind] = left.get(kind, 0) + k
        over = f"; the generator passes over {sum(left.values())} places of the model" if left else ""
        if left:
            say(f"passed over        {', '.join(f'{k} x {kind}' for kind, k in left.items())}: no pattern changes these places of the model, so no line below speaks about them")
        base = []
        for t in range(1, a.tries + 1):
            res, rec = runs.campaign(f"unchanged-{t}", model, keep=t == 1)
            base.append(rec)
            if res != NOT_SEEN:
                raise NoResult(f"without a change the campaign does not PASS, so no result would mean anything: {rec['detail']}")
            say(f"unchanged          no mismatch in {rec['inputs']} inputs, {rec['seconds']} s with the build")
        there, reached = runs.reached(out / "unchanged-1/run")
        runs.slim(out / "unchanged-1")
        if reached is None:
            say("the exports use a definition that has no text to follow (opaque, partial, implemented_by): no change is left out as NOT IN THE ORACLE for its name")
        if base[0]["code"] is None:
            raise NoResult("the oracle's compiled code was not found")
        for m in todo:
            text = m.pop("text")
            tries, why = [], ""
            if m.pop("equivalent"):
                res, why = EQUIV, "listed in mutation.equivalent"
            elif m["function"] not in there:
                res, why = ERROR, f"the compiled spec has no definition {m['function']}, so nobody can tell whether an export uses it; does the model define it in a namespace of its own?"
            elif reached is not None and m["function"] not in reached:
                res, why = OUTSIDE, f"no export uses {m['function']}"
            else:
                got = []
                for t in range(1, a.tries + 1):
                    r, rec = runs.campaign(f"{m['name']}-{t}", text)
                    if r != ERROR and rec["code"] == base[0]["code"]:
                        r, rec["detail"] = OUTSIDE, "the oracle's compiled code is the same with this change"
                    elif r != ERROR and rec["code"] is None:
                        r, rec["detail"] = ERROR, "the oracle's compiled code was not found"
                    got.append(r)
                    tries.append({"result": r, **rec})
                    if r in (OUTSIDE, ERROR):
                        break
                res = next(r for r in (ERROR, OUTSIDE, SEEN, STOPPED, NOT_SEEN) if r in got)
                why = "; ".join(f"after at least {x['inputs']} inputs" if x["result"] == SEEN and x.get("at_least") else
                                f"after the {x['inputs']} inputs of the campaign, in the replay of those made for the classes" if x["result"] == SEEN and x["detail"].startswith(REPLAYS[1]) else "at once, in the replay before the campaign" if x["result"] == SEEN else
                                f"not shown by this campaign ({x['inputs']} inputs)" if x["result"] == NOT_SEEN else x["detail"] for x in tries)
                if len(set(got)) > 1:
                    why = f"{res} in {got.count(res)} of {len(got)} campaigns: {why}"
            results.append({"result": res, **m, "why": why, "campaigns": tries})
            say(f"{res:<18} {m['name']} ({m['kind']}) line {m['line']}: {line(m['now'])}\n{'':<18} {why}")
        n = {r: [x["name"] for x in results if x["result"] == r] for r in (SEEN, STOPPED, NOT_SEEN, OUTSIDE, EQUIV, ERROR)}
        ran = len(n[SEEN]) + len(n[STOPPED]) + len(n[NOT_SEEN])
        say(f"\nSEEN {len(n[SEEN])} of the {ran} changes with a result; STOPPED {len(n[STOPPED])}, NOT SEEN {len(n[NOT_SEEN])}. "
            f"Without one: NOT IN THE ORACLE {len(n[OUTSIDE])}, EQUIVALENT {len(n[EQUIV])}, ERROR {len(n[ERROR])}")
        if ran and not n[SEEN]:
            say("NO CHANGE OF THE MODEL WAS NOTICED BY THE COMPARISON. Does the binding compare with the oracle at all?")
        if n[NOT_SEEN]:
            say("For each NOT SEEN, in this order: does the binding compare what this rule changes? Can its input reader make a case where the rule "
                "matters? Is the case rare (more --runs, --tries)? Or is the changed model the same on every input (mutation.equivalent)?")
        once_more = runs.again(results, model)
        if runs.without:
            say(f"{runs.without} campaign(s) that ended on a change left no input to try again without it (see their records).")
        if once_more:
            count, res, again = once_more
            if res in (SEEN, STOPPED):
                say(f"A FINDING ABOUT THE PROJECT: without any change, an input that this run found ends the campaign too: {again['detail']}. The first campaign had missed it. "
                    f"All inputs found: {out}/found-inputs. Look at this one first (found-again/run); the results above may be this fault's and not the change's")
                return end(33, "the project itself differs from its model on an input that this run found")
            if res != NOT_SEEN:
                return end(33, f"the inputs found could not be tried again without a change: {again['detail']}")
            say(f"Without a change, none of the {count} inputs found shows a difference.")
        if n[ERROR]:
            return end(33, f"no result for {' '.join(n[ERROR])}")
        if not ran:
            return end(31, "no change reaches the oracle: this says nothing about the campaign")
        if n[NOT_SEEN] or n[STOPPED]:
            return end(31, f"not seen by the comparison: {' '.join(n[NOT_SEEN] + n[STOPPED])}")
        return end(30, f"the comparison noticed each of the {ran} changes that reach the oracle{over}")
    except Refused as e:
        return end(32, line(e))
    except NoResult as e:
        return end(33, line(e))
    except Exception as e:  # noqa: BLE001  (a fault of this command is no result)
        return end(33, f"{type(e).__name__}: {line(e)}")


if __name__ == "__main__":
    sys.stdout.flush()   # no output at all: no_report
    code = main()
    sys.stdout.flush()
    os._exit(code)   # nothing after this can change it
