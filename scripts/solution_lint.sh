#!/bin/bash -p
# bash -p (no BASH_ENV, ENV, SHELLOPTS or exported functions); TMOUT, FUNCNEST and POSIXLY_CORRECT unset, posix mode off.
unset -v TMOUT FUNCNEST POSIXLY_CORRECT; set +o posix
# solution_lint.sh PROJECT — policy lint over spec/solution/ (defence in depth; the kernels and
# comparator are the real judges). Exit 0 clean, 1 violations.
#
# Rules: only regular *.lean files under Solution.lean or Solution/; no file over 1000 lines;
# none of the escape hatches below outside comments.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

proj="$1"; sol="$proj/$FV_SOLUTION_REL"
# The project's lakefile names its own modules, the only imports allowed besides Init and Std (verify_proof.sh passes
# the locked project's; without one, only Init and Std).
lakefile="${2:-$proj/lakefile.toml}"; [ "$lakefile" = - ] || { [ -f "$lakefile" ] && [ ! -L "$lakefile" ]; } || lakefile=-
bad=0
flag() { echo "LINT: $*"; bad=1; }

[ -d "$sol" ] || { flag "missing $FV_SOLUTION_REL"; exit 1; }

while IFS= read -r -d '' f; do
  rel="${f#"$sol"/}"
  if [ -L "$f" ] || [ ! -f "$f" ]; then flag "$rel: not a regular file"; continue; fi
  case "$rel" in
    Solution.lean|Solution/*.lean) ;;
    *) flag "$rel: outside Solution.lean / Solution/**.lean"; continue ;;
  esac
  n=$(wc -l < "$f")
  [ "$n" -le 1000 ] || flag "$rel: $n lines (limit 1000, split the file)"
  # Blank the comments (scripts/lean_lex.py, shared with spec_lint.py: a subset of Lean 4.36's lexical forms, line
  # numbers kept), then look for forbidden constructs in what is left. Every form the reviews found Lean to read otherwise is a finding of
  # the lexer: `--` or `/-` right after a symbol, a string, «name» or comment that does not end, an escape Lean does not
  # read, a `{` in a string, a control character (a NUL included: the masked text holds a space in its place, so the
  # shell drops nothing), and more (lean_lex.py's header).
  rc=0; lx=$(python3 -I -B "$(dirname "$0")/lean_lex.py" --findings --roots "$lakefile" "$f" 2>&1) || rc=$?
  [ $rc -eq 0 ] || { flag "$rel: the lexer (scripts/lean_lex.py) failed, exit $rc: $(head -1 <<< "$lx" | cut -c1-160)"; continue; }
  [ -z "$lx" ] || while IFS= read -r h; do flag "$rel:$h"; done <<< "$lx"
  rc=0; masked=$(python3 -I -B "$(dirname "$0")/lean_lex.py" "$f" 2> /dev/null) || rc=$?
  [ $rc -eq 0 ] || { flag "$rel: the lexer (scripts/lean_lex.py) failed, exit $rc"; continue; }
  hits=$(printf '%s\n' "$masked" | sed 's/[«»]//g' |
    grep -nE '\b(sorry|admit|axiom|native_decide|implemented_by|extern|unsafe|trustCompiler|ofReduceBool|ofReduceNat|reduceBool|reduceNat|skipKernelTC|debug\.skip|elab|elab_rules|macro|macro_rules|syntax|notation|infix|infixl|infixr|prefix|postfix|declare_syntax_cat|initialize|builtin_initialize|run_cmd|run_elab|run_meta|run_tac|docs_to_verso|doc\.verso[A-Za-z_.]*|import\s+(all\s+)?(Lean|Lake))\b|#eval|#exit|(@\[|attribute *\[)[^]]*\b(extern|implemented_by|export|csimp|init|builtin_init|command_elab|term_elab|tactic|delab|builtin_[a-z_]+)\b' || true)
  [ -z "$hits" ] || while IFS= read -r h; do flag "$rel:$h"; done <<< "$hits"
  hits=$(printf '%s\n' "$masked" | sed 's/[«»]//g' | grep -nE '\b(unif_hint|binder_predicate|include_str|by_elab|(builtin_)?(cbv_)?d?simproc(_[A-Za-z0-9_]+)?)\b' || true)
  [ -z "$hits" ] || while IFS= read -r h; do flag "$rel:$h (changes how later text is read or proved, or reads a file, and the statement does not show it)"; done <<< "$hits"
done < <(find "$sol" -mindepth 1 ! -type d -print0)

[ -f "$sol/Solution.lean" ] || flag "Solution.lean missing"
[ "$bad" -eq 0 ] && echo "lint clean"
exit "$bad"
