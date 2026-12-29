# Summarises a LiveCheck "curve" recording: how long it lingers when dim, and any stalls.
import sys
d=[tuple(map(float,l.split())) for l in sys.stdin if len(l.split())==2 and l[0].isdigit()]
print("points",len(d),"range %.3f-%.3f"%(min(f for _,f in d),max(f for _,f in d)))
gaps=[(d[i+1][0]-d[i][0],d[i][0],d[i][1]) for i in range(len(d)-1)]
print("stalls over 60 ms:",[("%.0fms at %.1fs level %.2f"%(g*1000,t,f)) for g,t,f in gaps if g>.06])
lo=min(f for _,f in d); run=None
for t,f in d+[(d[-1][0],9)]:
    if f<lo*1.35:
        if run is None: run=t
    elif run is not None: print("near bottom (<%.2f) from %.2fs for %.2fs"%(lo*1.35,run,t-run)); run=None
def at(t):
    p=d[0]
    for q in d:
        if q[0]>t: break
        p=q
    return p[1]
t=0
while t<6: print("%.1f:%.3f"%(t,at(t)),end=" "); t+=.1
print()
