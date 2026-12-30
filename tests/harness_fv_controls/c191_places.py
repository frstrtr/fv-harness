#!/usr/bin/env python3
# c191_places.py BINARY CORPUS FV_DIFF_RS — for control c191: the places (sancov counters) in the function with the Rust driver's step loop.
# One line for each line of source: how many counters stand for it, whether in the step loop, before it or outside, and how many of
# them the inputs in CORPUS hit. The last line, "IN THE LOOP", names all places of the step loop, hit or not.
# Needs readelf, nm and llvm-symbolizer. FV_DIFF_RS is the driver that BINARY was built with.
import collections,os,re,subprocess,sys
B,C,SRC=sys.argv[1:]
run=lambda *a,**k: subprocess.run(a,capture_output=True,text=True,errors="replace",**k)
sec={m[1]:(int(m[2],16),int(m[3],16)) for m in re.finditer(r"\] (\S+)\s+\w+\s+([0-9a-f]+) [0-9a-f]+ ([0-9a-f]+)",run("readelf","-SW",B).stdout)}
a,n=sec["__sancov_pcs"]
pcs=sorted((int(m[1],16),int(m[2],16)) for m in re.finditer(r"^([0-9a-f]+)\s+\S+\s+R_X86_64_RELATIV\w*\s+([0-9a-f]+)",run("readelf","-rW",B).stdout,re.M) if a<=int(m[1],16)<a+n)
pcs=[p for at,p in pcs if (at-a)%16==0]
fn=[]
for l in run("nm","-SC","--defined-only",B).stdout.splitlines():
    x=l.split(None,3)
    if len(x)==4 and "__libfuzzer_sys_run" in x[3]: fn.append((int(x[0],16),int(x[1],16)))
mine=[p for p in pcs if any(s<=p<s+z for s,z in fn)]
src=open(SRC).read().split("\n"); top=next(i for i,l in enumerate(src,1) if l.startswith("fn steps<B")); loop=next(i for i in range(top,len(src)) if src[i-1].startswith("    for i in 0..steps")); end=next(i for i in range(loop,len(src)) if src[i-1]=="    }")
out=run("llvm-symbolizer","--inlines","--obj="+B,input="".join(f"0x{p+1:x}\n" for p in mine)).stdout.strip().split("\n\n")
assert len(out)==len(mine),(len(out),len(mine))
g=collections.defaultdict(list)
for p,o in zip(mine,out):
    L=[l for l in o.split("\n")[1::2]]; F=[os.path.basename(l).rsplit(":",1)[0] for l in L]
    line=next((int(l.split(":")[-2]) for l in L if os.path.basename(l).startswith("fv_diff.rs:") and top<=int(l.split(":")[-2])<=end+2),None)
    where="outside" if line is None else "before the loop" if line<loop else "LOOP" if line<=end else "after the loop"
    g[F[0]].append((where,src[line-1].strip()[:70] if line else ""))
r=run(B,"-runs=0","-print_coverage=1",C,env={**os.environ,"FV_FUZZ_ARTIFACT_DIR":"/nonexistent"}); un=collections.Counter(); f=0; head=""
for l in (r.stdout+r.stderr).split("\n"):
    if "COVERED_FUNC" in l:
        f="__libfuzzer_sys_run" in l; head=re.search(r"edges: \S+",l)[0] if f else head
    elif f and "UNCOVERED_PC" in l: un[os.path.basename(l.split()[1])]+=1
print(f"{len(mine)} places, {len(mine)-sum(un.values())} hit ({head})")
for k in sorted(g):   # one line for each place in the source: how many counters stand for it, where, and how many of these the inputs hit
    name=k if not k.startswith("fv_diff.rs:") else "fv_diff.rs ["+src[int(k.split(":")[1])-1].strip()[:70]+"]"
    ws=collections.Counter(w for w,_ in g[k])
    print(f"{name}: {', '.join(f'{n} {w}' for w,n in sorted(ws.items()))}; {len(g[k])-un[k]} hit")
print("IN THE LOOP: " + "; ".join(sorted(f"{len([1 for w,_ in v if w=='LOOP'])} {k if not k.startswith('fv_diff.rs:') else src[int(k.split(':')[1])-1].strip()[:70]}" for k,v in g.items() if any(w=='LOOP' for w,_ in v))))
