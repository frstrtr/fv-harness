#!/usr/bin/env bash
# c173_harness_record.sh OUTDIR C1_DIR — control c173: CLOSE closes a task only if the harness was clean, and the same,
# before and after AUDIT, before and after COUPLE, and at CLOSE. C1_DIR is control c1's directory (its gate PASS).
# Each case is a task of its own on a harness of its own: a copy of this one whose verify_proof.sh and run_fuzz.sh are
# replaced by stand-ins (they write c1's gate run and a complete campaign record, so a case takes seconds), then
# recorded with deploy_manifest.sh. formal_task.py and everything CLOSE runs are the real ones. The steps are the real
# audit, couple and close, not forged states.
#   Closed: (a) a clean deployment with config/hosts.env and a new lock added: the closure names the digest of the
#     harness's files, equal at every step, and no step leaves a compiled file in the harness; (b) a clean git checkout with the same two
#     untracked files.
#   Refused (exit 3, ERROR, no closure), for the reason named:
#   (c) a script edited before AUDIT and put back before CLOSE; (d) edited only at CLOSE; (e) edited during COUPLE;
#   (f) edited between AUDIT and COUPLE with a new manifest, so that each record is clean; (g) the same in a checkout,
#   committed between COUPLE and CLOSE; (h) a deployment without its manifest; (i) a copy inside a repository that does
#   not track it; (j) a checkout whose index hides the edit (assume-unchanged); (k) a new module beside the scripts;
#   (l) a compiled file in scripts/__pycache__; (m) config/hosts.env changed between two steps; (n) a script replaced by
#   a link to a file of the same content; (o) a task without harness records (its steps ran before this check existed);
#   (t) a script edited while CLOSE runs, after its first record; in a checkout, (u) an untracked file in fuzz/ and (v) an
#   untracked module in scripts/ that git ignores, so git status does not show it.
#   (w) fuzz/ replaced by a link to a directory of the same content.
#   FV_DEV_HARNESS=REASON (development): (p) on an edited harness: exit 0, state NOT_COUNTABLE, the bundle and
#   closure.md say so first, status says not closed, evidence_guard.py refuses it; (q) the same on a clean harness; (r)
#   set at AUDIT only: refused at CLOSE; (s) without a reason: nothing runs.
# Red: formal_task.py before this check: every case of (c) to (o) and (t) to (v) is CLOSED, and (p) to (r) too.
# Prints one line "c173_harness_record OK|WRONG|ERROR ...".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:?usage: c173_harness_record.sh OUTDIR C1_DIR}"; C1="${2:?C1_DIR}"; mkdir -p "$OUT"; W=$(cd "$(mktemp -d "$OUT/c173.XXXX")" && pwd)
r=""; se=""; done_=""; LOCK="$ROOT/locks/conservation.sha256"; LD=$(sha256sum < "$LOCK" | cut -d' ' -f1)
CLOSED_STATE=CLOSED; [ -n "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ] && CLOSED_STATE=REHEARSED
fail_setup() { echo "c173_harness_record ERROR setup: $1 (see $W)"; exit 2; }
[ "$(jq -r .verdict "$C1/run/verdict.json" 2>/dev/null)" = PASS ] || fail_setup "no gate PASS in $C1/run"
R="$W/root"; mkdir -p "$R/tasks" "$R/tmp" || fail_setup "its directories could not be made"
P="$W/project"; cp -r "$C1/project" "$P" && rm -rf "${P:?}/.lake" && cp -r "$ROOT/fixtures/conservation_cpp/impl" "$W/impl" \
  && cp -r "$ROOT/fixtures/conservation_cpp/fuzz" "$W/fuzz" || fail_setup "the project copy"
gitc() { git -C "$1" -c user.name=c173 -c user.email=c173@localhost -c core.hooksPath=/dev/null -c commit.gpgsign=false "${@:2}"; }
gitc "$P" init -q && gitc "$P" add -A && gitc "$P" commit -qm c173 || fail_setup "the project's repository"
python3 -I -B "$ROOT/scripts/source_digests.py" --impl-dir "$W/impl" --binding-dir "$W/fuzz" --exclude "$W/fuzz/corpus" > "$W/src.json" || fail_setup "the source record"
jq -n --arg d "$LD" --slurpfile s "$W/src.json" --arg ps "$(sha256sum < "$P/spec/coupling.pins" 2> /dev/null | cut -d' ' -f1)" '{lang: "cpp", verdict: "PASS", lock_digest: $d, source_digests: $s[0],
  corpus: ($s[0].binding_dir + "/corpus"), env: {overrides: []}, classes: {inputs: 10, retention: {complete: true, runs: 200000, retained: []}},
  rehearsal: ($ENV.FV_TEST_HOOK_REHEARSAL_KEY // null), binding_signature: (if $ps == "" then null else {file_sha256: $ps} end)}' > "$W/fuzz.json" || fail_setup "the campaign record"

# The base harness: the directories formal_task.py needs, the two stand-ins, no manifest yet.
B="$W/base"; mkdir -p "$B"
(cd "$ROOT" && tar -cf - --exclude=__pycache__ --exclude=./config/hosts.env ./config ./fuzz ./prover ./scripts ./locks) | tar -xf - -C "$B" || fail_setup "the harness copy"
cat > "$B/scripts/verify_proof.sh" <<SH
#!/usr/bin/env bash
# c173 stand-in: the gate run of control c1
while [ \$# -gt 0 ]; do case "\$1" in --out) out="\$2"; shift ;; esac; shift; done
cp -r "$C1/run" "\$out"
SH
cat > "$B/fuzz/run_fuzz.sh" <<SH
#!/usr/bin/env bash
# c173 stand-in: a complete campaign record; FV_C173_EDIT names a file it edits while it runs
while [ \$# -gt 0 ]; do case "\$1" in --out) out="\$2"; shift ;; esac; shift; done
mkdir -p "\$out" && cp "$W/fuzz.json" "\$out/fuzz.json"
[ -z "\${FV_C173_EDIT:-}" ] || echo "# c173: edited during the campaign" >> "\$FV_C173_EDIT"
SH
chmod +x "$B/scripts/verify_proof.sh" "$B/fuzz/run_fuzz.sh"
# The lock check is the real one; FV_C173_EDIT_CLOSE names a file it edits first (CLOSE runs it, the two stand-ins do not).
sed -i '2i [ -z "${FV_C173_EDIT_CLOSE:-}" ] || echo "# c173: edited during CLOSE" >> "$FV_C173_EDIT_CLOSE"' "$B/scripts/spec_lock.sh"
grep -q FV_C173_EDIT_CLOSE "$B/scripts/spec_lock.sh" || fail_setup "the lock check's edit"
VICTIM=scripts/gate_inner.sh   # the edited script: one the gate runs and formal_task.py never reads

new() { # new KEY deploy|git|bare : the case's harness H and its task, in state AUDIT
  K="$1"; H="$W/h-$K"; T="c173-$K"; TD="$R/tasks/$T"; mkdir -p "$TD" && cp -r "$B" "$H" || { se+="($K) the copy; "; return 1; }
  case "$2" in
    deploy) bash "$H/scripts/deploy_manifest.sh" "c173-$K" > /dev/null || se+="($K) the manifest; " ;;
    git) { gitc "$H" init -q && gitc "$H" add -A -f && gitc "$H" commit -qm "c173 harness"; } || se+="($K) the checkout; " ;;
  esac
  jq -n --arg t "$T" --arg p "$P" --arg l "$LOCK" --arg d "$LD" --arg cm "$W/fuzz" --arg im "$W/impl" '{task: $t, state: "AUDIT", project: $p,
    lock: $l, lock_digest: $d, lang: "cpp", cpp: {lang: "cpp", cmake_dir: $cm, impl_dir: $im, target: "diff_transfer", runs: 1000}, history: [],
    stubs: {}, rounds: 0}' > "$TD/state.json" || se+="($K) the task; "; }
ft() { env -u FV_DEV_HARNESS FV_ROOT="$R" ${DEV+FV_DEV_HARNESS="$DEV"} ${EDIT:+FV_C173_EDIT="$EDIT"} ${EDITC:+FV_C173_EDIT_CLOSE="$EDITC"} python3 -I "$H/scripts/formal_task.py" "$@" >> "$W/$K.out" 2>&1; }
ub() { grep -qs "^binding $2 $3\$" "$1/spec/coupling.pins" || echo "--unsigned-binding=$4"; }   # ub PROJECT LANG TARGET REASON: needed until the lock signs this binding
st() { jq -r .state "$TD/state.json" 2>/dev/null; }
step() { # step audit|couple : the step must pass (the refusal is CLOSE's)
  local want; case "$1" in audit) want=COUPLE ;; couple) want=CLOSE ;; esac
  ft "$1" "$T"; local rc=$?; [ $rc -eq 0 ] && [ "$(st)" = "$want" ] || se+="($K) $1: exit $rc, state $(st) [$(tail -1 "$W/$K.out" | cut -c1-120)]; "; }
refused() { # refused PATTERN : close, which must refuse for that reason
  ft close "$T" $(ub "$P" cpp diff_transfer c173); local rc=$? why; why=$(jq -r '.history[-1].note // ""' "$TD/state.json")
  if [ $rc -eq 3 ] && [ "$(st)" = ERROR ] && [ ! -e "$TD/closure.json" ] && grep -qE -- "^CLOSE refused: .*$1" <<< "$why"; then done_+="$K "
  else r+="($K) close: exit $rc, state $(st), closure $([ -e "$TD/closure.json" ] && echo written || echo none) [${why:0:110}] (want a refusal: $1); "; fi; }
closed() { # closed : close, which must close
  ft close "$T" $(ub "$P" cpp diff_transfer c173); local rc=$?
  if [ $rc -eq 0 ] && [ "$(st)" = "$CLOSED_STATE" ] && jq -e '.harness as $h | $h.dirty == false and ($h.files_sha256 | length) == 64
       and ([.harness_steps[][] | .files_sha256 == $h.files_sha256 and .commit == $h.commit and .dirty == false] | length == 4 and all)' "$TD/closure.json" > /dev/null \
     && grep -qE '^.*Harness: .*clean; files `[0-9a-f]{64}`, the same at AUDIT, COUPLE and CLOSE' "$TD/closure.md"; then done_+="$K "
  else r+="($K) close: exit $rc, state $(st) (want $CLOSED_STATE with one harness digest at every step) [$(tail -1 "$W/$K.out" | cut -c1-160)]; "; fi; }
edit() { echo "# c173: edited" >> "$H/$VICTIM"; }
unset DEV EDIT EDITC

new a deploy; echo "# c173: site settings" > "$H/config/hosts.env"; echo x > "$H/locks/c173-added.sha256"
step audit; step couple; closed
pc=$(find "$H" -name '*.pyc' | head -1); [ -z "$pc" ] || r+="(a) a step left a compiled file in the harness: ${pc#"$H"/}; "
jq -e '.harness.site["config/hosts.env"] | length == 64' "$TD/closure.json" > /dev/null 2>&1 || r+="(a) the closure does not name the digest of config/hosts.env; "
new b git; echo "# c173: site settings" > "$H/config/hosts.env"; echo x > "$H/locks/c173-added.sha256"; step audit; step couple; closed
new c deploy; cp -p "$H/$VICTIM" "$W/victim"; edit; step audit; cp -p "$W/victim" "$H/$VICTIM"; step couple; refused "before AUDIT, the harness differs from commit c173-c .*$VICTIM"
new d deploy; step audit; step couple; edit; refused "at CLOSE, the harness differs from commit c173-d .*$VICTIM"
new e deploy; step audit; EDIT="$H/$VICTIM"; step couple; EDIT=""; refused "after COUPLE, the harness differs from commit c173-e .*$VICTIM"
new f deploy; step audit; edit; rm -f "$H/DEPLOYED_MANIFEST.sha256"; bash "$H/scripts/deploy_manifest.sh" c173-f > /dev/null; step couple
refused "the harness changed during the task: .*before COUPLE commit c173-f"
new g git; step audit; step couple; edit; gitc "$H" commit -qam "c173 edit" || se+="(g) the commit; "; refused "the harness changed during the task: .*at CLOSE commit"
new h deploy; rm -f "$H/DEPLOYED_MANIFEST.sha256"; step audit; step couple; refused "could not be compared with a commit .*no DEPLOYED_MANIFEST"
new i bare; (cd "$W/h-i" && git init -q && echo x > other && gitc . add other && gitc . commit -qm other) || se+="(i) the outer repository; "
step audit; step couple; refused "could not be compared with a commit .*neither a deployment nor a git checkout"
new j git; git -C "$H" update-index --assume-unchanged "$VICTIM" || se+="(j) the index flag; "; edit
[ -z "$(git -C "$H" status --porcelain --untracked-files=no)" ] || se+="(j) git status shows the edit; "
step audit; step couple; refused "before AUDIT, the harness differs from commit .*$VICTIM"
new k deploy; echo "raise SystemExit" > "$H/scripts/json.py"; step audit; step couple; refused "not the commit's: scripts/json.py"
new l deploy; mkdir -p "$H/scripts/__pycache__"; echo x > "$H/scripts/__pycache__/c173.pyc"; step audit; step couple; refused "not the commit's: scripts/__pycache__/c173.pyc"
new m deploy; echo "# one" > "$H/config/hosts.env"; step audit; echo "# two" > "$H/config/hosts.env"; step couple; refused "the harness changed during the task"
new n deploy; cp -p "$H/$VICTIM" "$W/same"; ln -sf "$W/same" "$H/$VICTIM"; step audit; step couple; refused "before AUDIT, the harness differs from commit c173-n .*$VICTIM"
new w deploy; mv "$H/fuzz" "$W/fuzz-elsewhere" && ln -s "$W/fuzz-elsewhere" "$H/fuzz" || se+="(w) the link; "; step audit; step couple; refused "before AUDIT, the harness differs from commit c173-w .*fuzz"
new o deploy; step audit; step couple; jq 'del(.harness)' "$TD/state.json" > "$W/o.json" && cp "$W/o.json" "$TD/state.json"; refused "the task has no harness record of its AUDIT"
new u git; echo x > "$H/fuzz/c173_added.cmake"; step audit; step couple; refused "not the commit's: fuzz/c173_added.cmake"
new v git; echo "scripts/json.py" >> "$H/.git/info/exclude"; echo "raise SystemExit" > "$H/scripts/json.py"
[ -z "$(git -C "$H" status --porcelain --untracked-files=all)" ] || se+="(v) git status shows the ignored file; "
step audit; step couple; refused "not the commit's: scripts/json.py"
new t deploy; step audit; step couple; EDITC="$H/$VICTIM"; refused "the harness differs from commit c173-t .*$VICTIM.*during CLOSE"; EDITC=""
# The development setting. Inside a pre-sign rehearsal it is refused (a rehearsal needs a clean harness): not run there.
if [ -z "${FV_TEST_HOOK_REHEARSAL_KEY:-}" ]; then
  for k in p q; do
    new $k deploy; [ $k = q ] || edit; DEV="c173: development"; step audit; step couple; ft close "$T" $(ub "$P" cpp diff_transfer c173); rc=$?; unset DEV
    { [ $rc -eq 0 ] && [ "$(st)" = NOT_COUNTABLE ] && [ "$(jq -r 'keys_unsorted[0]' "$TD/closure.json")" = development ] \
      && jq -e --arg k $k '.development | .countable == false and (.steps | length) == 3 and .steps[0].reason == "c173: development"
           and (if $k == "p" then (.harness_refusal | contains("differs from commit")) else .harness_refusal == null end)' "$TD/closure.json" > /dev/null \
      && grep -q '^DEVELOPMENT RUN — NOT COUNTABLE (FV_DEV_HARNESS: c173: development)' <<< "$(head -1 "$TD/closure.md")" \
      && ! grep -q '"to": "CLOSED"' "$TD/state.json"; } || r+="($k) exit $rc, state $(st) (want 0, NOT_COUNTABLE) [$(tail -1 "$W/$k.out" | cut -c1-120)]; "
    FV_ROOT="$R" python3 -I "$H/scripts/formal_task.py" status "$T" > "$W/$k-status.out" 2>&1
    sed -n '/^{/,/^}/p' "$W/$k-status.out" | jq -e '.closed == false and (.not_closed | contains("development run"))' > /dev/null || r+="($k) status does not say it is not closed; "
    for f in closure.json closure.md state.json; do
      python3 -I -B "$ROOT/scripts/evidence_guard.py" "$TD/$f" > "$W/$k-guard.out" 2>&1; [ $? -eq 1 ] || r+="($k) evidence_guard.py does not refuse $f; "; done
    done_+="$k "
  done
  new r deploy; DEV="c173: audit only"; step audit; unset DEV; step couple; refused "a step of this task ran with FV_DEV_HARNESS"
  new s deploy; DEV=" "; ft audit "$T"; rc=$?; unset DEV
  { [ $rc -eq 1 ] && [ "$(st)" = AUDIT ] && grep -q 'FV_DEV_HARNESS needs a reason' "$W/s.out"; } && done_+="s " || r+="(s) an empty reason: exit $rc, state $(st); "
fi
if [ -n "$se" ]; then echo "c173_harness_record ERROR setup: $se${r:+also: $r}(see $W)"; exit 2
elif [ -z "$r" ]; then
  rm -rf "${W:?}"/h-* "${W:?}/base"
  echo "c173_harness_record OK closed only on one clean harness: (a) a deployment with hosts.env and a lock added, (b) a checkout with the same: $CLOSED_STATE; refused, each for its own reason: an edit undone before CLOSE, at CLOSE only, during COUPLE, during CLOSE, recorded or committed between steps; no manifest, a copy inside another repository, an edit hidden in the index, an added module or other file (untracked or ignored in a checkout too), a compiled file, changed site settings, a link, no records; FV_DEV_HARNESS never ends CLOSED (cases: ${done_% })"
else echo "c173_harness_record WRONG $r(see $W)"; exit 1; fi
