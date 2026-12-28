"""formal_task.py — the orchestrator's state machine for [FORMAL] tasks (spec §3).

    formal_task.py init      TASK --project DIR --lock LOCK --cmake-dir DIR --target NAME
                             [--impl-dir DIR] [--budget K] [--max-attempts N]
                             [--same-failure-wall on|off] [--fuzz-runs N | --fuzz-time S]
    formal_task.py set       TASK [--budget K] [--max-attempts N] [--same-failure-wall on|off]
    formal_task.py spec-lock TASK            # SPEC_LOCK: the human-set lock matches; record digests
    formal_task.py decompose TASK --by WHO   # DECOMPOSE done: record the skeleton and its stubs
    formal_task.py discharge TASK            # Tier 2 on every open stub; walls go back to DECOMPOSE
    formal_task.py audit     TASK            # scripts/verify_proof.sh; failure -> DECOMPOSE
    formal_task.py couple    TASK            # fuzz/run_fuzz.sh; a mismatch opens a C++ bugfix task
    formal_task.py close     TASK [--reduced-coverage REASON] [--unsigned-binding REASON]  # closure bundle: closure.json
                                             # + closure.md; a record with reduced coverage, and a binding the spec
                                             # owner has not signed, each stay in CLOSE (exit 11) without their reason
    formal_task.py run       TASK [the same two options]       # discharge -> audit -> couple -> close until a stop
    formal_task.py status    TASK

States: SPEC_LOCK, DECOMPOSE, DISCHARGE, AUDIT, COUPLE, CLOSED, plus REHEARSED (the pre-sign rehearsal's end
in place of CLOSED: never a closure, nothing is legal from it; see rehearsal_check), NOT_COUNTABLE (the same for a
development run under FV_DEV_HARNESS; see harness_refusal) and the halts BLOCKED (trusted
files changed: the human must act), CPP_BUGFIX (the C++ disagrees with the oracle; spec/challenge
is never touched) and ERROR. Each command checks that it is legal in the current state and
appends to the task's history. Task directories live in $FV_ROOT/tasks/TASK.

Escalation (DISCHARGE): each stub gets up to max_attempts dispatches of K samples (defaults
TIER2_MAX_ATTEMPTS=1, TIER2_BUDGET=4 in config/tier2.env; per task via init/set). A stub walls
(back to DECOMPOSE for Tier 1) when its attempts are spent, or AT ONCE when every sample of an
attempt failed the same way (same_failure in the dispatcher report: all Mathlib-rejected, the
same unsolved goal, ...). The counters are kept in state.json "tier2_stats" and the closure bundle.

Exit: 0 step done; 10 needs Tier 1 (DECOMPOSE); 11 needs a human (BLOCKED, or a CLOSE refused for reduced coverage); 12 C++ bugfix
opened; 3 error or illegal transition; 4 another step is running on the task (nothing was changed); 1 a refused input
(a task name outside the allowed set, a task directory or FV_ROOT/tasks that is a symbolic link, a step lock that is
not a regular file with one link, a task directory that changed while its lock was taken, a task that appeared after
the lock check, a host that cannot track a step's descendants, a missing task) or an unexpected error; 128+N a step
ended by signal N (its processes ended first, as far as they could be).
"""
from __future__ import annotations

import argparse
import datetime
import fcntl
import hashlib
import importlib.util
import json
import os
import pathlib
import re
import secrets
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import threading
import time

sys.dont_write_bytecode = True   # before the imports below: a __pycache__ in the harness is refused (harness_state)
HARNESS = pathlib.Path(__file__).resolve().parent.parent
FV_ROOT = pathlib.Path(os.environ.get("FV_ROOT", pathlib.Path.home() / "fv-harness"))
spec = importlib.util.spec_from_file_location("dlp", HARNESS / "prover/dispatch_local_prover.py")
dlp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dlp)
spec = importlib.util.spec_from_file_location("coupling", HARNESS / "scripts/coupling.py")
coupling = importlib.util.module_from_spec(spec)
spec.loader.exec_module(coupling)
spec = importlib.util.spec_from_file_location("source_digests", HARNESS / "scripts/source_digests.py")
srcd = importlib.util.module_from_spec(spec)
spec.loader.exec_module(srcd)

LEGAL = {  # command -> states it may run from
    "spec-lock": {"SPEC_LOCK"},
    "decompose": {"DECOMPOSE"},
    "discharge": {"DISCHARGE"},
    "audit": {"AUDIT"},
    "couple": {"COUPLE"},
    "close": {"CLOSE"},
}
NEEDS_TIER1, NEEDS_HUMAN, CPP_BUGFIX = 10, 11, 12
# The command's own scratch directory (mode 700, made fresh by main() and removed after it: TASK/tmp for a step of an
# existing task, else FV_ROOT/tmp/<command>.XXXXXX): TMPDIR for every child (the trusted side's env -i included) and
# dir= for every temporary file here. The caller's TMPDIR is never used (control c143).
TASK_TMP: pathlib.Path | None = None
STEP_LOCK: int | None = None   # the task's step lock (TASK/step.lock), held by a running step
STEP_CMDS = ("spec-lock", "decompose", "discharge", "audit", "couple", "close", "run")


def tier2_defaults() -> dict:
    cfg = dlp.load_env(HARNESS / "config/tier2.env", dict(os.environ))
    return {"budget": int(cfg.get("TIER2_BUDGET", 4)), "max_attempts": int(cfg.get("TIER2_MAX_ATTEMPTS", 1)),
            "same_failure_wall": cfg.get("TIER2_SAME_FAILURE_WALL", "1") not in ("0", "off", "no", ""),
            "falsify": cfg.get("TIER2_FALSIFY", "1") not in ("0", "off", "no", "")}


STAT_KEYS = ("dispatches", "samples", "rounds", "completion_tokens", "seconds", "closed",
             "walls_budget", "walls_same_failure", "attempts_saved", "falsified", "refuted")


def now() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%S%z")


def sha256(p: pathlib.Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


class Task:
    def __init__(self, tid: str):
        self.dir = FV_ROOT / "tasks" / tid
        self.file = self.dir / "state.json"

    def load(self) -> dict:
        if not self.file.is_file():
            sys.exit(f"error: no task {self.dir.name}; run init first")
        return json.loads(self.file.read_text(encoding="utf-8"))

    def save(self, st: dict):
        """Replace state.json atomically: a new file in the task directory, written and synced, then renamed over the old
        one, so a reader sees the old or the new state, never a partial file."""
        data = json.dumps(st, indent=2, ensure_ascii=False).encode("utf-8")
        tmp = self.dir / f".state.json.{secrets.token_hex(8)}.tmp"   # a fresh name: never a stale file of a reused pid
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC, 0o666)
        try:
            try:   # keep the mode an existing state.json has (0600, say); a new one gets 0666 less the umask
                old = os.stat(self.file, follow_symlinks=False)
                if stat.S_ISREG(old.st_mode):   # never a link's own mode (0777)
                    os.fchmod(fd, stat.S_IMODE(old.st_mode))
            except FileNotFoundError:
                pass
            view = memoryview(data)
            while view:
                view = view[os.write(fd, view):]
            os.fsync(fd)
            os.close(fd); fd = -1
            os.replace(tmp, self.file)
        except BaseException:
            if fd >= 0:
                os.close(fd)
            try:
                os.unlink(tmp)
            except FileNotFoundError:
                pass
            raise
        dfd = os.open(self.dir, os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC)   # the rename itself survives a crash
        try:
            os.fsync(dfd)
        finally:
            os.close(dfd)

    def move(self, st: dict, to: str, note: str, **art):
        st["history"].append({"t": now(), "from": st["state"], "to": to, "note": note, **art})
        st["state"] = to
        self.save(st)
        print(f"[{st['task']}] {st['history'][-1]['from']} -> {to}: {note}")


def guard(st: dict, cmd: str):
    if st["state"] not in LEGAL[cmd]:
        print(f"error: '{cmd}' is not legal in state {st['state']} (legal from {sorted(LEGAL[cmd])})")
        sys.exit(3)


def solution_files(proj: pathlib.Path) -> list[pathlib.Path]:
    return sorted((proj / "spec/solution").rglob("*.lean"))


SOLUTION_REL = "spec/solution"


def project_snapshot(proj: pathlib.Path) -> dict:
    """Every regular file of the project (links not followed), read once: {relative path: sha256}. The project's own
    .lake and .git (a directory, or the file a worktree or submodule has) are the build's and the repository's, never
    part of the spec or the solution: left out at the project root only, as spec_lock.sh does."""
    out = {}
    for d, dirs, files in os.walk(proj):
        top = pathlib.Path(d) == proj
        dirs[:] = sorted(x for x in dirs if not (top and x in (".lake", ".git")) and not os.path.islink(os.path.join(d, x)))
        for f in files:
            if top and f in (".lake", ".git"):
                continue
            fp = pathlib.Path(d) / f
            if fp.is_file() and not fp.is_symlink():
                out[str(fp.relative_to(proj))] = hashlib.sha256(fp.read_bytes()).hexdigest()
    return out


def snapshot_digest(snap: dict) -> str:
    return hashlib.sha256("".join(f"{v}  {k}\n" for k, v in sorted(snap.items())).encode()).hexdigest()


def source_record(sd: dict, corpus: str | None) -> dict:
    """The implementation and binding files now, by scripts/source_digests.py (the rules run_fuzz.sh recorded them
    with): the same directories, the same exact exclusion (the campaign's corpus)."""
    return srcd.record(sd.get("impl_dir") or "/nonexistent", sd.get("binding_dir") or "/nonexistent",
                       [corpus] if corpus else [])


def tree_mismatch(proj: pathlib.Path, ct: dict, snap: dict, sources: list[tuple[str, dict, list]] = ()) -> str:
    """The recorded tree against the checked files ("" if they agree). snap is the project snapshot; sources lists
    (directory, {rel: sha256}, [excluded absolute paths]) for the implementation and binding directories.
    - git tree: for the project and every source directory inside the repository, each blob of the tree object under
      that directory must equal the checked file, and each checked file must be in the tree: a file git ignores or
      does not track is refused too (an ignored extension module or .pyc can run instead of the tracked source).
      Only the exact exclusions are left out: the project's own .lake and .git, and the content-named files of the
      campaign's corpus (bound by their names; every other corpus file is in the source record and checked here).
    - sha256 manifest (no git): the same, against the manifest closed_tree hashed (its "manifest").
    A source directory outside the recorded tree is not covered by it; closure.json says so (sources_outside_tree)."""
    kind = ct.get("content_kind")
    if not ct.get("content_tree") or kind not in ("git tree", "sha256 of a sorted sha256 manifest"):
        return ""
    if kind == "git tree":
        top = git("-C", str(proj), "rev-parse", "--show-toplevel", capture_output=True, text=True).stdout.strip()
        root = pathlib.Path(top).resolve()
    else:
        root = pathlib.Path(ct["source"]).resolve().parent
    bad = []
    for d, files, excl in [(str(proj), snap, [str(proj / ".lake"), str(proj / ".git")])] + list(sources):
        dp = pathlib.Path(d).resolve()
        if dp != root and root not in dp.parents:
            continue
        pre = "" if dp == root else str(dp.relative_to(root)) + "/"
        ex = [str(pathlib.Path(e).resolve().relative_to(dp)) for e in excl
              if pathlib.Path(e).resolve() == dp or dp in pathlib.Path(e).resolve().parents]
        def excluded(rel: str) -> bool:   # an excluded path, unless the record holds it (a corpus file that is not
            return rel not in files and any(rel == e or rel.startswith(e + "/") for e in ex)   # content-named)
        seen = set()
        if kind == "git tree":
            ls = git("-C", str(root), "ls-tree", "-r", "-z", ct["content_tree"], "--", pre or ".",
                                capture_output=True, check=True).stdout.split(b"\0")
            for e in ls:
                if not e:
                    continue
                meta, path = e.split(b"\t", 1)
                rel = path.decode()[len(pre):]
                if excluded(rel):
                    continue
                seen.add(rel)
                if meta.split()[0] != b"100644" and meta.split()[0] != b"100755":
                    bad.append(pre + rel); continue
                blob = git("-C", str(root), "cat-file", "blob", meta.split()[2].decode(),
                                      capture_output=True, check=True).stdout
                if files.get(rel) != hashlib.sha256(blob).hexdigest():
                    bad.append(pre + rel)
            bad += [pre + k for k in files if k not in seen and not excluded(k)]
        else:
            for path, h in (ct.get("manifest") or {}).items():
                if pre and not path.startswith(pre):
                    continue
                rel = path[len(pre):]
                if excluded(rel):
                    continue
                seen.add(rel)
                if files.get(rel) != h:
                    bad.append(path)
            bad += [pre + k for k in files if k not in seen and not excluded(k)]
    return ", ".join(sorted(set(bad)))


def deployed_code(fz: dict) -> tuple[dict | None, str | None]:
    """(closure.json "deployed_code", None) for a contract lane (control c176), (None, None) for any other language, or
    (None, why CLOSE refuses): whether fv.toml named the hash of a deployed contract's code, and what that says."""
    lane = {"evm": ("evm", "runtime_sha256", "expect_runtime_sha256", "runtime bytecode sha256"),
            "tron-tvm": ("tron_tvm", "runtime_sha256", "expect_runtime_sha256", "runtime bytecode sha256"),
            "ton-tvm": ("ton_tvm", "code_hash", "expect_code_hash", "code cell hash")}.get(fz.get("lang"))
    if not lane:
        return None, None
    rec = fz.get(lane[0]) or {}
    got, exp = rec.get(lane[1]) or None, rec.get(lane[2]) or None
    if exp and exp != got:   # run_fuzz.sh stops such a campaign before the build (BLOCKED)
        return None, f"the fuzz record's {lane[3]} {str(got)[:20]} is not the {lane[2]} it names, {str(exp)[:20]}"
    note = (f"the code compiled here ({lane[3]} {got}) equals the hash given in fv.toml ({lane[2]}); the harness did not "
            "read that hash from the chain") if exp else \
           (f"NO DEPLOYED BYTECODE HASH GIVEN: this result is about the code compiled here ({lane[3]} {got or 'not recorded'}), "
            f"not about a contract on a chain ({lane[2]} is not set in fv.toml)")
    return {"hash_given": bool(exp), "setting": lane[2], "compiled": got, "note": note}, None


def sources_outside(ct: dict, proj: pathlib.Path, dirs: list[str]) -> list[str] | None:
    """The source directories the recorded tree does not contain (None when no tree is recorded)."""
    if ct.get("content_kind") == "git tree":
        root = pathlib.Path(git("-C", str(proj), "rev-parse", "--show-toplevel", capture_output=True,
                                           text=True).stdout.strip()).resolve()
    elif ct.get("content_kind"):
        root = pathlib.Path(ct["source"]).resolve().parent
    else:
        return None
    return [d for d in dirs if not (pathlib.Path(d).resolve() == root or root in pathlib.Path(d).resolve().parents)]


def audited_solution(audit: pathlib.Path) -> dict | None:
    """The solution files the gate built, as it hashed them (RUN/solution.manifest: "<sha256>  spec/solution/..."),
    or None when the run has no such manifest."""
    m = audit / "solution.manifest"
    if not m.is_file():
        return None
    return {line[66:]: line[:64] for line in m.read_text().splitlines() if len(line) > 66}


def scan_stubs(proj: pathlib.Path) -> tuple[dict, list]:
    """Theorems/lemmas whose proof contains `sorry` (DISCHARGE targets) and policy violations
    (`sorry` in a def/instance)."""
    stubs, bad = {}, []
    for f in solution_files(proj):
        lines = f.read_text().splitlines()
        i = 0
        while i < len(lines):
            m = dlp.DECL_START.match(lines[i])
            if not m:
                i += 1
                continue
            j = i + 1
            while j < len(lines) and not (lines[j] and not lines[j][0].isspace()
                                          and (dlp.DECL_START.match(lines[j]) or dlp.TOP_LEVEL_STOP.match(lines[j]))):
                j += 1
            body = re.sub(r"--[^\n]*", "", "\n".join(lines[i:j]))
            name = lines[i][m.end():].split()[0] if lines[i][m.end():].split() else "?"
            if re.search(r"\bsorry\b", body):
                rel = str(f.relative_to(proj))
                if m.group(1) in ("theorem", "lemma"):
                    stubs[name] = {"file": rel, "status": "open", "attempts": 0}
                else:
                    bad.append(f"{rel}: `sorry` in {m.group(1)} {name}")
            i = j
    return stubs, bad


CLEAN_PATH = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"


def fuzz_env_cmd(cmd: list[str]) -> list[str]:
    """cmd (fuzz/run_fuzz.sh ...) under /usr/bin/env -i with only the names in fuzz/env-allowlist, the system PATH and
    LC_ALL=C.UTF-8, run by /bin/bash -p: the caller's other variables, BASH_ENV and exported functions never reach it."""
    allow = [l.strip() for l in (HARNESS / "fuzz/env-allowlist").read_text().splitlines() if l.strip() and not l.startswith("#")]
    def ok(n: str) -> bool:
        return any(n.startswith(a[:-1]) if a.endswith("*") else n == a for a in allow)
    keep = [f"{k}={v}" for k, v in sorted(os.environ.items()) if ok(k)]
    if os.environ.get("SSH_AUTH_SOCK"):   # for the ssh worker path only: run_fuzz.sh keeps it from every other child
        keep.append(f"SSH_AUTH_SOCK={os.environ['SSH_AUTH_SOCK']}")
    return ["/usr/bin/env", "-i", *keep, *tmp_env(), f"PATH={CLEAN_PATH}", "LC_ALL=C.UTF-8", "/bin/bash", "-p", *cmd]


def tmp_env() -> list[str]:
    """TMPDIR=TASK/tmp for an env -i child, when the step has its scratch directory."""
    return [f"TMPDIR={TASK_TMP}"] if TASK_TMP else []


def trusted_cmd(cmd: list[str]) -> list[str]:
    """A harness script of the trusted side (the gate, the lock check) under /usr/bin/env -i: only HOME, USER, LOGNAME,
    TERM and the FV_* settings, minus FV_SIGNER_PINS and FV_LOCK_STORE (the countable path uses config/'s pins and the
    default lock store), the system PATH and LC_ALL=C.UTF-8, run by /bin/bash -p (no BASH_ENV, no exported functions)."""
    keep = [f"{k}={v}" for k, v in sorted(os.environ.items())
            if (k in ("HOME", "USER", "LOGNAME", "TERM") or k.startswith("FV_")) and k not in ("FV_SIGNER_PINS", "FV_LOCK_STORE")]
    return ["/usr/bin/env", "-i", *keep, *tmp_env(), f"PATH={CLEAN_PATH}", "LC_ALL=C.UTF-8", "/bin/bash", "-p", *cmd]


GIT = "/usr/bin/git"   # CLOSE's git by absolute path, never the caller's PATH


def git_env() -> dict:
    """The environment for every git call of CLOSE: no GIT_* from the caller (GIT_DIR, GIT_WORK_TREE, GIT_INDEX_FILE,
    GIT_OBJECT_DIRECTORY, GIT_ALTERNATE_OBJECT_DIRECTORIES, GIT_CONFIG*, ...), no global or system configuration,
    replace objects ignored, and no optional locks: `git status` on the harness checkout or the project would
    otherwise refresh the index and write .git/index.lock (control c143)."""
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(GIT_NO_REPLACE_OBJECTS="1", GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null",
               GIT_TERMINAL_PROMPT="0", GIT_OPTIONAL_LOCKS="0")
    return env


def git(*args: str, env: dict | None = None, **kw) -> subprocess.CompletedProcess:
    """git with git_env() (plus env, e.g. a throw-away GIT_INDEX_FILE)."""
    e = git_env()
    if env:
        e.update(env)
    if not os.access(GIT, os.X_OK):
        sys.exit(f"error: {GIT} is missing: CLOSE needs git to record the tree")
    return subprocess.run([GIT, *args], env=e, **kw)


def git_rewrites(root: pathlib.Path) -> str:
    """Why a repository's history may not be what its objects say ("" if nothing): replace refs or grafts."""
    why = []
    rr = git("-C", str(root), "for-each-ref", "--format=%(refname)", "refs/replace/", capture_output=True, text=True)
    if rr.returncode != 0 or rr.stdout.strip():
        why.append("replace refs " + (rr.stdout.split() or ["(unreadable)"])[0])
    gp = git("-C", str(root), "rev-parse", "--git-path", "info/grafts", capture_output=True, text=True).stdout.strip()
    if gp and (root / gp if not os.path.isabs(gp) else pathlib.Path(gp)).exists():
        why.append("info/grafts")
    return ", ".join(why)


def run_logged(cmd: list[str], log: pathlib.Path) -> int:
    with log.open("w") as fh:
        return subprocess.run(cmd, stdout=fh, stderr=subprocess.STDOUT).returncode


def cmd_init(a):
    t = Task(a.task)
    if t.file.exists():
        sys.exit(f"error: task {a.task} exists")
    t.dir.mkdir(parents=True)
    st = {"task": a.task, "created": now(), "state": "SPEC_LOCK",
          "project": str(pathlib.Path(a.project).resolve()), "lock": str(pathlib.Path(a.lock).resolve()),
          # "cpp" is the historical name of the fuzz settings; "lang" says which language they are for.
          # impl_dir: as given; else, for C++ only, CMAKE_DIR/../impl (run_fuzz.sh picks the other
          # languages' defaults, and records the directory it used).
          "cpp": {"cmake_dir": str(pathlib.Path(a.cmake_dir).resolve()), "target": a.target, "lang": a.lang,
                  "impl_dir": (str(pathlib.Path(a.impl_dir).resolve()) if a.impl_dir else
                               str((pathlib.Path(a.cmake_dir) / ".." / "impl").resolve()) if a.lang == "cpp" else None),
                  "impl_dir_given": bool(a.impl_dir), "runs": a.fuzz_runs, "time": a.fuzz_time},
          "stubs": {}, "history": [], "rounds": 0, "tier2_stats": {k: 0 for k in STAT_KEYS}}
    d = tier2_defaults()
    st["budget"] = a.budget if a.budget is not None else d["budget"]
    st["max_attempts"] = a.max_attempts if a.max_attempts is not None else d["max_attempts"]
    st["same_failure_wall"] = (a.same_failure_wall == "on") if a.same_failure_wall else d["same_failure_wall"]
    st["falsify"] = (a.falsify == "on") if a.falsify else d["falsify"]
    t.save(st)
    print(f"[{a.task}] created in state SPEC_LOCK at {t.dir}; escalation {st['max_attempts']} x K={st['budget']}, "
          f"same-failure wall {'on' if st['same_failure_wall'] else 'off'}, falsify {'on' if st['falsify'] else 'off'}")


def cmd_set(a):
    """Change a task's escalation budget. Logged in the history; takes effect at the next dispatch."""
    t = Task(a.task); st = t.load()
    if st["state"] in ("CLOSED", "REHEARSED", "NOT_COUNTABLE"):
        print(f"error: the task is {st['state']}"); sys.exit(3)
    old = {k: st.get(k) for k in ("budget", "max_attempts", "same_failure_wall", "falsify")}
    if a.budget is not None:
        st["budget"] = a.budget
    if a.max_attempts is not None:
        st["max_attempts"] = a.max_attempts
    if a.same_failure_wall:
        st["same_failure_wall"] = a.same_failure_wall == "on"
    if a.falsify:
        st["falsify"] = a.falsify == "on"
    new = {k: st.get(k) for k in old}
    st["history"].append({"t": now(), "event": "escalation budget set", "old": old, "new": new})
    t.save(st)
    print(f"[{a.task}] escalation budget {old} -> {new}")
    return 0


def spec_lock_cause(out: str, rc: int) -> str:
    """The actual reason spec_lock.sh check BLOCKED, from its output: signature or content."""
    why = next((l[len("BLOCKED: "):] for l in reversed(out.splitlines()) if l.startswith("BLOCKED: ")), "")
    if why.startswith("unsigned lock"):
        cause = "unsigned: no signature"
    elif why.startswith(("signature is not by any key", "no allowed-signers file")):
        cause = "signature by a key not in allowed_signers"
    elif why.startswith("bad signature"):
        cause = "invalid signature"
    elif why.startswith("no pinned fingerprint"):
        cause = "signer not pinned"
    elif why.startswith("the lock is not signed by the pinned key"):
        cause = "signed by a key other than the pinned one"
    elif why.startswith(("trusted files differ", "trusted tree is malformed")):
        cause = "content mismatch: the trusted files differ from the signed lock"
    else:
        cause = f"spec_lock.sh exit {rc}"
    return f"BLOCKED ({cause})" + (f": {why}" if why else "")


def cmd_spec_lock(a):
    t = Task(a.task); st = t.load(); guard(st, "spec-lock")
    log = t.dir / "spec_lock.log"
    rc = run_logged(trusted_cmd([str(HARNESS / "scripts/spec_lock.sh"), "check", st["project"], st["lock"]]), log)
    if rc != 0:
        t.move(st, "BLOCKED", "spec lock " + spec_lock_cause(log.read_text() if log.is_file() else "", rc), log=str(log))
        return NEEDS_HUMAN
    st["lock_digest"] = sha256(pathlib.Path(st["lock"]))
    signer_line = next((l for l in log.read_text().splitlines() if l.startswith("SIGNER ")), "SIGNER -")
    st["spec_lock_signer"] = dict(kv.split("=", 1) for kv in signer_line.split()[1:] if "=" in kv)
    t.move(st, "DECOMPOSE", f"spec locked: manifest digest {st['lock_digest']}; "
           f"signed by {st['spec_lock_signer'].get('fingerprint')} (pinned, match)", log=str(log))
    return 0


def cmd_decompose(a):
    t = Task(a.task); st = t.load(); guard(st, "decompose")
    proj = pathlib.Path(st["project"])
    rc = subprocess.run(trusted_cmd([str(HARNESS / "scripts/spec_lock.sh"), "check", st["project"], st["lock"]]),
                        capture_output=True, text=True).returncode
    if rc != 0:
        t.move(st, "BLOCKED", "trusted files changed during DECOMPOSE")
        return NEEDS_HUMAN
    stubs, bad = scan_stubs(proj)
    if bad:
        print("policy violations (fix before DISCHARGE):\n  " + "\n  ".join(bad))
        st["history"].append({"t": now(), "event": "decompose rejected", "violations": bad})
        t.save(st)
        return NEEDS_TIER1
    snap = t.dir / f"skeleton-{st['rounds']}"
    snap.mkdir(exist_ok=True)
    for f in solution_files(proj):
        (snap / f.name).write_text(f.read_text())
    st["stubs"] = stubs  # a re-decomposition is a new plan: every stub starts with a fresh budget
    t.move(st, "DISCHARGE", f"skeleton by {a.by}: {len(stubs)} open stub(s) {sorted(stubs)}", snapshot=str(snap))
    return 0


def falsify_stubs(t: "Task", st: dict, stats: dict):
    """Falsify before prove: look for a kernel-checked counterexample to every open stub before any Tier 2 budget is
    spent. A refuted stub is false as stated, so the plan goes back to Tier 1 with the counterexamples and no dispatch.
    Every other verdict (not refuted, not checkable, unconfirmed by the kernel, the falsifier failed) leaves the stub
    to Tier 2 as before: falsification only saves budget, the gate alone decides proofs."""
    refuted = {}
    for name, s in st["stubs"].items():
        if s["status"] != "open" or s.get("falsified_round") == st["rounds"]:
            continue
        out = t.dir / f"falsify-{name}-{st['rounds']}"
        n = 1
        while os.path.lexists(out):
            n += 1; out = t.dir / f"falsify-{name}-{st['rounds']}.{n}"
        log = out.parent / (out.name + ".log")
        rc = run_logged([str(HARNESS / "prover/falsify.sh"), "--project", st["project"], "--file", s["file"],
                         "--lemma", name, "--out", str(out)], log)
        res = out / "result.json"
        if rc != 0 or not res.is_file():
            t.move(st, "ERROR", f"falsifier error on {name} (exit {rc})", log=str(log))
            return 3
        rep = json.loads(res.read_text())
        s.setdefault("falsify", []).append({"round": st["rounds"], "out": str(out), **{k: rep.get(k) for k in (
            "verdict", "sample", "detail", "seed", "budget", "test_hooks")}})
        s["falsified_round"] = st["rounds"]
        stats["falsified"] += 1
        if rep.get("verdict") == "refuted":
            s["wall_reason"] = f"refuted: counterexample {rep.get('sample')} (the kernel accepted ¬ {name})"
            stats["refuted"] += 1
            refuted[name] = s["wall_reason"]
        t.save(st)
    if refuted:
        st["rounds"] += 1
        t.move(st, "DECOMPOSE", f"refuted before Tier 2: {sorted(refuted)} false as stated "
               f"({'; '.join(f'{k}: {v}' for k, v in refuted.items())}); Tier 1 re-decomposes, no dispatch",
               event="refuted", refuted=refuted)
        return NEEDS_TIER1
    return None


def cmd_discharge(a):
    t = Task(a.task); st = t.load(); guard(st, "discharge")
    pre = t.dir / f"preflight-{st['rounds']}.log"
    if run_logged([str(HARNESS / "scripts/preflight_lake_build.sh"), st["project"]], pre) != 0:
        t.move(st, "ERROR", "pre-flight build failed: the trusted modules do not build", log=str(pre))
        return 3
    stats = st.setdefault("tier2_stats", {k: 0 for k in STAT_KEYS})
    for k in STAT_KEYS:
        stats.setdefault(k, 0)
    if st.get("falsify", True):
        rc = falsify_stubs(t, st, stats)
        if rc is not None:
            return rc
    sfw = st.get("same_failure_wall", True)
    walls = {}
    for name, s in st["stubs"].items():
        while s["status"] == "open" and s["attempts"] < st["max_attempts"]:
            s["attempts"] += 1
            out = t.dir / f"discharge-{name}-{s['attempts']}"
            log = t.dir / f"discharge-{name}-{s['attempts']}.json"
            rc = run_logged([str(HARNESS / "prover/dispatch.sh"), "--project", st["project"], "--file", s["file"],
                             "--lemma", name, "--budget", str(st["budget"]), "--apply", "--out", str(out)], log)
            rep = json.loads((out / "result.json").read_text()) if (out / "result.json").is_file() else {}
            stats["dispatches"] += 1
            for k, rk in (("samples", "samples_run"), ("rounds", "rounds_total"),
                          ("completion_tokens", "completion_tokens"), ("seconds", "seconds")):
                stats[k] = round(stats[k] + (rep.get(rk) or 0), 1)
            s.setdefault("dispatches", []).append({k: rep.get(k) for k in (
                "closed", "budget", "samples_run", "rounds_total", "completion_tokens", "seconds",
                "failure_signatures", "same_failure", "model", "cascade", "closed_by_stage", "closed_by_endpoint", "stages_skipped")})
            t.save(st)
            if rc == 0:
                s["status"] = "closed"
                s["closed_by"] = f"tier2 attempt {s['attempts']}" + (
                    f", stage {rep['closed_by_stage']}" if rep.get("closed_by_stage") else "")
                stats["closed"] += 1
            elif rc != 1:
                t.move(st, "ERROR", f"dispatch error on {name} (exit {rc})", log=str(log))
                return 3
            elif sfw and rep.get("same_failure") and s["attempts"] < st["max_attempts"]:
                s["wall_reason"] = f"same failure in every sample: {rep['same_failure']}"
                stats["attempts_saved"] += st["max_attempts"] - s["attempts"]
                break
        if s["status"] == "open":
            if "wall_reason" in s:
                stats["walls_same_failure"] += 1
            else:
                s["wall_reason"] = f"budget spent: {s['attempts']} x K={st['budget']}"
                last = (s.get("dispatches") or [{}])[-1].get("same_failure")
                if last:
                    s["wall_reason"] += f" (every sample of the last attempt failed alike: {last})"
                stats["walls_budget"] += 1
            walls[name] = s["wall_reason"]
    if walls:
        st["rounds"] += 1
        t.move(st, "DECOMPOSE", f"wall event: {sorted(walls)} not closed ({'; '.join(f'{k}: {v}' for k, v in walls.items())}); "
               "Tier 1 re-decomposes", walls=sorted(walls), wall_reasons=walls)
        return NEEDS_TIER1
    t.move(st, "AUDIT", f"all {len(st['stubs'])} stub(s) closed by Tier 2")
    return 0


def gate_block_cause(verdict: dict, run: pathlib.Path | None = None) -> str:
    """Why verify_proof.sh exited 2, from the stage that blocked (no verdict.json: the run directory existed)."""
    if not verdict:
        return "no verdict (the run directory already existed, or the gate stopped before writing one)"
    stages = verdict.get("stages", {})
    if stages.get("lock_copy") == "BLOCKED":
        return "the gate's copy of the lock changed before the verdict"
    if stages.get("lock") == "BLOCKED":
        log = (run / "stages" / "lock.log").read_text() if run and (run / "stages" / "lock.log").is_file() else ""
        if "symbolic link" in log or "replaced by a link" in log:
            return "a lock file is a symbolic link, or was replaced by one while the gate copied it"
        if "git diff gate" in log:
            return "the --git-base diff gate: files outside the solution changed since the base"
        return "the spec lock check failed (signature, signer pin or locked content)"
    if stages.get("held_out") == "BLOCKED":
        return "the trusted files or the gate's lock copy changed during the gate (no held-out copy matches the lock)"
    if stages.get("staged") == "BLOCKED":
        return "a staged tree or the gate's solution copy changed during the gate"
    return "blocked (" + " ".join(f"{k}={v}" for k, v in sorted(stages.items()) if v == "BLOCKED") + ")"


def cmd_audit(a):
    t = Task(a.task); st = t.load(); guard(st, "audit"); dev_note(st, "AUDIT"); hb = harness_state()
    n = sum(1 for h in st["history"] if h.get("from") == "AUDIT") + 1
    run = t.dir / f"audit-{n}"
    while os.path.lexists(run):   # the gate needs a fresh run directory (an earlier attempt may have left one, or a link)
        n += 1; run = t.dir / f"audit-{n}"
    rc = run_logged(trusted_cmd([str(HARNESS / "scripts/verify_proof.sh"), "--project", st["project"], "--lock", st["lock"],
                                 "--out", str(run)]), t.dir / f"audit-{n}.log")
    verdict = json.loads((run / "verdict.json").read_text()) if (run / "verdict.json").is_file() else {}
    st["last_audit"] = str(run); harness_note(st, "audit", hb)
    if rc == 0:
        t.move(st, "COUPLE", "gate PASS: " + " ".join(f"{k}={v}" for k, v in sorted(verdict.get("stages", {}).items())),
               verdict=str(run / "verdict.json"))
        return 0
    if rc == 2:
        t.move(st, "BLOCKED", "gate BLOCKED: " + gate_block_cause(verdict, run), verdict=str(run / "verdict.json"))
        return NEEDS_HUMAN
    if rc == 1 and not verdict:   # a gate that stopped before its verdict: never a verdict about the solution
        t.move(st, "ERROR", f"gate exited 1 without a verdict (see {t.dir / f'audit-{n}.log'})")
        return 3
    if rc == 1:
        failed = [k for k, v in verdict.get("stages", {}).items() if v == "FAIL"]
        diags = {}
        for s in failed:
            lines = (run / "stages" / f"{s}.log").read_text().splitlines()
            diags[s] = [l for l in lines if re.search(r"error|rejected|declined|not permitted|Illegal|LINT", l)][:8]
        st["rounds"] += 1
        t.move(st, "DECOMPOSE", f"gate FAIL at {failed}; diagnostics recorded", diagnostics=diags,
               verdict=str(run / "verdict.json"))
        return NEEDS_TIER1
    t.move(st, "ERROR", f"gate ERROR (exit {rc})", verdict=str(run / "verdict.json"))
    return 3


def fuzz_lang(st) -> str:
    return st["cpp"].get("lang") or "cpp"   # tasks created before --lang are C++


def impl_dir_used(st, fz) -> pathlib.Path:
    """The implementation directory the campaign used: run_fuzz.sh records the physical directory it built from (always
    since v0.3.4; "default" in older records, which fall back to the task's)."""
    d = fz.get("impl_dir")
    return pathlib.Path(d if d and d != "default" else st["cpp"]["impl_dir"])


def cmd_couple(a):
    t = Task(a.task); st = t.load(); guard(st, "couple"); dev_note(st, "COUPLE"); hb = harness_state()
    n = sum(1 for h in st["history"] if h.get("from") == "COUPLE") + 1
    run = t.dir / f"couple-{n}"
    cmd = [str(HARNESS / "fuzz/run_fuzz.sh"), "--lean-project", st["project"], "--lock", st["lock"],
           "--cmake-dir", st["cpp"]["cmake_dir"], "--target", st["cpp"]["target"], "--out", str(run),
           "--lang", fuzz_lang(st)]
    if st["cpp"].get("impl_dir_given"):
        cmd += ["--impl-dir", st["cpp"]["impl_dir"]]
    cmd += ["--time", str(st["cpp"]["time"])] if st["cpp"].get("time") else ["--runs", str(st["cpp"]["runs"] or 1000000)]
    rc = run_logged(fuzz_env_cmd(cmd), t.dir / f"couple-{n}.log")
    fz = json.loads((run / "fuzz.json").read_text()) if (run / "fuzz.json").is_file() else {}
    st["last_couple"] = str(run); harness_note(st, "couple", hb)
    if fz and fz.get("lang", "cpp") != fuzz_lang(st):  # the campaign must be the task's language
        t.move(st, "ERROR", f"fuzz ran --lang {fz.get('lang')!r}, the task is {fuzz_lang(st)!r}")
        return 3
    if rc == 0 and (fz.get("draft") or fz.get("verdict") != "PASS"):  # never countable
        t.move(st, "ERROR", f"fuzz result is not countable: verdict {fz.get('verdict')!r}, draft {fz.get('draft')!r}")
        return 3
    if rc == 0:
        t.move(st, "CLOSE", f"fuzz PASS: {fz.get('stats', '').strip()} in {fz.get('campaign_seconds')}s",
               fuzz=str(run / "fuzz.json"))
        return 0
    if rc == 1:
        bug = {"task": f"{st['task']}-cpp-bugfix-{n}", "opened": now(), "mismatch": fz.get("mismatch"),
               "detail": fz.get("detail"), "reproducers": sorted(p.name for p in (run / "artifacts").glob("*")),
               "lang": fuzz_lang(st),
               "rule": "fix the implementation; spec/challenge is not modified without human override"}
        (t.dir / f"cpp-bugfix-{n}.json").write_text(json.dumps(bug, indent=2))
        t.move(st, "CPP_BUGFIX", f"fuzz FAIL: {fz.get('detail')}; bugfix task {bug['task']} opened",
               bugfix=str(t.dir / f"cpp-bugfix-{n}.json"))
        return CPP_BUGFIX
    if rc == 2:
        t.move(st, "BLOCKED", f"fuzz BLOCKED: {fz.get('detail') or 'spec project differs from lock'}")
        return NEEDS_HUMAN
    t.move(st, "ERROR", f"fuzz ERROR (exit {rc})")
    return 3


def closed_tree(proj: pathlib.Path, generated: list[pathlib.Path] | None = None) -> dict:
    """The tree a closure is about.
    commit:        the project's git HEAD, else a .source-commit file in the project or a parent (a git
                   archive of that commit);
    content_tree:  what the run actually used. With git, the tree id of the work tree's files written
                   through a throw-away index (git add -A, .gitignore respected); without git, the sha256 of
                   a sorted sha256 manifest of the tree under the .source-commit.
    excluded:      only the run's own generated directories, by exact path (the project's .lake, and any
                   further directories the caller names); a source directory that merely happens to be
                   called build or .lake elsewhere is NOT excluded.
    tracked_changes: whether tracked files differ from HEAD (git only).
    A tree that cannot be recorded is never closed: git refusing a repository the project is in (for example "dubious
    ownership": CLOSE's git reads no global configuration, so safe.directory does not apply), or a project in no git
    repository and with no .source-commit, gives a "refused: ..." source, which CLOSE refuses with that cause."""
    gen = [g.resolve() for g in ([proj / ".lake"] + list(generated or [])) if g.exists()]
    top = git("-C", str(proj), "rev-parse", "--show-toplevel", capture_output=True, text=True)
    refused = lambda why: {"commit": None, "source": f"refused: {why}", "content_tree": None, "content_kind": None,
                           "commit_tree": None, "content_equals_commit": None, "tracked_changes": None, "excluded": []}
    if top.returncode != 0:
        inside = next((d for d in [proj, *proj.parents] if (d / ".git").exists()), None)
        if inside is not None:   # a repository is there, but git will not read it: never treated as "no git"
            err = " ".join((top.stderr or "").split())[:200] or f"exit {top.returncode}"
            return refused(f"git cannot read the repository at {inside} ({err})")
    if top.returncode == 0:
        root = pathlib.Path(top.stdout.strip()).resolve()
        rw = git_rewrites(root)
        if rw:   # the objects would not say what the history holds: never recorded
            return {"commit": None, "source": f"refused: the repository {root} has {rw}", "content_tree": None,
                    "content_kind": None, "commit_tree": None, "content_equals_commit": None, "tracked_changes": None,
                    "excluded": []}
        rel = [str(g.relative_to(root)) for g in gen if root in g.parents]
        # Paths .gitignore already ignores are left out by `git add -A` itself (and git refuses an
        # exclude pathspec that names them); the record still lists them as excluded.
        need = [r for r in rel if git("-C", str(root), "check-ignore", "-q", r).returncode != 0]
        head = git("-C", str(root), "rev-parse", "HEAD", capture_output=True, text=True).stdout.strip()
        dirty = git("-C", str(root), "status", "--porcelain", "--untracked-files=no",
                               capture_output=True, text=True).stdout.strip()
        with tempfile.TemporaryDirectory(dir=TASK_TMP) as td:
            env = {"GIT_INDEX_FILE": str(pathlib.Path(td) / "index")}
            git("-C", str(root), "add", "-A", "--", ".", *[f":(exclude,literal){r}" for r in need],
                env=env, capture_output=True, check=True)
            content = git("-C", str(root), "write-tree", env=env, capture_output=True, text=True,
                                     check=True).stdout.strip()
        head_tree = git("-C", str(root), "rev-parse", "HEAD^{tree}", capture_output=True,
                                   text=True).stdout.strip()
        return {"commit": head or None, "source": "git HEAD", "content_tree": content, "content_kind": "git tree",
                "commit_tree": head_tree or None, "content_equals_commit": content == head_tree,
                "tracked_changes": bool(dirty), "excluded": rel}
    for d in [proj, *proj.parents]:
        f = d / ".source-commit"
        if f.is_symlink():   # a link could move the recorded root anywhere: never followed
            return {"commit": None, "source": f"refused: {f} is a symbolic link", "content_tree": None, "content_kind": None,
                    "commit_tree": None, "content_equals_commit": None, "tracked_changes": None, "excluded": []}
        if f.is_file():
            d = d.resolve()
            rel = [str(g.relative_to(d)) for g in gen if d in g.parents]
            h = hashlib.sha256(); man = {}
            for x in sorted(p for p in d.rglob("*") if p.is_file()):
                if any(g == x or g in x.resolve().parents for g in gen):
                    continue
                man[str(x.relative_to(d))] = (xh := sha256(x))
                h.update(f"{xh}  {x.relative_to(d)}\n".encode())
            # "manifest": the hashes this digest is made of, for CLOSE's check against the checked files (not recorded)
            return {"commit": f.read_text().strip(), "source": str(f), "content_tree": h.hexdigest(),
                    "content_kind": "sha256 of a sorted sha256 manifest", "commit_tree": None,
                    "content_equals_commit": None, "tracked_changes": None, "excluded": rel, "manifest": man}
    return refused(f"{proj} is in no git repository and has no .source-commit, so no tree can be recorded")


HARNESS_CODE = ("config", "fuzz", "prover", "scripts")   # the directories whose files the harness runs or reads
HARNESS_SITE = ("config/hosts.env",)   # the one added file a run may have there: the host's settings, recorded by digest


def harness_state() -> dict:
    """The harness this process runs from: its commit, the files that differ from that commit, and files_sha256, one
    digest over every file of the harness as it is now (path and content; the host's config/hosts.env included).
    A deployment (DEPLOYED_COMMIT) is compared with DEPLOYED_MANIFEST.sha256, written at deploy time from the git
    archive (scripts/deploy_manifest.sh). A checkout is compared with the blobs of HEAD, file by file (so an index flag
    such as assume-unchanged hides nothing), and with git status (modes, staged changes).
    "dirty" is true when a file is changed, missing or a symbolic link ("changed"), or when a file that is not the
    commit's lies in a directory the harness loads code or settings from ("unlisted": config/, fuzz/, prover/, scripts/;
    a module beside the scripts or a compiled file in __pycache__ would run). config/hosts.env alone may be added. Files
    added elsewhere (a new lock, an example) are listed in "extra" and are not the harness's. None: nothing could be
    compared."""
    digest, changed, listed = hashlib.sha256(), [], set()

    def result(commit: str, kind: str, extra: list[str], note: str | None = None) -> dict:
        unlisted = []
        for top in HARNESS_CODE:
            if os.path.islink(HARNESS / top):   # its files would be another tree's, whatever they hold now
                changed.append(top); digest.update(f"a link  {top}\n".encode())
            for d, dirs, files in os.walk(HARNESS / top):
                dirs.sort()
                for f in sorted(files) + [x for x in dirs if os.path.islink(os.path.join(d, x))]:
                    rel = os.path.relpath(os.path.join(d, f), HARNESS)
                    if rel in listed:
                        continue
                    if rel not in HARNESS_SITE or os.path.islink(HARNESS / rel):
                        unlisted.append(rel)
                    x = HARNESS / rel
                    digest.update(f"{sha256(x) if x.is_file() else 'not a regular file'}  {rel}\n".encode())
        site = {r: sha256(HARNESS / r) for r in HARNESS_SITE if (HARNESS / r).is_file()}
        return {"commit": commit, "kind": kind, "dirty": None if note else bool(changed or unlisted), "changed": changed[:50],
                "unlisted": unlisted[:50], "extra": extra[:50], "site": site, "files_sha256": digest.hexdigest(),
                **({"note": note} if note else {})}

    f = HARNESS / "DEPLOYED_COMMIT"
    if f.is_file():
        commit = f.read_text().strip()
        m = HARNESS / "DEPLOYED_MANIFEST.sha256"
        if not m.is_file():
            return result(commit, "deployment", [], "no DEPLOYED_MANIFEST.sha256: cleanliness unknown")
        for line in sorted(m.read_text().splitlines(), key=lambda x: x[66:]):
            h, _, rel = line.partition("  ")
            listed.add(rel)
            x = HARNESS / rel
            now_h = sha256(x) if x.is_file() and not x.is_symlink() else "missing or not a regular file"
            digest.update(f"{now_h}  {rel}\n".encode())
            if now_h != h:
                changed.append(rel)
        if "scripts/formal_task.py" not in listed:
            return result(commit, "deployment", [], "DEPLOYED_MANIFEST.sha256 does not list the harness's files: cleanliness unknown")
        skip = {"DEPLOYED_COMMIT", "DEPLOYED_MANIFEST.sha256"}
        extra = sorted(str(x.relative_to(HARNESS)) for x in HARNESS.rglob("*")
                       if x.is_file() and str(x.relative_to(HARNESS)) not in listed | skip and "__pycache__" not in x.parts)
        return result(commit, "deployment", extra)
    r = git("-C", str(HARNESS), "rev-parse", "--short=12", "HEAD", capture_output=True, text=True)
    ls = git("-C", str(HARNESS), "ls-tree", "-r", "-z", "HEAD", capture_output=True) if r.returncode == 0 else None
    tree = {}
    for e in (ls.stdout.split(b"\0") if ls and ls.returncode == 0 else []):
        if e:
            meta, path = e.split(b"\t", 1)
            tree[os.fsdecode(path)] = meta.split()[2].decode()
    if "scripts/formal_task.py" not in tree:   # no repository, or a copy inside one that does not track the harness
        return result("unknown", "unknown", [], "neither a deployment nor a git checkout of the harness: cleanliness unknown")
    for rel, blob in sorted(tree.items()):
        listed.add(rel)
        x = HARNESS / rel
        data = x.read_bytes() if x.is_file() and not x.is_symlink() else None
        digest.update(f"{hashlib.sha256(data).hexdigest() if data is not None else 'missing or not a regular file'}  {rel}\n".encode())
        if data is None or (hashlib.sha1 if len(blob) == 40 else hashlib.sha256)(b"blob %d\0" % len(data) + data).hexdigest() != blob:
            changed.append(rel)
    st = git("-C", str(HARNESS), "status", "--porcelain", "--untracked-files=no", "--", ".", capture_output=True, text=True)
    if st.returncode != 0:
        return result(r.stdout.strip(), "git checkout", [], "git status failed: cleanliness unknown")
    for line in st.stdout.splitlines():   # what the contents do not show: a mode, a staged change
        if not any(line[3:].endswith(c) for c in changed):
            changed.append(line[3:])
    return result(r.stdout.strip(), "git checkout", [])


def harness_why(h: dict) -> str | None:
    """Why this harness record is not a clean harness, or None."""
    if h.get("dirty") is False:
        return None
    if h.get("dirty") is None:
        return f"the harness's files could not be compared with a commit ({h.get('note', 'no reason recorded')})"
    parts = [f"{len(h[k])}{'+' if len(h[k]) == 50 else ''} {t}: {', '.join(h[k][:5])}"
             for k, t in (("changed", "changed or missing"), ("unlisted", "not the commit's")) if h.get(k)]
    return f"the harness differs from commit {h.get('commit')} ({'; '.join(parts)})"


def harness_note(st: dict, step: str, before: dict):
    """AUDIT and COUPLE: the harness record before and after the step, kept in the task for CLOSE (harness_refusal)."""
    after = harness_state()
    st.setdefault("harness", {})[step] = {"before": before, "after": after}
    why = harness_why(before) or harness_why(after)
    if why:
        print(f"[{st['task']}] NOTE: {why}; CLOSE will refuse this task", file=sys.stderr)


def harness_refusal(st: dict, now_rec: dict) -> str | None:
    """Why CLOSE refuses this task for its harness, or None. Every record must be clean: before and after AUDIT, before and
    after COUPLE, and at CLOSE; and all of them the same harness: the same commit and the same digest of its files. So a
    script edited for the audit and put back before CLOSE is refused, and so is an edit that was committed in between.
    Not seen: an edit made and undone within one step, and one by a writer who also edits this file or the task's
    state: the harness, the prover and the task directory belong to one OS user."""
    recs = st.get("harness") or {}
    named = []
    for step in ("audit", "couple"):
        r = recs.get(step) or {}
        if not r.get("before") or not r.get("after"):
            return f"the task has no harness record of its {step.upper()} (a step run before this check existed): run the task again"
        named += [(f"before {step.upper()}", r["before"]), (f"after {step.upper()}", r["after"])]
    named.append(("at CLOSE", now_rec))
    for when, h in named:
        if harness_why(h):
            return f"{when}, {harness_why(h)}"
    first = named[0][1]
    for when, h in named[1:]:
        if (h.get("commit"), h.get("files_sha256")) != (first.get("commit"), first.get("files_sha256")) or not h.get("files_sha256"):
            return (f"the harness changed during the task: before AUDIT commit {first.get('commit')}, files {str(first.get('files_sha256'))[:16]}; "
                    f"{when} commit {h.get('commit')}, files {str(h.get('files_sha256'))[:16]}")
    return None


RETAIN_DEFAULT = 200000  # fuzz/run_fuzz.sh's default [fuzz] retain_runs


def retention_seeds(ec: dict) -> int:
    """The corpus inputs the retention generation replays before it generates: the classified inputs less the
    ones retention itself kept."""
    return max(0, int(ec.get("inputs") or 0) - len((ec.get("retention") or {}).get("retained") or []))


REHEARSAL_HOOK = "FV_TEST_HOOK_REHEARSAL_KEY"
# FV_DEV_HARNESS=REASON (development only): AUDIT, COUPLE or CLOSE of a task on a harness that CLOSE refuses. The
# setting is recorded in the task by the step that had it, and the task then never ends CLOSED: its CLOSE, which needs the
# setting too, makes every other check, writes a bundle marked not countable and ends in NOT_COUNTABLE, a clean harness
# included. main() takes it out of the environment: no child process sees it.
DEV_SETTING = "FV_DEV_HARNESS"
DEV_REASON: str | None = None


def dev_note(st: dict, step: str):
    if DEV_REASON is not None:
        st.setdefault("dev_harness", []).append({"t": now(), "step": step, "reason": DEV_REASON})


def ssh_fingerprints(path: pathlib.Path) -> set[str]:
    """The SHA256 fingerprints of the keys in an allowed_signers file (principal [options] keytype key ...)."""
    fps = set()
    for line in path.read_text().splitlines():
        f = line.split()
        if not f or f[0].startswith("#"):
            continue
        key = next((" ".join(f[i:i + 2]) for i in range(len(f) - 1) if f[i].startswith(("ssh-", "ecdsa-", "sk-"))), None)
        if key:
            r = subprocess.run(["ssh-keygen", "-lf", "-"], input=key + "\n", capture_output=True, text=True)
            if r.returncode == 0 and r.stdout.split()[1:2]:
                fps.add(r.stdout.split()[1])
    return fps


def rehearsal_check(verdict: dict, fz: dict) -> tuple[str | None, str | None]:
    """The pre-sign rehearsal (tests/presign_rehearsal.sh): (its identifier or None, a refusal or None).

    Its runner alone sets FV_TEST_HOOK_REHEARSAL_KEY=ID; the gate and the campaign record ID ("rehearsal"). A record
    with an identifier is closed only by a CLOSE whose own environment has the same one, and a CLOSE with one only
    closes records made with it (both directions). The rehearsal's signer must be a key the real harness does not
    know: its fingerprint in neither FV_REHEARSAL_REAL_HARNESS/config/signer_pins.txt nor any of its
    locks/*.allowed_signers (the real harness is named by the runner and is not this one)."""
    env = os.environ.get(REHEARSAL_HOOK)
    rec = {"gate": verdict.get("rehearsal"), "campaign": fz.get("rehearsal")}
    if env is None:
        if any(rec.values()):
            return None, f"a pre-sign rehearsal's record (gate {rec['gate']!r}, campaign {rec['campaign']!r}) outside that rehearsal"
        return None, None
    if not re.fullmatch(r"[A-Za-z0-9._-]{8,64}", env):
        return env, f"{REHEARSAL_HOOK} is not an identifier of 8-64 [A-Za-z0-9._-]"
    if rec["gate"] != env or rec["campaign"] != env:
        return env, f"the records were not made in this rehearsal ({env}): gate {rec['gate']!r}, campaign {rec['campaign']!r}"
    real = os.environ.get("FV_REHEARSAL_REAL_HARNESS", "")
    rp = pathlib.Path(real).resolve() if real else None
    if not rp or not (rp / "config/signer_pins.txt").is_file() or rp == HARNESS.resolve():
        return env, "FV_REHEARSAL_REAL_HARNESS must name the real harness (with config/signer_pins.txt), not this copy"
    fp = (verdict.get("spec_lock_signer") or {}).get("fingerprint") or ""
    if not fp.startswith("SHA256:"):
        return env, "the rehearsal verdict names no signer fingerprint"
    pinned = {f.split()[1] for f in (rp / "config/signer_pins.txt").read_text().splitlines()
              if f.split()[1:2] and not f.startswith("#")}
    allowed = set().union(*[ssh_fingerprints(x) for x in sorted((rp / "locks").glob("*.allowed_signers"))] or [set()])
    if fp in pinned or fp in allowed:
        return env, f"the rehearsal signer {fp} is a real key (pinned or allowed in {rp}); a rehearsal key must be one-time"
    return env, None


def cmd_close(a):
    t = Task(a.task); st = t.load(); guard(st, "close"); dev_note(st, "CLOSE"); hs = harness_state()
    for opt in ("unsigned_binding", "reduced_coverage"):   # a reason is words: not empty, not only blanks
        if getattr(a, opt, None) is not None and not getattr(a, opt).strip():
            print(f"[{st['task']}] CLOSE refused: --{opt.replace('_', '-')} needs a reason, not blanks", file=sys.stderr)
            return 2
    sth = st.get("test_hooks") or []
    if sth:  # a step of this task ran with a test hook (controls only): the task is never countable
        t.move(st, "ERROR", f"CLOSE refused: a step of this task ran with test hooks {', '.join(sth)}", test_hooks=sth)
        return 3
    proj = pathlib.Path(st["project"])
    audit = pathlib.Path(st["last_audit"]); couple = pathlib.Path(st["last_couple"])
    verdict = json.loads((audit / "verdict.json").read_text())
    fz = json.loads((couple / "fuzz.json").read_text())
    if fz.get("lang", "cpp") != fuzz_lang(st):
        t.move(st, "ERROR", f"CLOSE refused: the fuzz record is --lang {fz.get('lang')!r}, the task is {fuzz_lang(st)!r}")
        return 3
    if fz.get("draft") or fz.get("verdict") != "PASS" or verdict.get("verdict") != "PASS":
        t.move(st, "ERROR", f"CLOSE refused: not countable (fuzz verdict {fz.get('verdict')!r}, draft "
                            f"{fz.get('draft')!r}, gate verdict {verdict.get('verdict')!r})")
        return 3
    th = fz.get("test_hooks") or []
    if th:  # test hooks forge observations for controls, never for a countable campaign
        t.move(st, "ERROR", f"CLOSE refused: the campaign ran with test hooks {', '.join(th)}")
        return 3
    # A toolchain the host pins must have matched at the gate and at COUPLE (each refuses otherwise; this is the record).
    bad_tc = [n for n, tr in [("gate lean", verdict.get("toolchain_tree") or {})] + list(((fz.get("env") or {}).get("trees") or {}).items())
              if (tr or {}).get("match") == "no"]
    if bad_tc:
        t.move(st, "ERROR", f"CLOSE refused: a toolchain tree differs from the host's pin: {', '.join(bad_tc)}")
        return 3
    so = verdict.get("settings_overrides") or []
    if so:  # another pins file or lock store: what the gate trusted was not config/'s
        t.move(st, "ERROR", f"CLOSE refused: the gate ran with caller settings {', '.join(so)}")
        return 3
    gth = verdict.get("test_hooks") or []
    if gth:  # the same for the gate: a hook edits trusted files to test the held-out copy
        t.move(st, "ERROR", f"CLOSE refused: the gate ran with test hooks {', '.join(gth)}")
        return 3
    eo = (fz.get("env") or {}).get("overrides")
    if eo is None or eo:  # the configuration is config/'s, never the caller's (and the record must say so)
        t.move(st, "ERROR", "CLOSE refused: " + (f"the campaign ran with configuration overrides {', '.join(eo)}" if eo
                                                 else "the fuzz record has no environment record (a campaign before v0.3.4)"))
        return 3
    fth = sorted({h for s in st["stubs"].values() for r in s.get("falsify") or [] for h in r.get("test_hooks") or []})
    if fth:  # the same for the falsifier: a hook claims a counterexample the kernel must refuse
        t.move(st, "ERROR", f"CLOSE refused: the falsifier ran with test hooks {', '.join(fth)}")
        return 3
    go = (fz.get("remote") or {}).get("guard_overrides") or []
    if go:  # fake guard probes or thresholds are for controls, never for a countable campaign
        t.move(st, "ERROR", f"CLOSE refused: the campaign ran with guard overrides {', '.join(go)}")
        return 3
    if fz.get("lang") == "tron-tvm":  # the reference must be named and must have run
        tt = fz.get("tron_tvm") or {}
        miss = [k for k, ok in (("java_tron_commit", tt.get("java_tron_commit")),
                                ("chain_profile.sha256", (tt.get("chain_profile") or {}).get("sha256")),
                                ("driver_config", tt.get("driver_config")),
                                ("classpath_manifest_sha256", tt.get("classpath_manifest_sha256")),
                                ("jdk_tree_sha256", tt.get("jdk_tree_sha256")),
                                ("processes.with_transactions >= 1",
                                 ((tt.get("processes") or {}).get("with_transactions") or 0) >= 1)) if not ok]
        if miss:
            t.move(st, "ERROR", f"CLOSE refused: the TRON-TVM fuzz record lacks {', '.join(miss)}")
            return 3
    if fz.get("lang") == "ton-tvm":  # the reference must be named and must have run
        tt = fz.get("ton_tvm") or {}
        miss = [k for k, ok in (("emulator_sha256", tt.get("emulator_sha256")),
                                ("install_tree_sha256", tt.get("install_tree_sha256")),
                                ("config_profile.config_cell_hash", (tt.get("config_profile") or {}).get("config_cell_hash")),
                                ("code_hash", tt.get("code_hash")),
                                ("processes.with_transactions >= 1",
                                 ((tt.get("processes") or {}).get("with_transactions") or 0) >= 1)) if not ok]
        if miss:
            t.move(st, "ERROR", f"CLOSE refused: the TON-TVM fuzz record lacks {', '.join(miss)}")
            return 3
    if fz.get("lang") == "go":  # the toolchain and the module must be named by digest, the tree matching its pin
        tt = fz.get("go") or {}
        tr = ((fz.get("env") or {}).get("trees") or {}).get("go") or {}
        hx = lambda v: isinstance(v, str) and re.fullmatch(r"[0-9a-f]{64}", v) is not None
        miss = [k for k, ok in (("toolchain", isinstance(tt.get("toolchain"), str) and re.fullmatch(r"go1\.[0-9.]+", tt["toolchain"]) is not None),
                                ("toolchain_tree_sha256", hx(tt.get("toolchain_tree_sha256"))),
                                ("go_mod_sum_sha256", hx(tt.get("go_mod_sum_sha256"))),
                                ("env.trees.go matching its pin", tr.get("match") == "yes" and hx(tr.get("pinned"))
                                 and tr.get("sha256") == tt.get("toolchain_tree_sha256")),
                                ("go_env.GOPROXY off", (tt.get("go_env") or {}).get("GOPROXY") == "off"),
                                ("package_dirs", isinstance(tt.get("package_dirs"), list) and len(tt["package_dirs"]) > 0)) if not ok]
        if miss:
            t.move(st, "ERROR", f"CLOSE refused: the Go fuzz record lacks {', '.join(miss)}")
            return 3
    if fz.get("lang") == "jvm":  # the JVM toolchain and the compiled classes must be named
        jv = fz.get("jvm") or {}
        miss = [k for k in ("jdk_tree_sha256", "jazzer_tree_sha256", "impl_classes_sha256", "driver_classes_sha256",
                            "binding_classes_sha256", "jni_bridge_sha256")
                if not re.fullmatch(r"[0-9a-f]{64}", str(jv.get(k) or ""))] + ([] if jv.get("binding") else ["binding"])
        if (jv.get("kotlin_sources") is not False or jv.get("kotlinc")) and not re.fullmatch(r"[0-9a-f]{64}", str(jv.get("kotlinc_tree_sha256") or "")):
            miss.append("kotlinc_tree_sha256 (a Kotlin build)")
        if miss:
            t.move(st, "ERROR", f"CLOSE refused: the JVM fuzz record lacks {', '.join(miss)}")
            return 3
    if fz.get("lang") == "js":  # the Node.js and Jazzer.js trees as their pins, and the run's bridge, oracle and driver named
        jr = fz.get("js") if isinstance(fz.get("js"), dict) else {}
        hx = lambda k: bool(re.fullmatch(r"[0-9a-f]{64}", str(jr.get(k) or "")))
        miss = [k for k in ("node_tree_sha256", "node_modules_sha256", "package_lock_sha256", "napi_bridge_sha256",
                            "oracle_sha256", "lean_runtime_sha256", "driver_sha256") if not hx(k)]
        miss += [f"{k} equal to {p}" for k, p in (("node_tree_sha256", "node_tree_pin"), ("node_modules_sha256", "node_modules_pin"))
                 if hx(k) and jr.get(k) != jr.get(p)]
        if miss:
            t.move(st, "ERROR", f"CLOSE refused: the JS fuzz record lacks {', '.join(miss)}")
            return 3
    # The closure is about what the gate audited and the campaign fuzzed, checked before any human decision on coverage.
    # Every file is read once: the lock (with its signature, checked from these bytes) and a snapshot of the project.
    # The checks run on those bytes, and the closure records exactly them; a git tree recorded later is checked
    # against the snapshot, blob by blob.
    lock_p = pathlib.Path(st["lock"])
    lock_bytes = lock_p.read_bytes() if lock_p.is_file() else b""
    lock_now = hashlib.sha256(lock_bytes).hexdigest() if lock_p.is_file() else None
    digests = {"task": st.get("lock_digest"), "lock file now": lock_now, "gate verdict": verdict.get("lock_digest"),
               "fuzz record": fz.get("lock_digest")}
    if not st.get("lock_digest") or len(set(digests.values())) != 1:
        t.move(st, "ERROR", "CLOSE refused: the lock digests differ: " + ", ".join(f"{k} {v!r}" for k, v in digests.items()))
        return 3
    snap = project_snapshot(proj)
    with tempfile.TemporaryDirectory(dir=TASK_TMP) as td:   # the signature checked on the bytes just hashed, never the file again
        tl = pathlib.Path(td) / lock_p.name
        tl.write_bytes(lock_bytes)
        for side in (lock_p.with_name(lock_p.name + ".sig"), lock_p.with_name(lock_p.name.removesuffix(".sha256") + ".allowed_signers")):
            if side.is_file():
                (pathlib.Path(td) / side.name).write_bytes(side.read_bytes())
        chk = subprocess.run(trusted_cmd([str(HARNESS / "scripts/spec_lock.sh"), "check", st["project"], str(tl)]),
                             capture_output=True, text=True)
    locked = {line[66:]: line[:64] for line in lock_bytes.decode(errors="replace").splitlines() if len(line) > 66}
    trusted = {k: v for k, v in snap.items() if not k.startswith(SOLUTION_REL + "/")}
    if chk.returncode != 0 or trusted != locked:
        why = next((l for l in reversed(chk.stdout.splitlines()) if l.startswith("BLOCKED")), "") or \
            "changed: " + ", ".join(sorted(k for k in set(trusted) | set(locked) if trusted.get(k) != locked.get(k)))[:200]
        t.move(st, "BLOCKED", f"CLOSE refused: the project's trusted files do not match the signed lock now ({why[:200]})")
        return NEEDS_HUMAN
    aud = audited_solution(audit)
    if aud is None:
        t.move(st, "ERROR", f"CLOSE refused: the audit {audit} has no solution manifest (a gate run before v0.3.3?)")
        return 3
    cur = {k: v for k, v in snap.items() if k.startswith(SOLUTION_REL + "/") and k.endswith(".lean")}
    if cur != aud:
        diff = sorted(k for k in set(cur) | set(aud) if cur.get(k) != aud.get(k))
        t.move(st, "ERROR", f"CLOSE refused: the solution differs from the one the gate audited: {', '.join(diff)[:300]}")
        return 3
    sd = fz.get("source_digests")
    if not sd:
        t.move(st, "ERROR", "CLOSE refused: the fuzz record has no source digests (a campaign before v0.3.4)")
        return 3
    if sd.get("refused") or not sd.get("impl") or not sd.get("binding"):
        t.move(st, "ERROR", "CLOSE refused: the fuzz record's source digests are not a complete record (refused entries "
                            f"{sd.get('refused')!r}, {len(sd.get('impl') or {})} implementation and "
                            f"{len(sd.get('binding') or {})} binding files)")
        return 3
    src_now = source_record(sd, fz.get("corpus"))
    if src_now["refused"]:
        t.move(st, "ERROR", f"CLOSE refused: the implementation or binding directory now holds entries that are not "
                            f"regular files: {'; '.join(src_now['refused'])[:300]}")
        return 3
    if src_now != sd:
        diff = [f"{side}/{k}" for side in ("impl", "binding") for k in sorted(set(src_now[side]) | set(sd.get(side) or {}))
                if src_now[side].get(k) != (sd.get(side) or {}).get(k)]
        diff += [k for k in ("impl_dir", "binding_dir", "excluded") if src_now.get(k) != sd.get(k)]
        t.move(st, "ERROR", f"CLOSE refused: the implementation or binding differs from the one the campaign fuzzed: {', '.join(diff)[:300]}")
        return 3
    # The signed binding (spec/coupling.pins, in the lock; scripts/coupling.py, as the campaign checked it): compared again
    # from the signed bytes. The campaign must have checked exactly the signed file.
    pin_sha, pin_bytes, ton = locked.get(coupling.PINS), None, fz.get("lang") == "ton-tvm"
    if ton and not pin_sha:
        t.move(st, "BLOCKED", "CLOSE refused: a TON-TVM spec must carry spec/coupling.pins in its signed lock")
        return NEEDS_HUMAN
    if pin_sha:
        cp = (((fz.get("ton_tvm") or {}).get("coupling_pins") if ton else fz.get("binding_signature")) or {}).get("file_sha256")
        if cp != pin_sha:
            t.move(st, "ERROR", f"CLOSE refused: the campaign checked coupling pins {str(cp)[:16]}, the signed lock names {pin_sha[:16]}")
            return 3
        pf = proj / coupling.PINS
        pin_bytes = pf.read_bytes() if pf.is_file() and not pf.is_symlink() else b""
        if hashlib.sha256(pin_bytes).hexdigest() != pin_sha:   # read once; these bytes must be the signed ones
            t.move(st, "BLOCKED", "CLOSE refused: spec/coupling.pins as read now differs from the signed lock")
            return NEEDS_HUMAN
    bsig = coupling.evaluate(pin_bytes, fuzz_lang(st), st["cpp"]["target"], sd, str(proj), locked, fz.get("cmake_args"), None, None)
    if bsig["state"] == "mismatch":   # whatever reason is given
        t.move(st, "BLOCKED", f"CLOSE refused: the fuzzed binding differs from its signed coupling pins: {'; '.join(bsig['problems'])[:400]}")
        return NEEDS_HUMAN
    if ton and bsig["state"] == "none":
        t.move(st, "BLOCKED", f"CLOSE refused: spec/coupling.pins has no section for {bsig['section']}, which a TON-TVM spec must carry")
        return NEEDS_HUMAN
    # Test hooks (controls only; README "Test hooks"): a writer between the checks above and the tree record below.
    # FV_TEST_HOOK_CLOSE_EDIT=REL appends a line to the project file REL, FV_TEST_HOOK_CLOSE_EDIT_IMPL=REL to the
    # implementation file REL; each must name a regular file inside that directory. A CLOSE that ran a hook is
    # refused after its checks (the hook is in the history), never closed.
    close_hooks = []
    for hv, base in (("FV_TEST_HOOK_CLOSE_EDIT", proj), ("FV_TEST_HOOK_CLOSE_EDIT_IMPL", pathlib.Path(sd["impl_dir"]))):
        if os.environ.get(hv):
            close_hooks.append(hv)
            hp = base / os.environ[hv]
            if not (hp.resolve().is_relative_to(base.resolve()) and hp.resolve() != base.resolve()
                    and hp.is_file() and not hp.is_symlink()):
                t.move(st, "ERROR", f"CLOSE refused: {hv} names no regular file inside {base}")
                return 3
            with open(hp, "a") as fh:
                fh.write("\n")
    # The harness: clean, and the same one at AUDIT, at COUPLE and now. After the checks above, so that a refusal for
    # another reason reads as before, and before a person is asked to decide on coverage.
    hwhy = harness_refusal(st, hs)
    dev = st.get("dev_harness") or []
    if dev and DEV_REASON is None:
        t.move(st, "ERROR", f"CLOSE refused: a step of this task ran with {DEV_SETTING} (development only, recorded in the task); "
                            "it is never a closure")
        return 3
    if hwhy and not dev:
        t.move(st, "ERROR", f"CLOSE refused: {hwhy}")
        return 3
    # Reduced coverage, read from the record: no classification (FV_NO_CLASSIFY=1, a classification error) or
    # an incomplete class-guided retention pass (retain_runs = 0, its time guard, a stopped generation, a
    # classify build without retention) means the campaign compared fewer inputs than a full one. Never an
    # unqualified CLOSE: only with --reduced-coverage REASON, which the closure records first, next to the signer.
    ec = fz.get("classes") or {}
    rt = ec.get("retention") or {}
    gaps = []
    # Spec methods (v0.4.0): a lock before v0.4.0 gets spec_sat / spec_mutation SKIP at the gate; it closes only with
    # --reduced-coverage, like a fuzz record without a complete classification.
    for stage in ("spec_sat", "spec_mutation"):
        if (verdict.get("stages") or {}).get(stage) != "PASS":
            gaps.append(f"gate stage {stage}: {(verdict.get('stages') or {}).get(stage, 'not run (a gate before v0.4.0)')}")
    if not ec:
        gaps.append("no classification record")
    else:
        if ec.get("skipped"):
            gaps.append(f"classification skipped: {ec['skipped']}")
        if ec.get("error"):
            gaps.append(f"classification error: {str(ec['error'])[:200]}")
        if not rt:
            gaps.append("no class-guided retention record")
        elif rt.get("skipped"):
            gaps.append(f"class-guided retention skipped: {rt['skipped']}")
        elif rt.get("complete") is not True or not rt.get("runs"):
            gaps.append(f"class-guided retention incomplete: {str(rt.get('error') or 'complete=' + str(rt.get('complete')))[:200]}")
        elif rt.get("runs", 0) <= retention_seeds(ec):
            # libFuzzer counts the replay of the inputs it starts from toward -runs: a budget at or below their
            # number generated nothing, though the pass "completed"
            gaps.append(f"class-guided retention generated nothing: a budget of {rt['runs']} executions, at or below "
                        f"the {retention_seeds(ec)} corpus inputs it replays first")
    # The checks of the link (one C name on both sides, what was compiled) read the harness's own link; without it they fall back
    # to every file of the build directory, which the project's build has written.
    link = fz.get("link") or {}
    if link.get("relinked") is False:
        gaps.append(f"the harness could not link the fuzz target itself: {str(link.get('why') or 'no cause recorded')[:200]}")
    # A library or an object of the project that nothing built here: what is in it, the campaign compared, but not its source.
    ready = [r for r in fz.get("ready_made") or [] if r.get("where") != "elsewhere" and r.get("kind") not in ("extension module", "compiled module", "shipped module")]
    if ready:
        gaps.append("not built from source here: " + ", ".join(f"{r.get('where')}/{r.get('file')} ({r.get('kind')})" for r in ready[:6])
                    + (f" and {len(ready) - 6} more" if len(ready) > 6 else ""))
    # A binding outside the signature, wholly or partly: the same kind of question with an option and a receipt line of its
    # own. A task with both gaps needs both reasons.
    reduced = unsigned = bgap = None
    left = bsig["uncovered"]
    if bsig["state"] == "none":
        bgap = (f"spec/coupling.pins has no section for {bsig['section']}" if pin_sha else "the signed lock has no spec/coupling.pins")
    elif bsig["state"] == "partial":
        bgap = f"the signature does not cover {', '.join(left[:6])}" + (f" and {len(left) - 6} more" if len(left) > 6 else "")
    ask = []   # the task stays in CLOSE: the same command with the reason (a person's decision) can close it
    if bgap and getattr(a, "unsigned_binding", None):
        unsigned = {"reason": a.unsigned_binding, "gap": bgap, "state": bsig["state"], "uncovered": left}
    elif bgap:
        ask.append((f"binding not {'fully ' if bsig['state'] == 'partial' else ''}signed ({bgap})", "--unsigned-binding"))
    if gaps and getattr(a, "reduced_coverage", None):
        reduced = {"reason": a.reduced_coverage, "fuzz_record": "; ".join(gaps)}
    elif gaps:
        ask.append((f"reduced coverage ({'; '.join(gaps)})", "--reduced-coverage"))
    for note, opt in ask:
        st["history"].append({"t": now(), "event": "close refused", "note": note})
        print(f"[{st['task']}] CLOSE refused: {note}; the task stays in CLOSE: close it only with {opt} REASON "
              "(formal_task.py close or run), which the closure records")
    if ask:
        t.save(st)
        return NEEDS_HUMAN

    def grab(stage, pat):
        p = audit / "stages" / f"{stage}.log"
        return [l for l in p.read_text().splitlines() if re.search(pat, l)] if p.is_file() else []

    # The pre-sign rehearsal, after every other check (so a refusal for another reason reads as in any run).
    rehearsal, why = rehearsal_check(verdict, fz)
    if why:
        t.move(st, "ERROR", f"CLOSE refused: {why}")
        return 3
    if rehearsal and dev:
        t.move(st, "ERROR", f"CLOSE refused: {DEV_SETTING} in a pre-sign rehearsal, which needs a clean harness")
        return 3
    deployed, why = deployed_code(fz)
    if why:
        t.move(st, "ERROR", f"CLOSE refused: {why}")
        return 3
    signer = verdict.get("spec_lock_signer") or {}
    bundle = {
        # A development run's bundle says so first: it is never a closure (state NOT_COUNTABLE).
        **({"development": {"setting": DEV_SETTING, "steps": dev, "harness_refusal": hwhy, "countable": False}} if dev else {}),
        # A rehearsal's bundle says so before anything else: it is never a closure (state REHEARSED).
        **({"rehearsal": {"hook": REHEARSAL_HOOK, "id": rehearsal, "signer_fingerprint": signer.get("fingerprint"),
                          "countable": False}} if rehearsal else {}),
        # First on purpose: the operator compares this fingerprint with the one they stated.
        "spec_lock_signer": signer,
        **({"reduced_coverage": reduced} if reduced else {}),
        **({"unsigned_binding": unsigned} if unsigned else {}),
        # A contract lane: whether a deployed contract's code hash was given (information, never a refusal to close).
        **({"deployed_code": deployed} if deployed else {}),
        "closed_tree": (ct := closed_tree(proj)),
        # The files the checks above read, by sha256: the trusted ones equal the signed lock, the solution the audited one.
        "checked_snapshot": {"sha256": snapshot_digest(snap), "files": len(snap)},
        "harness_commit": hs["commit"], "harness": hs,
        # the same commit and files at every step (harness_refusal); here the digests, as each step recorded them
        "harness_steps": {s: {w: {k: (r.get(w) or {}).get(k) for k in ("commit", "files_sha256", "dirty")} for w in ("before", "after")}
                          for s, r in sorted((st.get("harness") or {}).items())},
        "task": st["task"], "closed": now(),
        "source_digests": {
            "lock_manifest": st.get("lock_digest"),
            "solution": cur,   # the hashes checked against the gate's solution manifest above, not read again
            "impl": {"lang": fuzz_lang(st), "dir": sd["impl_dir"], "files": sd["impl"]},
            "binding_dir": {"dir": sd["binding_dir"], "files": sd["binding"]},
            "excluded": sd.get("excluded") or [],
        },
        "binding_signature": {k: bsig[k] for k in ("state", "section", "file_sha256", "checked", "uncovered")},
        "exports_sha256": verdict.get("exports_sha256"),
        "gate": {"verdict": verdict.get("verdict"), "stages": verdict.get("stages"), "run": str(audit),
                 # the sites the mutation generator did not mutate (&& / || whose swap would regroup), from the verdict
                 "unmutated_sites": (verdict.get("spec_mutation") or {}).get("unmutated_sites") or [],
                 # and per function the places that no pattern of the generator changes
                 "passed_over": (verdict.get("spec_mutation") or {}).get("passed_over") or []},
        "comparator": {"native": grab("comparator_native", r"kernel accepts|okay|Illegal|mismatch"),
                       "from_export": grab("comparator_export", r"kernel accepts|okay|Illegal|mismatch")},
        "kernels": {"con_leche": grab("con_leche", r"^con-leche: (accepted|declined|rejected)"),
                    "con_ron": grab("con_ron", r"^con-ron: (accepted|declined|rejected)"),
                    "con_leche_compare": grab("con_leche_compare", r"^con-leche: (accepted|theorem)")},
        "fuzz": {k: fz.get(k) for k in ("lang", "verdict", "runs", "max_total_time", "campaign_seconds", "stats", "corpus",
                                        "impl_dir", "vendored", "cmake_args", "limits", "jobs", "workers",
                                        "total_executions", "remote", "evm", "tron_tvm", "ton_tvm", "go", "jvm", "js", "env",
                                        "fuzz_only", "link", "c_names", "ready_made", "same_alone")},
        # Edge-case classes: labels for the reviewer, never part of the verdict.
        "edge_cases": fz.get("classes"),
        "provenance": verdict.get("provenance"),
        "toolchain_tree": verdict.get("toolchain_tree"),  # the gate's Lean toolchain digest, pinned or not (v0.4.0)
        "tier2": {"budget": st.get("budget"), "max_attempts": st.get("max_attempts"),
                  "same_failure_wall": st.get("same_failure_wall"), "falsify": st.get("falsify"),
                  "stats": st.get("tier2_stats")},
        "stubs": st["stubs"], "rounds": st["rounds"], "history": st["history"],
    }
    # The tree recorded above was taken after the checks. Its content (the git tree object, or the manifest hashed
    # without git) must hold exactly the checked files under the project and under each source directory inside it;
    # otherwise the record names a tree that was not checked. A source directory outside it is named as such.
    man = ct.pop("manifest", None)
    srcs = [(sd["impl_dir"], sd["impl"], sd.get("excluded") or []), (sd["binding_dir"], sd["binding"], sd.get("excluded") or [])]
    bad_tree = tree_mismatch(proj, {**ct, "manifest": man}, snap, srcs)
    if bad_tree:
        t.move(st, "ERROR", f"CLOSE refused: the recorded tree differs from the checked files ({bad_tree[:300]})")
        return 3
    if str(ct.get("source", "")).startswith("refused:"):
        t.move(st, "ERROR", f"CLOSE refused: {ct['source'][len('refused: '):]}")
        return 3
    ct["sources_outside_tree"] = sources_outside(ct, proj, [sd["impl_dir"], sd["binding_dir"]])
    if close_hooks:
        t.move(st, "ERROR", f"CLOSE refused: test hooks {', '.join(close_hooks)} ran (controls only)", test_hooks=close_hooks)
        return 3
    he = harness_state()   # the last check before the bundle: this step ran harness scripts too
    if not dev and (he.get("dirty"), he["commit"], he["files_sha256"]) != (False, hs["commit"], hs["files_sha256"]):
        t.move(st, "ERROR", f"CLOSE refused: {harness_why(he) or 'the harness changed'} (during CLOSE)")
        return 3
    (t.dir / "closure.json").write_text(json.dumps(bundle, indent=2, ensure_ascii=False))
    md = ([f"DEVELOPMENT RUN — NOT COUNTABLE ({DEV_SETTING}: {dev[-1]['reason']}). This is not a closure."
           + (f" Harness: {hwhy}." if hwhy else ""), ""] if dev else []) + ([f"REHEARSAL — NOT COUNTABLE ({REHEARSAL_HOOK}={rehearsal}; one-time key {signer.get('fingerprint', '-')}). "
           "This is not a closure.", ""] if rehearsal else []) + [f"SPEC-LOCK SIGNER: {signer.get('fingerprint', '-')} ({signer.get('principal', '-')}; "
          f"pinned {signer.get('pinned', '-')}, match={signer.get('match', '-')}). Compare with the fingerprint "
          "the operator stated; a report whose fingerprint differs is void.", "",
          *([f"REDUCED COVERAGE: {reduced['reason']} ({reduced['fuzz_record']})", ""] if reduced else []),
          *([f"BINDING {'PARTLY' if unsigned['state'] == 'partial' else 'NOT'} SIGNED: {unsigned['reason']} ({unsigned['gap']})", ""] if unsigned else []),
          *([f"DEPLOYED CODE: {deployed['note']}.", ""] if deployed else []),
          f"# Closure report: {st['task']}", "", f"Closed {bundle['closed']}. Gate **{verdict.get('verdict')}**, "
          f"fuzz **{fz.get('verdict')}**.", "",
          f"Closed tree: `{bundle['closed_tree'].get('commit')}` ({bundle['closed_tree'].get('source')}"
          + ("; tracked files CHANGED" if bundle["closed_tree"].get("tracked_changes") else "")
          + f"), content tree `{bundle['closed_tree'].get('content_tree')}` ({bundle['closed_tree'].get('content_kind')}"
          + ("; equals the commit's tree" if bundle["closed_tree"].get("content_equals_commit")
             else "; differs from the commit's tree" if bundle["closed_tree"].get("content_equals_commit") is False else "")
          + "). "
          f"Harness: `{bundle['harness_commit']}` ({bundle['harness']['kind']}; "
          + {True: "DIRTY: " + ", ".join((hs["changed"] + hs["unlisted"])[:5]), False: "clean",
             None: "cleanliness UNKNOWN"}[hs["dirty"]] + f"; files `{hs['files_sha256']}`"
          + ("" if hwhy else ", the same at AUDIT, COUPLE and CLOSE") + ").", "", "## Digests", f"- lock manifest: `{st.get('lock_digest')}`"]
    md += [f"- {k}: `{v}`" for k, v in bundle["source_digests"]["solution"].items()]
    md += [f"- {k}: `{v}`" for k, v in bundle["source_digests"]["impl"]["files"].items()]
    md += [f"- export {k}: `{v}`" for k, v in (verdict.get("exports_sha256") or {}).items()]
    md += ["", "## Gate stages"] + [f"- {k}: {v}" for k, v in sorted((verdict.get("stages") or {}).items())]
    md += unmutated_md(bundle["gate"]["unmutated_sites"]) + passed_over_md(bundle["gate"]["passed_over"])
    md += ["", "## Kernel verdicts"] + [f"- {l}" for v in bundle["kernels"].values() for l in v]
    ts = st.get("tier2_stats") or {}
    md += ["", "## Tier 2", f"- escalation: {st.get('max_attempts')} attempt(s) x K={st.get('budget')}, same-failure wall "
           f"{'on' if st.get('same_failure_wall') else 'off'}",
           "- " + ", ".join(f"{k} {ts.get(k, 0)}" for k in STAT_KEYS)]
    md += [f"- {n}: {s['status']}" + (f" ({s['closed_by']})" if s.get("closed_by") else "")
           + (f"; walled: {s['wall_reason']}" if s.get("wall_reason") else "") for n, s in st["stubs"].items()]
    md += ["", "## Differential fuzz", f"- language: `{fz.get('lang', 'cpp')}`, implementation `{bundle['source_digests']['impl']['dir']}`",
           f"- binding `{sd['binding_dir']}`: " + {"signed": f"every file signed with the spec (section {bsig['section']})",
                                                  "partial": "partly signed", "none": "not signed"}[bsig["state"]],
           f"- {fz.get('stats', '').strip()}", f"- {fz.get('campaign_seconds')} s"]
    ex = fz.get("evm") or fz.get("tron_tvm") or fz.get("ton_tvm") or fz.get("go") or fz.get("jvm") or fz.get("js")
    if ex:
        md += [f"- {fz.get('lang')} pins: " + ", ".join(f"{k} `{ex[k]}`" for k in sorted(ex) if isinstance(ex[k], (str, int))
                                                      and k not in ("contract_coverage",))[:2000]]
    md += [f"- vendored {k}: harness {v.get('cited_commit')}, body sha256 {v.get('body_sha256')}, match={v.get('match')}"
           for k, v in (fz.get("vendored") or {}).items()]
    md += fuzz_only_md(fz.get("fuzz_only"), fz.get("link")) + c_names_md(fz.get("c_names")) + ready_made_md(fz.get("ready_made"))
    md += same_alone_md(fz.get("same_alone"))
    ec = fz.get("classes") or {}
    md += ["", "## Edge-case coverage (labels only; never part of the verdict)"]
    if not ec:
        md += ["- not classified (no classification record)"]
    elif ec.get("skipped"):
        md += [f"- not classified: {ec['skipped']}"]
    elif ec.get("error"):
        md += [f"- {ec['error']}"]
    else:
        md += [f"- {ec.get('inputs')} distinct corpus inputs, {ec.get('steps')} steps; regular: "
               f"{ec.get('regular_inputs')} inputs, {ec.get('regular_steps')} steps",
               (f"- classes file `{ec.get('classes_file')}` sha256 `{ec.get('classes_file_sha256')}`; predicate sources "
                f"sha256 `{ec.get('classes_source_sha256')}`; review deck: `{ec.get('review_deck')}`" if ec.get("classes_file")
                else f"- classes.hpp sha256: `{ec.get('classes_header_sha256')}`; review deck: `{ec.get('review_deck')}`"),
               "- **NOT EXERCISED (in the retained corpus" + (", and the class-guided retention pass" if (ec.get("retention") or {}).get("complete")
                                                               and (ec.get("retention") or {}).get("runs", 0) > retention_seeds(ec) else "")
               + "):** " + (", ".join(ec.get("not_exercised") or []) or "none")]
        rt = ec.get("retention")
        if rt:
            md += [f"- class-guided retention: {rt.get('runs')} executions budgeted, {rt.get('executions')} done, seed {rt.get('seed')}, "
                   f"complete={rt.get('complete')}; {len(rt.get('retained') or [])} inputs kept, {rt.get('replayed')} replayed by the verdict binary"
                   + (f"; {rt['error']}" if rt.get("error") else "") + (f"; {rt['skipped']}" if rt.get("skipped") else "")
                   + (f"; **budget below the default {RETAIN_DEFAULT}** ([fuzz] retain_runs)" if 0 < (rt.get("runs") or 0) < RETAIN_DEFAULT else ""),
                   "- retained inputs (fnv1a): " + (" ".join(rt.get("retained") or []) or "none")]
        md += [f"- {t['class']}: {t['inputs']} inputs ({t['pct_inputs']} %), {t['steps']} steps"
               + (f" — `{t['source']}`" if t.get("source") else "") for t in ec.get("classes", [])]
        if ec.get("finding_classes"):
            md += [f"- finding `{f}`: {', '.join(c) or 'regular'}" for f, c in ec["finding_classes"].items()]
    md += ["", "## Timeline"] + [f"- {h['t']} {h.get('from', '')} -> {h.get('to', h.get('event', ''))}: {h.get('note', '')}"
                                  for h in st["history"]]
    (t.dir / "closure.md").write_text("\n".join(md) + "\n")
    if dev:
        t.move(st, "NOT_COUNTABLE", f"development bundle written (not a closure): {t.dir / 'closure.json'}")
        return 0
    if rehearsal:
        t.move(st, "REHEARSED", f"rehearsal bundle written (not a closure): {t.dir / 'closure.json'}")
        return 0
    t.move(st, "CLOSED", f"closure bundle written: {t.dir / 'closure.json'}")
    return 0


def cmd_run(a):
    st = Task(a.task).load()
    step = {"DISCHARGE": cmd_discharge, "AUDIT": cmd_audit, "COUPLE": cmd_couple, "CLOSE": cmd_close}
    while st["state"] in step:
        rc = step[st["state"]](a)
        if rc != 0:
            return rc
        st = Task(a.task).load()
    print(f"[{a.task}] stopped in {st['state']}")
    if st["state"] == "REHEARSED":
        return 0 if os.environ.get(REHEARSAL_HOOK) else 3
    if st["state"] == "NOT_COUNTABLE":
        return 0 if DEV_REASON is not None else 3
    return 0 if st["state"] == "CLOSED" else (NEEDS_TIER1 if st["state"] == "DECOMPOSE" else 3)


def closure_refusal(t: Task, st: dict) -> str | None:
    """Why this task's closure.json is not a closure, or None (CLOSED with a bundle that is not a rehearsal's)."""
    cj = t.dir / "closure.json"
    doc = json.loads(cj.read_text()) if cj.is_file() else {}
    if st["state"] == "NOT_COUNTABLE" or "development" in doc:
        return "a development run (DEVELOPMENT RUN — NOT COUNTABLE): never a closure"
    if st["state"] == "REHEARSED" or "rehearsal" in doc:
        return "a pre-sign rehearsal (REHEARSAL — NOT COUNTABLE): never a closure"
    if st["state"] != "CLOSED":
        return f"state {st['state']}"
    return None if cj.is_file() else "no closure.json"


def cmd_status(a):
    t = Task(a.task); st = t.load()
    why = closure_refusal(t, st)
    print(json.dumps({**{k: st[k] for k in ("task", "state", "stubs", "rounds")}, "closed": why is None,
                      **({"not_closed": why} if why else {})}, indent=2))
    for h in st["history"][-5:]:
        print(f"  {h['t']} {h.get('from', '')} -> {h.get('to', h.get('event', ''))}: {h.get('note', '')}")
    return 0


STEP_GRACE = 10   # seconds between the TERM and the KILL of a step's processes; the walk gives up after twice that
STEP_SIGS = (signal.SIGTERM, signal.SIGINT, signal.SIGHUP)   # the signals a step forwards and ends on
PDEATH_SIG = signal.SIGRTMIN + 1   # the child's parent-death signal: its own, so an ignored TERM cannot hide it


def _children(pid: int) -> list[int]:
    try:
        tasks = os.listdir(f"/proc/{pid}/task")
    except OSError:
        return []
    out = []
    for t in tasks:
        try:
            out += [int(k) for k in open(f"/proc/{pid}/task/{t}/children").read().split()]
        except OSError:
            pass
    return out


def _descendants(root: int) -> list[tuple[int, int]]:
    """(pid, parent pid) of every descendant of root, walking /proc/<pid>/task/*/children (a process that left the
    step's process group, such as one sudo started in a new session, is still a descendant)."""
    out, seen, todo = [], {root}, [root]
    while todo:
        p = todo.pop()
        for k in _children(p):
            if k not in seen:
                seen.add(k); out.append((k, p)); todo.append(k)
    return out


def _parent_of(pid: int) -> int | None:
    try:
        return int(open(f"/proc/{pid}/stat").read().rsplit(")", 1)[1].split()[1])
    except (OSError, ValueError, IndexError):
        return None


def _signal_tree(tree: list[tuple[int, int]], sig: int) -> set[int]:
    """Signal each (pid, parent) through a pidfd, opened first and then checked against the recorded parent, so a pid
    reused between the walk and the signal is not hit. Only "no such process" (ESRCH) means gone already; where a
    pidfd cannot be had (a Python or kernel without pidfd_open, ENOSYS; a seccomp filter, EPERM; no descriptor left),
    the process is signalled by pid after the same parent check. Returns the pids a signal was sent to."""
    sent = set()
    for pid, ppid in tree:
        fd = None
        try:
            fd = os.pidfd_open(pid) if hasattr(os, "pidfd_open") else None
        except ProcessLookupError:
            continue   # gone already
        except OSError:
            fd = None   # no pidfd here: by pid, below
        try:
            if _parent_of(pid) != ppid:
                continue   # not the process the walk found
            if fd is not None:
                signal.pidfd_send_signal(fd, sig)
            else:
                os.kill(pid, sig)
            sent.add(pid)
        except OSError:
            pass
        finally:
            if fd is not None:
                os.close(fd)
    return sent


def _reap() -> bool:
    """Reap every child that has ended. True when this process has no child left at all (waitpid: ECHILD): for a
    subreaper that is exact for "no descendant left", since an orphaned descendant becomes its child."""
    while True:
        try:
            if os.waitpid(-1, os.WNOHANG) == (0, 0):
                return False
        except ChildProcessError:
            return True


def _end_tree(why: str) -> int:
    """End every descendant of this process (a subreaper): TERM, then KILL after STEP_GRACE s, until none is left or
    2 x STEP_GRACE s have passed; then a descendant that could not be ended (another user's; one in uninterruptible
    sleep) is named on stderr. "None is left" is decided by waitpid (no child at all, ECHILD), never by one empty
    walk: /proc/<pid>/task/<tid>/children is not reliable while children are exiting, which is this moment. Returns
    how many were left (at least 1 when children remain that the walk does not show)."""
    me, start = os.getpid(), time.monotonic()
    termed = set()
    while True:
        if _reap():
            return 0
        tree = _descendants(me)
        now = time.monotonic() - start
        if now > 2 * STEP_GRACE:
            print(f"formal_task: {why}: {max(len(tree), 1)} process(es) of the step could not be ended: "
                  f"{[p for p, _ in tree][:10] or 'not shown by /proc'}", file=sys.stderr)
            return max(len(tree), 1)
        if now > STEP_GRACE:
            _signal_tree(tree, signal.SIGKILL)
        else:   # TERM once per process: one the signal did not reach (its parent changed since the walk) is tried again
            termed |= _signal_tree([t for t in tree if t[0] not in termed], signal.SIGTERM)
        time.sleep(0.2)


def _end_step(signum, frame):
    """The step's process (a subreaper) on TERM, INT or HUP (those not ignored at the start) or its parent-death
    signal: end every descendant, then exit 128 + signum, whatever happens in between."""
    try:
        for sig in STEP_SIGS + (PDEATH_SIG,):
            signal.signal(sig, signal.SIG_IGN)
        _end_tree(f"signal {signum}")
    finally:
        os._exit(128 + signum)


def step_group():
    """Run the rest of a step in a child process, with the caller-side formal_task.py (the parent) watching it, so
    that the processes the step started are ended when the step ends abnormally.
    Both processes become subreapers (PR_SET_CHILD_SUBREAPER: orphaned descendants stay theirs). When no standard
    stream is a terminal, the child makes its own process group, so TERM, INT, HUP and TSTP sent to the caller's group
    reach only the parent; when one is (an interactive run, also a background job on a terminal), the child stays in the
    caller's job, so the shell's job control applies to the whole step (Ctrl-Z stops it, fg resumes it, a background
    step that writes under `stty tostop` shows as "Stopped (tty output)") instead of a child stopping on the terminal in
    a group no shell owns while its parent waits (v0.4.1; controls c155, c155b). The child asks the kernel for PDEATH_SIG when its parent dies (PR_SET_PDEATHSIG) and checks that its parent is
    still the one that forked it; then it runs the step. TERM, INT and HUP that were ignored at the start stay ignored
    in both processes (nohup, a background job of a script); the others make the child end every descendant (_end_tree)
    and exit 128+N, and the parent forwards them to the child. When the child ends by a signal, with exit 1 (an
    unhandled exception or a refusal) or with an exit of 128 or more, the parent ends whatever is left of the step (orphans of a KILLed child become
    the parent's), before it exits. Both processes hold the step lock (one open file), so it is free only when both
    have ended: after the step's processes, except one that could not be ended within 2 x STEP_GRACE s (named on
    stderr). A step that ends normally leaves no hunt for leftovers. Control c147."""
    import ctypes
    libc = ctypes.CDLL(None, use_errno=True)
    def prctl(op, arg, what):
        if libc.prctl(op, arg, 0, 0, 0) != 0:
            return f"{what}: {os.strerror(ctypes.get_errno())}"
        return ""
    why = prctl(36, 1, "PR_SET_CHILD_SUBREAPER (parent)")
    if not why:
        try:   # the descendant walk reads these files; without them it would see none and end nothing
            open(f"/proc/self/task/{threading.get_native_id()}/children").close()
        except OSError as e:
            why = f"/proc/self/task/<tid>/children: {e.strerror}"
    if why:
        print(f"error: cannot track the step's descendants ({why}); refusing to run the step", file=sys.stderr)
        sys.exit(1)
    handled = [sig for sig in STEP_SIGS if signal.getsignal(sig) != signal.SIG_IGN]
    on_tty = any(os.isatty(fd) for fd in (0, 1, 2))
    parent = os.getpid()
    r, w = os.pipe()
    pid = os.fork()
    if pid == 0:
        os.close(r)
        if not on_tty:
            os.setpgid(0, 0)
        why = prctl(36, 1, "PR_SET_CHILD_SUBREAPER") or prctl(1, int(PDEATH_SIG), "PR_SET_PDEATHSIG")
        if why:
            print(f"error: cannot track the step's descendants ({why}); refusing to run the step", file=sys.stderr)
            os._exit(1)
        for sig in handled + [PDEATH_SIG]:
            signal.signal(sig, _end_step)
        if os.getppid() != parent:   # the parent died before the request took effect: nothing of the step has started
            os._exit(128 + int(PDEATH_SIG))
        os.write(w, b"1"); os.close(w)
        return
    os.close(w)
    try:   # a pidfd of the child: a forwarded signal can then never reach a pid reused after the child was reaped
        cfd = os.pidfd_open(pid) if hasattr(os, "pidfd_open") else None
    except OSError:
        cfd = None
    os.read(r, 1); os.close(r)
    done = []   # set once the child is reaped: without a pidfd, nothing is forwarded to its pid after that
    def forward(signum, frame):
        try:
            if cfd is not None:
                signal.pidfd_send_signal(cfd, signum)
            elif not done:
                os.kill(pid, signum)
        except OSError:
            pass
    for sig in handled:
        signal.signal(sig, forward)
    while True:
        try:
            _, status = os.waitpid(pid, 0); done.append(1)
            break
        except ChildProcessError:
            status = None; done.append(1)
            break
    code = 1 if status is None else (os.waitstatus_to_exitcode(status) if os.WIFEXITED(status) else 128 + os.WTERMSIG(status))
    # Also after the child's own exit 128+N (it ended its descendants itself, on a walk that may have missed one).
    # Not after another exit code (0, 2, 3, ...): the step's own process returned from its command, whose stages had
    # ended; a stage left running by such an exit is the step's to end, and is not looked for here.
    if status is None or os.WIFSIGNALED(status) or code == 1 or code >= 128:
        for sig in handled:
            signal.signal(sig, signal.SIG_IGN)
        try:
            _end_tree("the step's process ended " + ("by a signal" if status is not None and os.WIFSIGNALED(status) else f"with exit {code}"))
        finally:
            os._exit(code)
    os._exit(code)


def taskdir_swap_hook(tdir: pathlib.Path, when: str) -> bool:
    """Test hook (controls only): FV_TEST_HOOK_TASKDIR_SWAP=link moves the task directory aside (TASK.swapped) and puts
    a symbolic link to it at its path, after the link checks and before the directory is opened; =dir moves it aside
    once its step lock is held and makes an empty directory at its path. Either way the moved task records the hook in
    its "test_hooks" first, so CLOSE refuses it. The open without following links, and the check that the path still
    names the locked directory, must then refuse the step (control c145 (h), (i))."""
    hv = os.environ.get("FV_TEST_HOOK_TASKDIR_SWAP")
    if hv != when:
        return False
    t = Task(tdir.name); st = t.load()
    st["test_hooks"] = sorted(set(st.get("test_hooks") or []) | {"FV_TEST_HOOK_TASKDIR_SWAP"})
    st["history"].append({"t": now(), "event": f"test hook FV_TEST_HOOK_TASKDIR_SWAP={hv} (controls only; never countable)",
                          "test_hooks": ["FV_TEST_HOOK_TASKDIR_SWAP"]})
    t.save(st)
    moved = tdir.with_name(tdir.name + ".swapped")
    os.rename(tdir, moved)
    if hv == "link":
        os.symlink(moved, tdir)
    else:
        os.mkdir(tdir)
    return True


def step_escape_hook(task: str):
    """Test hook (controls only, as the other FV_TEST_HOOK_*): FV_TEST_HOOK_STEP_ESCAPE=MARK makes the step start, before its
    work, a descendant that leaves the step's session and process group and is orphaned at once (a double fork with
    setsid; argv[0] "fv-escape-MARK", a 600 s sleep), as a daemonising tool, sudo's command or a sandbox with its own
    session can: only a subreaper keeps it a descendant. The hook is recorded in the task's history and in its
    "test_hooks", so CLOSE refuses the task (control c147 (d))."""
    mark = os.environ.get("FV_TEST_HOOK_STEP_ESCAPE")
    if not mark:
        return
    if not re.fullmatch(r"[A-Za-z0-9._-]{8,64}", mark):
        sys.exit("error: FV_TEST_HOOK_STEP_ESCAPE is not an identifier of 8-64 [A-Za-z0-9._-]")
    if not os.access("/bin/sleep", os.X_OK):   # an absolute tool, never the caller's PATH
        sys.exit("error: FV_TEST_HOOK_STEP_ESCAPE needs /bin/sleep")
    t = Task(task); st = t.load()
    st["test_hooks"] = sorted(set(st.get("test_hooks") or []) | {"FV_TEST_HOOK_STEP_ESCAPE"})
    st["history"].append({"t": now(), "event": "test hook FV_TEST_HOOK_STEP_ESCAPE (controls only; never countable)",
                          "test_hooks": ["FV_TEST_HOOK_STEP_ESCAPE"]})
    t.save(st)
    pid = os.fork()
    if pid == 0:
        try:
            os.setsid()
            if os.fork() == 0:
                nul = os.open(os.devnull, os.O_RDWR)
                for fd in (0, 1, 2):
                    os.dup2(nul, fd)
                os.execv("/bin/sleep", [f"fv-escape-{mark}", "600"])
        finally:
            os._exit(0)
    os.waitpid(pid, 0)


def fuzz_only_md(fo, link):
    """closure.md's lines for what the fuzz-only code check did not judge (C and C++: files the build did not read) and for
    the binary the campaign ran (the harness's own link, or the build's)."""
    out = []
    if link:
        out += [f"- fuzz binary sha256 `{link.get('binary_sha256')}`, "
                + ("linked by the harness" if link.get("relinked") else f"the build's own: {link.get('why')}")]
    if not fo:
        return out
    if fo.get("every_file_read"):
        return out + [f"- fuzz-only code check: every implementation file judged ({fo['every_file_read']})"]
    nc = fo.get("not_compiled") or []
    return out + ([f"- fuzz-only code check: {len(nc)} finding(s) in files the build did not read, NOT JUDGED: "
                   + "; ".join(nc)[:2000]] if nc else ["- fuzz-only code check: no finding in a file the build did not read"])


def c_names_md(cn) -> list:
    """closure.md's lines for the C name check (check_names.py): what it read, and what it could not or need not judge."""
    if not cn:
        return []
    out = [f"- C name check: {cn.get('exports')} exported name(s) of the oracle, {cn.get('files_compared')} file(s) compared ({cn.get('inputs')}), "
           f"{cn.get('common')} in common; link line {'read' if cn.get('link_line_read') else 'NOT READ'}"
           + (f"; {cn['traced']} traced by the linker" if cn.get("traced") is not None else "; NO linker trace")]
    if cn.get("not_used"):
        out.append("- C name check: exported names of the oracle that the binding does not call: " + ", ".join(cn["not_used"])[:2000])
    if cn.get("skipped"):
        out.append(f"- C name check: {len(cn['skipped'])} file(s) passed over, no object code of this machine: " + "; ".join(cn["skipped"])[:2000])
    return out


def ready_made_md(ready) -> list:
    """closure.md's lines for the compiled files that the campaign ran as they are (run_fuzz.sh, fuzz.json "ready_made")."""
    return [f"- COMPILED FILE taken as it is, not built from source here: {'' if r.get('where') == 'elsewhere' else str(r.get('where')) + '/'}{r.get('file')} ({r.get('kind')}, sha256 `{r.get('sha256')}`)"
            + (f"; it runs in the place of {r['in_place_of']}" + (", and the owner's signed binding names it as shipped" if r.get("kind") == "shipped module" else "")
               if r.get("in_place_of") else "") for r in ready or []]


def same_alone_md(places) -> list:
    """closure.md's lines for the values that only the binding's `same` compared (the drivers' NOTE lines, fuzz.json "same_alone")."""
    return [f"- comparison: the harness could not check these values itself; they rest on the binding's {p}" for p in places or []]


def unmutated_md(sites) -> list:
    """closure.md's lines for the gate's unmutated sites (an && or || the generator did not mutate)."""
    return [f"- spec_mutation, unmutated site (would reparse): {u['function']} {u['kind']} at {u['at']}" for u in sites]


def passed_over_md(functions) -> list:
    """closure.md's lines for the places of the model that the mutation generator has no pattern for."""
    return [f"- spec_mutation, passed over (no pattern changes these places; no mutant says anything about them): {f['function']} "
            + ", ".join(f"{n} x {k}" for k, n in f["places"].items()) for f in functions]


def main():
    ap = argparse.ArgumentParser(description="[FORMAL] task state machine")
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("init"); p.add_argument("task")
    p.add_argument("--project", required=True); p.add_argument("--lock", required=True)
    p.add_argument("--cmake-dir", required=True); p.add_argument("--target", required=True)
    p.add_argument("--impl-dir", help="production sources (default: run_fuzz.sh's for the language; C++: CMAKE_DIR/../impl)")
    p.add_argument("--lang", choices=("cpp", "go", "rust", "python", "evm", "tron-tvm", "ton-tvm", "jvm", "js"), default="cpp",
                   help="the implementation's language, passed to fuzz/run_fuzz.sh --lang")
    p.add_argument("--budget", type=int); p.add_argument("--max-attempts", type=int)
    p.add_argument("--same-failure-wall", choices=("on", "off"))
    p.add_argument("--falsify", choices=("on", "off"), help="falsify each open stub before any Tier 2 dispatch (default on)")
    p.add_argument("--fuzz-runs", type=int); p.add_argument("--fuzz-time", type=int)
    p = sub.add_parser("set"); p.add_argument("task")
    p.add_argument("--budget", type=int); p.add_argument("--max-attempts", type=int)
    p.add_argument("--same-failure-wall", choices=("on", "off"))
    p.add_argument("--falsify", choices=("on", "off"), help="falsify each open stub before any Tier 2 dispatch (default on)")
    for c in ("spec-lock", "discharge", "audit", "couple", "run", "status", "close"):
        sub.add_parser(c).add_argument("task")
    for c in ("close", "run"):
        sub.choices[c].add_argument("--unsigned-binding", metavar="REASON",
                                    help="close a task whose binding the spec owner did not sign, or signed in part (no section for it "
                                         "in the locked spec/coupling.pins); REASON is recorded near the signer in the closure")
        sub.choices[c].add_argument("--reduced-coverage", metavar="REASON",
                                    help="close a campaign whose record shows reduced coverage (the harness's own link failed, no classification, a "
                                         "classification error, or a class-guided retention pass that was skipped, incomplete "
                                         "or generated nothing); REASON is recorded right after the signer in the closure")
    p = sub.add_parser("decompose"); p.add_argument("task"); p.add_argument("--by", required=True)
    p = sub.add_parser("tree", help="print the closed_tree record of a project directory (no task)")
    p.add_argument("project")
    sub.add_parser("harness", help="print the harness record (commit, clean or dirty) of this harness")
    a = ap.parse_args()
    # Temporary files go where this script says, never where the caller's TMPDIR points (control c143). A task name is
    # letters, digits, '.', '_' and '-', starting with a letter or digit; any other name is refused by every command.
    # A step of an existing task (spec-lock, decompose, discharge, audit, couple, close, run) first takes the task's
    # step lock, TASK/step.lock (flock, exclusive, released when the process ends); a second step on the same task is
    # refused (exit 4) and changes nothing. Every command refuses a task directory, or FV_ROOT/tasks, that is a
    # symbolic link; a step opens the task directory without following links and its lock relative to it, and checks
    # that the path still names that directory once the lock is held (once only: later operations use the path, and
    # FV_ROOT/tasks is checked before the open, so a same-user swap after that check is not caught). Holding the lock,
    # the step uses TASK/tmp as its scratch: one that is still there was left by a step that was killed, and is
    # cleared. state.json is replaced atomically (written beside it under a fresh name, then renamed; the directory is
    # synced).
    # init, tree and harness use FV_ROOT/tmp/<command>.XXXXXX and never touch TASK/tmp; a step on a task that does not
    # exist is refused before any scratch is made (control c145). status and set read and write state.json only and get no scratch, nor does harness when
    # FV_ROOT does not exist; there Python's temporary files fail, never fall back to /tmp.
    os.environ.pop("TMPDIR", None); tempfile.tempdir = "/nonexistent/fv-no-scratch"
    global TASK_TMP, STEP_LOCK, DEV_REASON
    DEV_REASON = os.environ.pop(DEV_SETTING, None)   # recorded by the steps, never passed on
    if DEV_REASON is not None and not DEV_REASON.strip():
        sys.exit(f"error: {DEV_SETTING} needs a reason, which is recorded: {DEV_SETTING}='why this run uses a changed harness'")
    scratch = None; task = getattr(a, "task", None)
    if task is not None and not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", task):
        sys.exit(f"error: task name {task!r} refused: use letters, digits, '.', '_' and '-', "
                 "starting with a letter or digit")
    tdir = FV_ROOT / "tasks" / task if task else None
    if tdir is not None:   # no command works through a link: neither FV_ROOT/tasks nor the task directory may be one
        if (FV_ROOT / "tasks").is_symlink():
            sys.exit(f"error: {FV_ROOT / 'tasks'} is a symbolic link; tasks are kept only in a real directory")
        if tdir.is_symlink():
            sys.exit(f"error: the task directory {tdir} is a symbolic link; no command runs on a linked task directory")
    if tdir is not None and a.cmd in STEP_CMDS and tdir.is_dir():
        lockf = tdir / "step.lock"
        swap = taskdir_swap_hook(tdir, "link")   # test hook (controls only): the path becomes a link after the checks
        try:   # the directory itself, never through a link, and the lock relative to it
            tdfd = os.open(tdir, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
            fd = os.open("step.lock", os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600, dir_fd=tdfd)
        except OSError as e:
            sys.exit(f"error: cannot open the task's step lock {lockf}: {e.strerror}")
        fs = os.fstat(fd)
        if not stat.S_ISREG(fs.st_mode) or fs.st_nlink != 1:
            sys.exit(f"error: the task's step lock {lockf} is not a regular file with one link")
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            holder = os.pread(fd, 200, 0).decode(errors="replace").strip() or "unknown"
            print(f"error: another step is running on task {task} ({holder}); nothing was changed", file=sys.stderr)
            sys.exit(4)
        swap = swap or taskdir_swap_hook(tdir, "dir")   # test hook: another directory at the path once the lock is held
        ds, dl = os.fstat(tdfd), os.lstat(tdir)   # the path still names the directory whose lock is held
        if (ds.st_dev, ds.st_ino) != (dl.st_dev, dl.st_ino):
            sys.exit(f"error: the task directory {tdir} changed while its step lock was taken; nothing was changed")
        os.close(tdfd)
        os.ftruncate(fd, 0)
        os.pwrite(fd, f"pid {os.getpid()}, {a.cmd}, since {datetime.datetime.now().astimezone().isoformat(timespec='seconds')}\n".encode(), 0)
        STEP_LOCK = fd   # held until this process ends
        scratch = tdir / "tmp"
        if scratch.is_symlink() or (scratch.exists() and not scratch.is_dir()):
            sys.exit(f"error: {scratch} is not a directory (the step's scratch directory)")
        if scratch.exists():   # left by a step that was killed (this process holds the step lock): nothing else uses it
            shutil.rmtree(scratch)
        scratch.mkdir(mode=0o700); os.chmod(scratch, 0o700)
    elif a.cmd in STEP_CMDS and task is not None:
        # No task directory when the step lock would be taken: no step runs without its lock. (An init that finishes
        # just after this check must not be followed by a step with no lock and no step group: run the step again.)
        sys.exit(f"error: no task {task}; run init first")
    elif a.cmd not in ("status", "set") and (a.cmd != "harness" or FV_ROOT.is_dir()):
        base = FV_ROOT / "tmp"
        if base.is_symlink() or (base.exists() and not base.is_dir()):
            sys.exit(f"error: {base} is not a directory (the scratch directories' parent)")
        base.mkdir(mode=0o700, parents=True, exist_ok=True)
        scratch = pathlib.Path(tempfile.mkdtemp(prefix=f"{a.cmd}.", dir=base))
    if scratch is not None:
        TASK_TMP = scratch; os.environ["TMPDIR"] = str(scratch); tempfile.tempdir = str(scratch)
    if STEP_LOCK is not None:
        step_group()   # from here on this process is the step's child; the caller-side process waits for it
        step_escape_hook(task)
    try:
        if a.cmd == "tree":
            rec = closed_tree(pathlib.Path(a.project).resolve()); rec.pop("manifest", None)
            print(json.dumps(rec)); rc = 0
        elif a.cmd == "harness":
            print(json.dumps(harness_state())); rc = 0
        else:
            fn = {"init": cmd_init, "set": cmd_set, "spec-lock": cmd_spec_lock, "decompose": cmd_decompose,
                  "discharge": cmd_discharge, "audit": cmd_audit, "couple": cmd_couple, "close": cmd_close, "run": cmd_run,
                  "status": cmd_status}[a.cmd]
            rc = fn(a) or 0
    finally:
        if scratch is not None:
            shutil.rmtree(scratch, ignore_errors=True)
    sys.exit(rc)

if __name__ == "__main__":
    main()
