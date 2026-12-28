# Scores finished text by meaning (capitals, commas and digits against words don't count, but 6.30 is not 6:30).
# Usage: score.py cases.tsv results.json [--style casual is not scored]
import json,sys,importlib.util,re,pathlib,io,contextlib
src=(pathlib.Path(__file__).parent.parent/'cleanup/score.py').read_text().split("rows={")[0]; ns={}; exec(src.replace('import json, re, sys','import re'),ns)
def flat(t): return ' '.join(x for x in ns['toks'](t) if x!='\n')
# 6.30 is not 6:30.
def times(t): return set(re.findall(r'\d+:\d\d',t))
cases=[l.split('\t') for l in open(sys.argv[1]).read().splitlines()]; rows=json.load(open(sys.argv[2])); good=0; ms=[]
for (said,*want),r in zip(cases,rows):
    f=r['final']; hit=any(flat(f)==flat(w) and ('?' in w)==('?' in f) and times(w)<=times(f) for w in want); good+=hit; ms.append(r['total_ms'])
    if not hit: print('MISS want ',want[0],'\n     heard',r['heard'],'\n     got  ',repr(f),r['refused'] or '')
ms.sort(); print(f"{good}/{len(cases)} right, median {ms[len(ms)//2]:.0f} ms, slowest {ms[-1]:.0f} ms")
