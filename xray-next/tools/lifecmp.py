# lifecmp.py <life.txt> <race.log> <known-races.txt>: per case, new and race vs the original.
import sys,ast,re
txt,race,known=sys.argv[1:4]
sec='';res={}
for l in open(txt,errors='replace'):
    if l.startswith('## '):sec=l[3:].strip();continue
    m=re.match(r'(old|new|race) (\d+) ok ?(\{.*\})?\s*$',l)
    if m:res.setdefault(sec,{})[m[1]]=set(ast.literal_eval(m[3]).keys()) if m[3] else set()
    m=re.match(r'(old|new|race) (alive|DEAD)',l)
    if m and m[2]=='DEAD':print(f'FAIL life {m[1]} core died')
bad=0
for s,r in res.items():
    if 'old' not in r:continue
    for v in ('new','race'):
        extra=sorted(r.get(v,set())-r['old'])
        if extra:bad=1;print(f'FAIL life [{s}] {v} fails where the original does not: {extra}')
    same=sorted(r.get('new',set())&r['old'])
    if same:print(f'INFO life [{s}] fails in the original too: {len(same)} cases ({same[0][0]}...)')
if not res:print('FAIL life no results');bad=1
if not bad:print('PASS life no case worse than the original')
K=[l.strip() for l in open(known) if l.strip() and not l.startswith('#')]
log=open(race,errors='replace').read()
reps=log.split('WARNING: DATA RACE')[1:]
new=0
for r in reps:
    fr=re.findall(r'xray-core/(\S+)\(',r)
    tops=[f for i,f in enumerate(fr) if i==0 or 'Previous' in r]
    first=fr[0] if fr else '?'
    prev=re.search(r'Previous [a-z]+ at[^\n]*\n\s+\S*xray-core/(\S+)\(',r)
    pair={first,prev[1] if prev else '?'}
    if all(any(p.endswith(k) or k in p for k in K) for p in pair):print(f'INFO life known race (official code): {" / ".join(sorted(pair))}')
    else:new=1;print(f'FAIL life race: {" / ".join(sorted(pair))}')
if 'panic:' in log or 'fatal error' in log:print('FAIL life panic in the race build');new=1
if not new:print(f'PASS life race build: {len(reps)} reports, none new')
