#!/usr/bin/env python3
"""writes_outside.py STRACE_FILE INITIAL_CWD ALLOWED_PREFIX...: list every successful write-type file syscall
(open/openat/openat2 with a write or create flag, creat, mkdir*, mknod*, rename*, link*, symlink*, unlink*, truncate,
rmdir, and the path of a Unix socket's bind) in an
`strace -f -y` log whose HOST path is not under an allowed prefix. Always allowed besides: /proc (procfs is not
storage) and the device paths /dev/{null,zero,full,random,urandom,tty,ptmx,stdin,stdout,stderr}, /dev/pts/*, /dev/fd/*;
anything else under /dev (/dev/shm and /dev/mqueue are host-shared storage, like /tmp) counts as outside.

Paths: an absolute path as given; a relative one against the dirfd strace decoded (-y) or, for AT_FDCWD, the
process's tracked working directory (chdir/fchdir; a child takes its parent's where the clone/fork/vfork starts;
bwrap's --chdir is a chdir the log shows). In a jail the tracked cwd is preferred to the -y decoration for AT_FDCWD.

Jails: a process that executes the pinned bwrap (its real path is /usr/bin/bwrap's, or one of WO_BWRAP's), by execve
or by execveat (a path, a name relative to a directory descriptor, or a descriptor of bwrap with an empty path), and
its descendants, are in a jail whose mount table is parsed from bwrap's argv (another program named bwrap is an
ordinary program, whose writes count):
  --bind/--bind-try/--dev-bind/--dev-bind-try/--ro-bind/--ro-bind-try SRC DEST   a host path: DEST/x is SRC/x
  --tmpfs DEST, --dev DEST, --proc DEST, --mqueue DEST                           private to the jail
  --dir DEST, --file FD DEST, --bind-data/--ro-bind-data FD DEST                 private (created in the jail's view)
  --symlink TARGET DEST                                                         DEST/x is TARGET/x (one level)
A jailed path maps through the mount that covers it: of the mounts whose DEST is a prefix of the path, those not
hidden by a LATER mount on the same DEST or a parent of it, the longest DEST. A bind maps to SRC (through the
parent jail's table for a nested bwrap) and is then checked like any host write, even a read-only one (strace showed it
succeed); a private mount is listed as "JAIL"; a path no mount covers is UNKNOWN (no tmpfs is assumed).
bwrap's own setup (the jail's processes before the first successful execve or execveat inside the jail): writes under
/tmp/newroot, /tmp/oldroot (its base tmpfs) and /oldroot are "JAIL setup"; /newroot/P maps as P through the table
(a mount point's own creation through the mounts above it), so setup writes into a bind still count. The same paths
after the setup, or from any process outside the jail, are ordinary paths.
Fail closed: a bwrap argv strace truncated (-s), an option this parser does not know, --args, an overlay, or a jail
write that maps nowhere: UNKNOWN. Exit 0 iff no write outside, no UNKNOWN and no relative path with an unknown cwd.
The bwrap monitor (the pid that executed bwrap) stays in the host's namespaces but is treated as jailed: a write of
its own maps through the jail's table and is UNKNOWN when no mount covers it (it fails closed).
A jail with its own PID namespace: clone returns the child's number there, not the one its lines carry. The log must
be made with --decode-pids=pidns, which adds "/* N in strace's PID NS */"; N is the child.
A child's lines can come before its parent's call returns (with vfork that is the normal order). So a first pass finds
each call's child, and the child takes its parent's jail and working directory where the call starts. A process (besides
the first) with a line before any such link is UNKNOWN: its jail and its working directory are not known.
Output: "N path syscall" (outside), "JAIL pid J: N path syscall [setup]", "UNKNOWN pid P: path syscall (why)"."""
import os, re, sys
log, cwd0 = sys.argv[1], sys.argv[2]
allowed = [a.rstrip('/') + '/' for a in sys.argv[3:]] + ['/proc/']
# The bwrap the harness runs (its real path): only that program makes a jail. WO_BWRAP (colon-separated) overrides it
# for a synthetic trace; the default is /usr/bin/bwrap.
BWRAP_PATHS = {os.path.realpath(b) for b in (os.environ.get("WO_BWRAP") or "/usr/bin/bwrap").split(":") if b}
DEVS = {'/dev/' + d for d in ('null', 'zero', 'full', 'random', 'urandom', 'tty', 'ptmx', 'stdin', 'stdout', 'stderr')}
line_re = re.compile(r'^(\d+) +(.*)$')
call_re = re.compile(r'^([a-z0-9_]+)\((.*)\) += (-?\d+|\?)')
s_re = re.compile(r'(?:(AT_FDCWD|\d+)(?:<([^>]*)>)?, )?"((?:[^"\\]|\\.)*)"')
WR = ('O_WRONLY', 'O_RDWR', 'O_CREAT', 'O_TRUNC')
BIND = {'--bind', '--bind-try', '--dev-bind', '--dev-bind-try', '--ro-bind', '--ro-bind-try'}
PRIV1 = {'--tmpfs', '--dev', '--proc', '--mqueue', '--dir', '--tmp-overlay', '--ro-overlay'}
PRIV2 = {'--file', '--bind-data', '--ro-bind-data'}          # FD DEST
SKIP1 = {'--chdir', '--unsetenv', '--perms', '--size', '--uid', '--gid', '--hostname', '--sync-fd', '--info-fd',
         '--json-status-fd', '--block-fd', '--userns-block-fd', '--seccomp', '--add-seccomp-fd', '--exec-label',
         '--file-label', '--userns', '--userns2', '--pidns', '--cap-add', '--cap-drop', '--argv0', '--remount-ro',
         '--lock-file', '--level-prefix'}
SKIP2 = {'--setenv', '--chmod'}
FLAGS = {'--unshare-all', '--unshare-user', '--unshare-user-try', '--unshare-ipc', '--unshare-pid', '--unshare-net',
         '--unshare-uts', '--unshare-cgroup', '--unshare-cgroup-try', '--share-net', '--die-with-parent',
         '--new-session', '--as-pid-1', '--clearenv', '--disable-userns', '--assert-userns-disabled'}

def unesc(s):
    return re.sub(r'\\(x[0-9a-fA-F]{2}|[0-7]{1,3}|.)', lambda m: (
        chr(int(m.group(1)[1:], 16)) if m.group(1)[0] == 'x' else chr(int(m.group(1), 8)) if m.group(1)[0] in '01234567'
        else {'n': '\n', 't': '\t', 'r': '\r', 'v': '\v', 'f': '\f'}.get(m.group(1), m.group(1))), s)

def norm(p): return os.path.normpath(p) if p else p
def ok(p):
    return (any((p + '/').startswith(x) for x in allowed) or p in DEVS
            or re.match(r'^/dev/(pts|fd)/[^/]+$', p) is not None)
def under(p, d): return d == '/' or p == d or p.startswith(d.rstrip('/') + '/')

class Jail:
    def __init__(self, jid, parent, argv_text):
        self.id, self.parent, self.mounts, self.links, self.broken, self.setup = jid, parent, [], [], None, True
        if re.search(r'"(?:[^"\\]|\\.)*"\.\.\.', argv_text) or argv_text.rstrip().endswith('...]'):
            self.broken = 'bwrap argv truncated by strace (-s)'; return
        argv = [unesc(x) for x in re.findall(r'"((?:[^"\\]|\\.)*)"', argv_text)]
        i = 1
        while i < len(argv):
            o = argv[i]
            if o == '--' or not o.startswith('--'): break
            if o in BIND and i + 2 < len(argv): self.mounts.append(('bind', norm(argv[i + 2]), norm(argv[i + 1]))); i += 3
            elif o in PRIV1 and i + 1 < len(argv): self.mounts.append(('priv', norm(argv[i + 1]), None)); i += 2
            elif o in PRIV2 and i + 2 < len(argv): self.mounts.append(('priv', norm(argv[i + 2]), None)); i += 3
            elif o == '--symlink' and i + 2 < len(argv): self.links.append((norm(argv[i + 2]), argv[i + 1])); i += 3
            elif o in SKIP1 and i + 1 < len(argv): i += 2
            elif o in SKIP2 and i + 2 < len(argv): i += 3
            elif o in FLAGS: i += 1
            else: self.broken = f'bwrap option {o} not understood (or --args / an overlay)'; return

    def resolved(self, p, exclude=None):
        live = [(k, m) for k, m in enumerate(self.mounts) if not (exclude and under(m[1], exclude))]
        best = None
        for k, (kind, dest, src) in live:
            if not under(p, dest): continue
            if any(j > k and under(dest, d2) for j, (_, d2, _) in live): continue   # hidden by a later mount
            if best is None or len(dest) > len(best[1]): best = (kind, dest, src)
        return best

    def to_host(self, p, depth=0, exclude=None):
        """('host', path) | ('jail', None) | ('unknown', why)"""
        if self.broken: return ('unknown', self.broken)
        if depth > 8: return ('unknown', 'symlink depth')
        for dest, target in self.links:
            if under(p, dest) and p != dest:
                t = target if target.startswith('/') else os.path.join(os.path.dirname(dest), target)
                return self.to_host(norm(t + p[len(dest):]), depth + 1)
        m = self.resolved(p, exclude)
        if m is None: return ('unknown', 'no jail mount covers it')
        kind, dest, src = m
        if kind == 'priv': return ('jail', None)
        h = norm(src + p[len(dest):]) if dest != '/' else norm(src.rstrip('/') + p)
        return self.parent.to_host(h, depth + 1) if self.parent else ('host', h)

cwd, pending, jail_of, jails = {}, {}, {}, {}
seen, children = {}, set()

def births(path):
    """{line number where a clone, fork or vfork starts: its child}. A child's lines can come before its parent's call
    returns (the normal order with vfork), so the child is linked where the call starts: the parent does nothing in between."""
    start, b = {}, {}
    for n, raw in enumerate(open(path, errors='replace')):
        m = line_re.match(raw.rstrip('\n'))
        if not m: continue
        pid, rest = int(m.group(1)), m.group(2)
        u = re.match(r'^(clone3?|v?fork)\(', rest); r = re.match(r'^<\.\.\. (clone3?|v?fork) resumed>', rest)
        if u and rest.endswith('<unfinished ...>'): start[pid] = n; continue
        if not u and not r: continue
        at = n if u else start.pop(pid, None)
        x = re.search(r"\) += (\d+)(?: /\* (\d+) in strace's PID NS \*/)?$", rest)
        if x and at is not None and int(x.group(1)) > 0: b[at] = int(x.group(2) or x.group(1))
    return b
out, jail_out, unknown_lines, rel_unknown = {}, {}, [], 0
first = None

def resolve(pid, fd, dec, p):
    if p.startswith('/'): return norm(p)
    if fd in ('', 'AT_FDCWD'):
        b = cwd.get(pid) if (jail_of.get(pid) or not dec) else dec
    else:
        b = dec
    return norm(os.path.join(b, p)) if b else None

def record(pid, name, a):
    global rel_unknown
    j = jails.get(jail_of.get(pid))
    if j is None:
        if not ok(a):
            k = (re.sub(r'\d{3,}', 'N', a), name); out[k] = out.get(k, 0) + 1
        return
    tag = ''
    if j.setup:
        if any(under(a, d) for d in ('/tmp/newroot', '/tmp/oldroot', '/oldroot')):
            k = (re.sub(r'\d{3,}', 'N', a), name, j.id, ' setup'); jail_out[k] = jail_out.get(k, 0) + 1; return
        if under(a, '/newroot'):
            p = a[len('/newroot'):] or '/'
            is_mp = any(dest == p for _, dest, _ in j.mounts)
            r = j.to_host(p, exclude=p if is_mp else None); tag = ' setup'
        else:
            r = j.to_host(a)
    else:
        r = j.to_host(a)
    if r[0] == 'jail':
        k = (re.sub(r'\d{3,}', 'N', a), name, j.id, tag); jail_out[k] = jail_out.get(k, 0) + 1
    elif r[0] == 'unknown':
        unknown_lines.append(f"UNKNOWN pid {pid}: {a} {name} (jail {j.id}: {r[1]})")
    else:
        h = r[1]
        if not ok(h):
            k = (re.sub(r'\d{3,}', 'N', h), name); out[k] = out.get(k, 0) + 1

born = births(log)
for n, raw in enumerate(open(log, errors='replace')):
    m = line_re.match(raw.rstrip('\n'))
    if not m: continue
    pid, rest = int(m.group(1)), m.group(2)
    if first is None: first = pid; cwd[pid] = cwd0
    if pid != first and pid not in children and pid not in seen:
        unknown_lines.append(f"UNKNOWN pid {pid}: no clone, fork or vfork in the log returned it before its first line")
    seen.setdefault(pid)
    if n in born:
        child = born[n]; cwd[child] = cwd.get(pid); jail_of[child] = jail_of.get(pid); children.add(child)
    if rest.endswith('<unfinished ...>'):
        pending[pid] = rest[:-len('<unfinished ...>')]; continue
    r = re.match(r'^<\.\.\. [a-z0-9_]+ resumed>(.*)$', rest)
    if r: rest = pending.pop(pid, '') + r.group(1)
    c = call_re.match(rest)
    if not c: continue
    name, args, ret = c.group(1), c.group(2), c.group(3)
    if name in ('clone', 'clone3', 'fork', 'vfork'): continue   # linked where the call started (births)
    if name in ('execve', 'execveat') and ret == '0':
        # The program executed, as the path the process itself sees (a host path outside a jail; inside a jail it is
        # the jail's view, so a nested bwrap is recognised by its path in the jail, not by the host file bound there;
        # its writes are still mapped through the outer jail): execve's PATH (relative: against the tracked cwd); execveat's PATH
        # against its DIRFD (AT_FDCWD: the cwd), or DIRFD itself when PATH is empty (AT_EMPTY_PATH). Only the pinned
        # bwrap (BWRAP_PATHS) makes a jail: another file named bwrap is an ordinary program whose writes count.
        prog = None
        if name == 'execve':
            x = re.match(r'^"((?:[^"\\]|\\.)*)", \[', args)
            if x: prog = resolve(pid, 'AT_FDCWD', None, unesc(x.group(1)))
        else:
            x = re.match(r'^(AT_FDCWD|\d+)(?:<([^>]*)>)?, "((?:[^"\\]|\\.)*)", \[', args)
            if x:
                name_ = unesc(x.group(3))
                prog = norm(x.group(2)) if (name_ == '' and x.group(2)) else resolve(pid, '' if x.group(1) == 'AT_FDCWD' else x.group(1), x.group(2), name_) if name_ else None
        bw = prog is not None and os.path.realpath(prog) in BWRAP_PATHS
        if bw:
            jails[pid] = Jail(pid, jails.get(jail_of.get(pid)), args[args.index('['):])
            jail_of[pid] = pid
        elif jail_of.get(pid) in jails:
            jails[jail_of[pid]].setup = False
        continue
    if ret == '?' or ret.startswith('-'): continue
    paths = s_re.findall(args)
    if name == 'chdir' and paths:
        cwd[pid] = resolve(pid, 'AT_FDCWD', None, unesc(paths[0][2])); continue
    if name == 'fchdir':
        d = re.match(r'^\d+<([^>]*)>', args); cwd[pid] = d.group(1) if d else None; continue
    if name in ('open', 'openat', 'openat2'):
        if not any(f in args for f in WR): continue
        paths = paths[:1]
    elif name == 'bind':   # a Unix socket's path; an abstract name (sun_path=@"...") or another family creates no file
        if 'sun_path="' not in args: continue
        paths = paths[:1]
    elif name in ('creat', 'mkdir', 'mkdirat', 'mknod', 'mknodat', 'unlink', 'unlinkat', 'truncate', 'rmdir'):
        paths = paths[:1]
    elif name in ('rename', 'renameat', 'renameat2', 'link', 'linkat'):
        paths = paths[:2]
    elif name in ('symlink', 'symlinkat'):
        paths = paths[-1:]   # the link's own path, not its target
    else:
        continue
    for fd, dec, p in paths:
        a = resolve(pid, fd, dec, unesc(p))
        if a is None:
            rel_unknown += 1; unknown_lines.append(f"UNKNOWN pid {pid}: ?/{unesc(p)} {name} (unknown cwd)"); continue
        record(pid, name, a)

for (p, n), c in sorted(out.items()): print(c, p, n)
for (p, n, j, t), c in sorted(jail_out.items()): print(f"JAIL pid {j}: {c} {p} {n}{t}")
for u in unknown_lines: print(u)
print(f"# {len(out)} distinct path(s) outside {' '.join(allowed)}; {rel_unknown} relative path(s) with an unknown cwd; "
      f"{len(unknown_lines)} UNKNOWN; {len(jail_out)} in a bwrap jail's private mounts or setup", file=sys.stderr)
sys.exit(1 if out or unknown_lines else 0)
