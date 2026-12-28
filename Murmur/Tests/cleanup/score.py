# Scores cleanup results. Usage: score.py cases.tsv results.json [-v]
import json, re, sys
SMALL="zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split()
TENS=dict(zip("twenty thirty forty fifty sixty seventy eighty ninety".split(),range(20,100,10)))
ORD=dict(zip("first second third fourth fifth sixth seventh eighth ninth tenth".split(),range(1,11)))
def toks(s):
    s=re.sub(r'\n+','\n',s)
    s=s.lower().replace('’',"'").replace('p.m.','pm').replace('a.m.','am'); s=re.sub(r'(?<=\d),(?=\d{3})','',s); s=re.sub(r'\$([\d.]+)',r'\1 dollars',s)
    out=[]
    for w in re.findall(r"\[|\]|\n|[^\W_]+(?:'[^\W_]+)*",s):
        d=re.sub(r'^(\d+)(st|nd|rd|th)$',r'\1',w)
        if d in SMALL: d=str(SMALL.index(d))
        elif d in ORD: d=str(ORD[d])
        elif d in TENS: d=str(TENS[d])
        if out and re.fullmatch(r'[2-9]0',out[-1]) and re.fullmatch(r'[1-9]',d) and w in SMALL: out[-1]=str(int(out[-1])+int(d))
        else: out.append(d)
    return out
def ok(got,wants):
    g=' '.join(toks(got))+' '
    for w in wants:
        r=''.join('(?:' if t=='[' else ')?' if t==']' else re.escape(t)+' ' for t in toks(w.replace('\\n','\n')))
        if re.fullmatch(r,g) and ('?' in w)==('?' in got): return True
    return False
rows={r['input']:r for r in json.load(open(sys.argv[2]))}; v='-v' in sys.argv
kinds={}; good=asis=harm=0; ms=[]; used=0
for line in open(sys.argv[1]).read().splitlines():
    kind,inp,*wants=line.split('\t'); r=rows[inp]; f=r['final']; hit=ok(f,wants)
    k=kinds.setdefault(kind,[0,0]); k[0]+=hit; k[1]+=1; good+=hit; used+=r['usedModel']; ms.append(r['ms'])
    if not hit:
        # Wrong but close to what was said is safe; anything else is harm.
        same=toks(f)==toks(r['rules']) ; asis+=same; harm+=not same
    if v and (not hit or r.get('rejected') and '-r' in sys.argv): print(('ok   ' if hit else 'safe ' if same else 'WRONG'),f'[{kind}]',inp,'\n       ->',repr(f),('\n       model: '+repr(r['model'])+' rejected: '+str(r['rejected'])) if r.get('rejected') else '')
ms.sort(); n=len(ms)
print(f"{good}/{n} right | {asis} typed as spoken | {harm} WRONG edit | model used on {used} | median {ms[n//2]:.0f} ms, 90% {ms[int(n*.9)]:.0f}, worst {ms[-1]:.0f} ms")
print('  '+', '.join(f"{k} {a}/{b}" for k,(a,b) in kinds.items()))
