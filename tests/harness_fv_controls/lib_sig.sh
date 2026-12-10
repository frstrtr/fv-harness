# Sourced by the controls that send HUP, INT or QUIT, or rely on their default action (c40, c66, c67, c137, c145,
# c147, c149, c155). A control started with one of them ignored (a caller's `trap ''`, `nohup`, a job of a script
# started without job control) cannot tell the harness from its own start: a signal it sends is dropped by every
# process that inherits the disposition.
# shellcheck shell=bash

# sig_start NAME...: print the SigIgn mask the control's commands start with (one line); when HUP, INT or QUIT is ignored, or the mask
# cannot be read, print "NAME ERROR ..." for each result line the control owes and exit 2. ERROR, never WRONG: the
# start is at fault, and the harness was not tested.
sig_start() {
  # read by a child (sed reads its own status): what the control's commands inherit. The shell's own mask is not
  # that: bash ignores QUIT itself and gives its commands the disposition it was started with.
  local ign n; ign=$(sed -n 's/^SigIgn:[[:space:]]*//p' /proc/self/status 2>/dev/null)
  echo "start $1: SigIgn ${ign:-unreadable} (HUP, INT and QUIT, bits 0-2, must be 0)"   # not a result line: no "NAME " at its start
  if [[ "$ign" =~ ^[0-9a-f]{1,16}$ ]] && [ $(( 0x${ign: -1} & 7 )) = 0 ]; then return 0; fi
  for n in "$@"; do
    echo "$n ERROR started with HUP, INT or QUIT ignored (SigIgn ${ign:-unreadable}): the control's start, not the harness; start it with these signals at their default action"
  done
  exit 2
}
