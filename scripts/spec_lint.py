#!/usr/bin/env python3
"""spec_lint.py TREE: policy lint over the spec side of a project tree: every *.lean file of TREE outside .lake and
spec/solution (the solution has its own lint), the lakefile and the package manifest.

The spec's own code is compiled by the gate, and what it runs while it is compiled can change what the spec checkers
later read (a macro registered by an initializer, a theorem stored without the kernel's check, a rewritten build
file). So the spec may not hold code that runs at build time or that changes what its text means. Refused, outside
comments:

  import Lean* / import Lake*      the compiler's own modules (elaborator and environment code needs them)
  #eval #exit run_cmd run_elab run_meta
  initialize builtin_initialize
  set_option debug.*  skipKernelTC
  implemented_by extern unsafe
  csimp                            it makes the compiled oracle run another function than the one the proofs speak about
                                   (the gate's stage spec_code checks what such a theorem rests on; refused here for now)
  _unsafe_rec _impl _override      as a part of a name: what the compiler looks up beside f (f._unsafe_rec) for its own
                                   copy of f; one written by the author could take the place of f in the oracle
  @[export NAME] of a reserved NAME  a C name that another part of the fuzzer defines or may define: the oracle would run
                                   in its place, or the reverse. Refused: what is no plain C identifier; lean_*, l_*,
                                   lp_*, initialize_*, runtime_initialize_*, meta_initialize_* and _* (the Lean runtime and
                                   what Lean compiles, the C and C++ runtimes); LLVMFuzzer*, main, fv_bytes_*, fv_oracle_init, fv_classify_build_marker
                                   (libFuzzer and the harness). The gate's stage spec_code reads the names from the
                                   compiled modules and also refuses each one that the linked libraries define.
  computed_field                   a field computed by the author's function under a type, with no `def` the
                                   mutation generator reads: its logic would be neither mutated nor listed
  syntax macro macro_rules elab elab_rules notation infix infixl infixr prefix postfix declare_syntax_cat
  unif_hint binder_predicate include_str by_elab simproc (and dsimproc, simproc_decl, ...)
                                   each changes how later text is read or proved, or reads a file, and the statement does
                                   not show it. The list helps the signer; it is not complete

The build's own configuration is the spec author's as well, and runs or steers the build:

  lakefile.lean                    refused (it is Lean code that Lake runs)
  lakefile.toml                    only the keys name, version, defaultTargets and [[lean_lib]] tables with name,
                                   srcDir, roots, globs: no require, no other table, no options, plugins or
                                   arguments for the compiler
  lake-manifest.json               must list no package

One line per finding, "SPEC-LINT <file>:<line>: <what>", and exit 1; "SPEC-LINT clean <n> file(s)" and exit 0. It
fails closed: a file that is no regular file or no UTF-8 is a finding. Comments are found by scripts/lean_lex.py
(shared with solution_lint.sh), which reads a subset of Lean 4.36's lexical forms with no token table: `--`
and `/-` inside a string, a character literal or a «name» start no comment, so `def «x/-»` ... `def «-/»` hides
nothing, and a comment, string, character or name part may start only where no token of Lean can end (after a line
start, whitespace, a comment, `(`, `[`, `{` or `,`); that and the other forms the reviews found Lean to read otherwise
(an escape Lean does not read, a `{` in a string, a form that does not end on its line, a control character, ...)
are findings. Imports are an allow list: Init, Std and the modules of the tree's own lakefile.toml (lean_lex.py
import_findings). Only comments are removed; string contents are read as code. The lint reads text: it helps the
signer, it is not the security boundary (README, "Security model"); the checkers' structural rules and the kernel
replay are the other layers."""
import os, re, sys

WORDS = ["run_cmd", "run_elab", "run_meta", "initialize", "builtin_initialize", "skipKernelTC", "implemented_by",
         "extern", "unsafe", "computed_field", "syntax", "macro", "macro_rules", "elab", "elab_rules", "notation", "infix", "infixl",
         "infixr", "prefix", "postfix", "declare_syntax_cat", "run_tac", "docs_to_verso"]
RULES = [(re.compile(r"(?<![\w.'])import\s+(?:all\s+)?(?:Lean|Lake)"), "import of the compiler's own modules (Lean*, Lake*)"),
         (re.compile(r"#eval|#exit"), "#eval or #exit"),
         (re.compile(r"set_option\s+debug\."), "set_option debug.*"),
         (re.compile(r"(?<![\w'])csimp(?![\w'])"), "csimp (the compiled oracle would run another function than the proofs speak about; a fast version with a full proof may be allowed later)"),
         (re.compile(r"(?<![\w'])(?:_unsafe_rec|_impl|_override)(?![\w'])"), "a name that Lean's compiler looks up for its own copy of a function (_unsafe_rec, _impl, _override)"),
         (re.compile(r"(?<![\w'])doc\.verso"), "the option doc.verso* (Lean elaborates the code blocks of doc comments)"),
         (re.compile(r"(?:@\[|attribute\s*\[)[^\]]*?(?<![\w.'])(init|builtin_init|command_elab|term_elab|tactic|delab|builtin_\w+)(?![\w'])"),
          "an attribute that registers code Lean runs while it elaborates or loads (init, *_elab, tactic, delab, builtin_*)"),
         (re.compile(r"(?<![\w'])(unif_hint|binder_predicate|include_str|by_elab|(?:builtin_)?(?:cbv_)?d?simproc(?:_\w+)?)(?![\w'])"),
          "%s: changes how later text is read or proved, or reads a file, and the statement does not show it"),
         (re.compile(r"(?<![\w'])(" + "|".join(WORDS) + r")(?![\w'])"), None)]


_LEX = []


def _lean_lex():
    """scripts/lean_lex.py, by its path (python3 -I puts no script directory on the module path); loaded once."""
    if _LEX: return _LEX[0]
    import importlib.util
    sp = importlib.util.spec_from_file_location("lean_lex", os.path.join(os.path.dirname(os.path.abspath(__file__)), "lean_lex.py"))
    m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
    _LEX.append(m)
    return m


def strip_comments(text):
    """The lines of text without comments, and the findings (line, what) where Lean's reading is not certain: Lean's
    lexical forms (scripts/lean_lex.py), so that `--` and `/-` in a string, a character or a «name» start nothing."""
    return _lean_lex().mask(text)


def lint(path, rel):
    try:
        text = open(path, "rb").read().decode("utf-8")
    except (OSError, UnicodeDecodeError) as e:
        return [(0, f"cannot be read as UTF-8 text ({type(e).__name__})")]
    lines, found = strip_comments(text)
    found += _lean_lex().import_findings(text, ROOTS)
    for no, code in enumerate(lines, 1):
        code = code.replace("«", "").replace("»", "")   # `«doc».verso` is the name doc.verso
        for rx, what in RULES:
            m = rx.search(code)
            if m: found.append((no, (what or "%s").replace("%s", m.group(m.lastindex or 0))))
    joined = "\n".join(lines).replace("«", "").replace("»", "")   # an attribute list may go over several lines
    for at in re.finditer(r"(?:@\[|attribute\s*\[)([^\]]*)", joined):
        for e in re.finditer(r"(?<![\w.'])export\s+([^\s,\]]+)", at.group(1)):
            why = export_refused(e.group(1))
            if why: found.append((joined.count("\n", 0, at.start(1) + e.start()) + 1, f"export {e.group(1)[:60]}: {why}"))
    return sorted(found)


EXPORT_PREFIXES = ("lean_", "l_", "lp_", "initialize_", "runtime_initialize_", "meta_initialize_", "_", "LLVMFuzzer", "fv_bytes_")
EXPORT_NAMES = ("main", "fv_oracle_init", "fv_classify_build_marker")


def export_refused(name):
    """Why a C name may not be exported by a spec, or None (also used by the gate's stage spec_code)."""
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name): return "no plain C identifier"
    p = next((p for p in EXPORT_PREFIXES if name.startswith(p)), None)
    if p: return f"names with {p} belong to the Lean, C or C++ runtime, to libFuzzer or to the harness"
    return "a name of libFuzzer's or the harness's own" if name in EXPORT_NAMES else None


ROOTS = set()


TOP_KEYS = {"name", "version", "defaultTargets"}
LIB_KEYS = {"name", "srcDir", "roots", "globs"}


def lint_lakefile(root):
    """Findings (file, line, what) for the lakefile and the manifest of the tree."""
    out = []
    if os.path.lexists(os.path.join(root, "lakefile.lean")):
        out.append(("lakefile.lean", 0, "a lakefile.lean (Lean code that Lake runs): use lakefile.toml"))
    p = os.path.join(root, "lakefile.toml")
    if os.path.islink(p) or not os.path.isfile(p):
        out.append(("lakefile.toml", 0, "missing or not a regular file"))
    else:
        try:
            lines = open(p, "rb").read().decode("utf-8").split("\n")
        except (OSError, UnicodeDecodeError):
            lines = None; out.append(("lakefile.toml", 0, "cannot be read as UTF-8 text"))
        table = None
        for no, line in enumerate(lines or [], 1):
            t = line.strip()
            if not t or t.startswith("#"): continue
            if t.startswith("["):
                table = t
                if t != "[[lean_lib]]": out.append(("lakefile.toml", no, f"the table {t[:40]} (only [[lean_lib]] is allowed)"))
                continue
            m = re.match(r"([A-Za-z_][A-Za-z0-9_]*)\s*=", t)
            if not m:
                out.append(("lakefile.toml", no, "a line that is no plain key = value, table header or comment")); continue
            if m.group(1) not in (TOP_KEYS if table is None else LIB_KEYS):
                out.append(("lakefile.toml", no, f"the key {m.group(1)} (allowed: {' '.join(sorted(TOP_KEYS if table is None else LIB_KEYS))})"))
        if lines is not None:   # a library named or rooted in Init, Std, Lean or Lake would widen the import allow list
            try:
                import tomllib
                libs = tomllib.loads("\n".join(lines)).get("lean_lib", [])
                for lib in libs if isinstance(libs, list) else []:
                    if not isinstance(lib, dict): continue
                    r = sorted((_lean_lex().lib_roots(lib) | {str(lib.get("name", "")).split(".")[0]}) & {"Init", "Std", "Lean", "Lake"})
                    if r: out.append(("lakefile.toml", 0, f"the library {str(lib.get('name'))[:40]} is named or rooted in {', '.join(r)}"))
            except ValueError as e:
                out.append(("lakefile.toml", 0, f"cannot be read as TOML ({type(e).__name__})"))
    p = os.path.join(root, "lake-manifest.json")
    if os.path.lexists(p):
        try:
            import json
            pk = json.loads(open(p, "rb").read().decode("utf-8")).get("packages")
            if pk != []: out.append(("lake-manifest.json", 0, "lists a package (a dependency's code is built and not read here)"))
        except Exception as e:
            out.append(("lake-manifest.json", 0, f"cannot be read ({type(e).__name__})"))
    return out


def main():
    if len(sys.argv) != 2 or not os.path.isdir(sys.argv[1]):
        print("SPEC-LINT usage: spec_lint.py TREE (a directory)"); return 2
    root, hits, n = sys.argv[1], 0, 0
    ROOTS.update(_lean_lex().lake_roots(os.path.join(root, "lakefile.toml")))
    for rel, no, what in lint_lakefile(root):
        print(f"SPEC-LINT {rel}:{no}: {what}"); hits += 1
    for d, dirs, files in os.walk(root):
        if d == root: dirs[:] = [x for x in dirs if x not in (".lake", ".git")]
        if os.path.relpath(d, root) == "spec": dirs[:] = [x for x in dirs if x != "solution"]
        dirs.sort()
        for f in sorted(files) + [x for x in dirs if os.path.islink(os.path.join(d, x))]:
            p = os.path.join(d, f); rel = os.path.relpath(p, root)
            if os.path.islink(p) or not os.path.isfile(p):
                print(f"SPEC-LINT {rel}:0: not a regular file"); hits += 1; continue
            if not f.endswith(".lean") or rel == "lakefile.lean": continue
            n += 1
            for no, what in lint(p, rel):
                print(f"SPEC-LINT {rel}:{no}: {what}"); hits += 1
    if hits: return 1
    if not n:
        print("SPEC-LINT no .lean file in the tree"); return 1
    print(f"SPEC-LINT clean {n} file(s)"); return 0


if __name__ == "__main__":
    sys.exit(main())
