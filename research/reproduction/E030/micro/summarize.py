import csv, sys, collections
rows=list(csv.DictReader(open(sys.argv[1])))
for msg in ("kernel","floor"):
    byT=collections.defaultdict(dict)
    for r in rows:
        if r["msg"]!=msg: continue
        byT[int(r["T"])][r["arm"]]=(float(r["median_ms"]), float(r["paired_vs_gguf_pct"]), float(r["paired_lo"]), float(r["paired_hi"]), float(r["bytes"]), int(r["njobs"]))
    arms=list(byT[min(byT)].keys())
    print("==",msg)
    for T in sorted(byT):
        nj=byT[T][arms[0]][5]
        print("T=%d jobs=%d"%(T,nj))
        for a in arms:
            ms,p,lo,hi,b,_=byT[T][a]
            print("  %-20s %8.4f ms  %+6.1f%% [%+5.1f,%+5.1f]  %6.1f GB/s" % (a, ms, p, lo, hi, b/(ms*1e6)))
