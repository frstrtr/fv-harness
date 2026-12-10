#!/usr/bin/env python3
"""spec_lint.py CHALLENGE-DIR: policy lint over the spec side (every *.lean file under spec/challenge).

The spec's own code is compiled by the gate, and what it runs while it is compiled can change what the spec checkers
later read (a macro registered by an initializer, a theorem stored without the kernel's check, a rewritten build
file). So the spec may not hold code that runs at build time or that changes what its text means. Refused, outside
comments:

  import Lean* / import Lake*      the compiler's own modules (elaborator and environment code needs them)
  #eval #exit run_cmd run_elab run_meta
  initialize builtin_initialize
  set_option debug.*  skipKernelTC
  implemented_by extern unsafe
  syntax macro macro_rules elab elab_rules notation infix infixl infixr prefix postfix declare_syntax_cat

One line per finding, "SPEC-LINT <file>:<line>: <what>", and exit 1; "SPEC-LINT clean <n> file(s)" and exit 0. It
fails closed: a file that is no regular file or no UTF-8, and a line whose comments cannot be told from its strings
without Lean's own lexer (a comment marker after a string quote, a string that does not end on its line), are
findings. Only comments are removed; string contents are read as code. The lint reads text: it is the first layer,
the checkers' structural rules and the kernel replay are the others."""
import os, re, sys

WORDS = ["run_cmd", "run_elab", "run_meta", "initialize", "builtin_initialize", "skipKernelTC", "implemented_by",
         "extern", "unsafe", "syntax", "macro", "macro_rules", "elab", "elab_rules", "notation", "infix", "infixl",
         "infixr", "prefix", "postfix", "declare_syntax_cat"]
RULES = [(re.compile(r"(?<![\w.'])import\s+(?:all\s+)?(?:Lean|Lake)"), "import of the compiler's own modules (Lean*, Lake*)"),
         (re.compile(r"#eval|#exit"), "#eval or #exit"),
         (re.compile(r"set_option\s+debug\."), "set_option debug.*"),
         (re.compile(r"(?<![\w'])(" + "|".join(WORDS) + r")(?![\w'])"), None)]


def strip_comments(text):
    """The lines of text without comments, and the findings (line, what) where that cannot be done safely."""
    out, bad, depth = [], [], 0
    for no, line in enumerate(text.split("\n"), 1):
        keep, i, quoted = [], 0, False
        while i < len(line):
            two = line[i:i + 2]
            if depth:
                if two == "/-": depth += 1; i += 2
                elif two == "-/": depth -= 1; i += 2
                else: i += 1
                continue
            if two == "/-" or two == "--":
                if quoted:
                    bad.append((no, "a comment marker after a string quote on one line (put the comment on its own line)"))
                    keep.append(line[i:]); i = len(line); break
                if two == "--": break
                depth = 1; i += 2; keep.append(" "); continue
            if line[i] == '"': quoted = True
            keep.append(line[i]); i += 1
        code = "".join(keep)
        if len(re.findall(r'(?<!\\)"', code)) % 2:
            bad.append((no, "a string that does not end on its line"))
        out.append(code)
    if depth: bad.append((len(out), "a block comment that does not end"))
    return out, bad


def lint(path, rel):
    try:
        text = open(path, "rb").read().decode("utf-8")
    except (OSError, UnicodeDecodeError) as e:
        return [(0, f"cannot be read as UTF-8 text ({type(e).__name__})")]
    lines, found = strip_comments(text)
    for no, code in enumerate(lines, 1):
        for rx, what in RULES:
            m = rx.search(code)
            if m: found.append((no, what or m.group(1)))
    return sorted(found)


def main():
    if len(sys.argv) != 2 or not os.path.isdir(sys.argv[1]):
        print("SPEC-LINT usage: spec_lint.py CHALLENGE-DIR (a directory)"); return 2
    root, hits, n = sys.argv[1], 0, 0
    for d, dirs, files in os.walk(root):
        dirs.sort()
        for f in sorted(files) + [x for x in dirs if os.path.islink(os.path.join(d, x))]:
            p = os.path.join(d, f); rel = os.path.relpath(p, root)
            if os.path.islink(p) or not os.path.isfile(p):
                print(f"SPEC-LINT {rel}:0: not a regular file"); hits += 1; continue
            if not f.endswith(".lean"): continue
            n += 1
            for no, what in lint(p, rel):
                print(f"SPEC-LINT {rel}:{no}: {what}"); hits += 1
    if hits: return 1
    if not n:
        print("SPEC-LINT no .lean file under the challenge directory"); return 1
    print(f"SPEC-LINT clean {n} file(s)"); return 0


if __name__ == "__main__":
    sys.exit(main())
