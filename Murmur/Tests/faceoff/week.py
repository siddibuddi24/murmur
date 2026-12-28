# How the week went. Usage: week.py history.json [iphone-history.json]. Prints text only for marked ones.
import json,sys,time,collections
for name,f in zip(("Mac","iPhone"),sys.argv[1:]):
    try: h=json.load(open(f))
    except FileNotFoundError: print(name,"no history"); continue
    now=time.time()-978307200; w=[d for d in h if now-d["date"]<7*86400]; talk=[d for d in w if not d.get("edit")]; ms=sorted(d["milliseconds"] for d in talk)
    days=len({int((d["date"]+978307200-time.timezone)//86400) for d in w}); words=sum(len(d["text"].split()) for d in talk)
    print(f"{name}: {len(talk)} dictations, {words} words, {len(w)-len(talk)} voice edits, on {days} of 7 days"+(f". Typical {ms[len(ms)//2]} ms, slowest {ms[-1]} ms" if ms else ""))
    for app,n in collections.Counter(d["app"] or "keyboard" for d in talk).most_common(6): print(f"  {n:4} {app}")
    for d in h:
        if d.get("wrong") is not None: print("  WRONG said ",repr(d.get("spoken") or d["text"]),"\n        typed",repr(d["text"]),"\n        want ",repr(d["wrong"] or "?"), d.get("style") or "")
