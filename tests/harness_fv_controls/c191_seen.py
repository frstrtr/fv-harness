#!/usr/bin/env python3
# c191_seen.py BINARY CORPUS TMP — for control c191: what libFuzzer sees of the inputs in CORPUS, in one line:
#   cov: N         the places that they hit, from a replay (-runs=0). libFuzzer starts with an input of its own that it does not count; with
#                  bytes that differ, the driver keeps that one (FV_LOOK_KEEP), so the places of keeping an input are not in N
#   new: C/F       in a merge, the places (C), and the places with how often an input hits them (F), that the inputs after the first add. The
#                  first is left out: there the driver keeps it
#   kept: K HASH   how many inputs the merge keeps, and a hash of their names
# Not compared: libFuzzer's feature for the depth of the stack. It depends on the address at which the stack starts, and one binary does not
# repeat it: 12 replays of the Rust driver gave 279 features 6 times and 280 features 6 times, and 280 in 12 of 12 under setarch -R.
# Each figure is taken three times. Where the three differ, the line is "NOT STEADY" with the three: the measure is at fault, not the driver.
import hashlib, os, re, subprocess, sys
binary, corpus, tmp = sys.argv[1:]


def once(tmp):
    os.makedirs(tmp + "/m")
    args = [binary, "-seed=1", "-max_len=4096", f"-artifact_prefix={tmp}/"]
    run = lambda *a: subprocess.run(args + list(a), capture_output=True, text=True, errors="replace")
    r = run("-runs=0", corpus)
    cov = re.findall(r"INITED +cov: (\d+)", r.stderr)
    places = re.findall(r"^INFO: Loaded \d+ modules +\((\d+) inline 8-bit counters\)", r.stderr, re.M)
    if r.returncode or len(cov) != 1: sys.exit(f"no replay: exit {r.returncode}")
    end = 8 * int(places[0]) if len(places) == 1 else float("inf")   # Python, JavaScript, Java: no line or several, and no code that measures the stack
    r = run("-merge=1", f"-merge_control_file={tmp}/control", tmp + "/m", corpus)
    if r.returncode: sys.exit(f"no merge: exit {r.returncode}")
    got = {"FT": [], "COV": []}   # one line for each input, with what the ones before it did not have
    for line in open(tmp + "/control"):
        w = line.split()
        if w and w[0] in got: got[w[0]].append(w[2:])
    if not len(got["FT"]) == len(got["COV"]) == len(os.listdir(corpus)): sys.exit(f"the merge read {len(got['FT'])} of {len(os.listdir(corpus))} inputs")
    new = len({p for x in got["COV"][1:] for p in x} - set(got["COV"][0])), len({f for x in got["FT"][1:] for f in x if int(f) < end} - set(got["FT"][0]))
    kept = sorted(os.listdir(tmp + "/m"))
    return (f"cov: {cov[0]} new: {new[0]}/{new[1]} kept: {len(kept)} {hashlib.sha256(''.join(k + chr(10) for k in kept).encode()).hexdigest()[:8]}")


lines = [once(f"{tmp}/{i}") for i in (1, 2, 3)]
print(lines[0] if len(set(lines)) == 1 else "NOT STEADY: " + " | ".join(lines))
