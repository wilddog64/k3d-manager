"""Compare a new redact.py with an old one: no secret hidden before may be shown now (batch 1, 2026-12-22).

Usage: python3 <this file> DIR NAME   with DIR/old/redact.py and DIR/NAME/redact.py. Made-up values only.
"""
import importlib.util,sys,random,json,itertools,time
S=sys.argv[1]
def L(n):
    s=importlib.util.spec_from_file_location('r_'+n,f'{S}/{n}/redact.py'); m=importlib.util.module_from_spec(s); s.loader.exec_module(m); return m.scrub_credentials
o,x=L('old'),L(sys.argv[2]); R=random.Random(7)
heads=['Bearer ','Basic ','bearer  ','aws_secret_access_key=','aws_session_token: ','client-key-data: ','client-certificate-data: ','password=','token: ','api_key=']
al='abzAZ09._~+/=:%-,!@#$^&*()|;?[]{}`'
wrap=[('',''),('"','"'),("'","'"),('\\"','\\"'),("\\'","\\'"),('<','>'),('[',']'),('{','}'),('(',')'),('"',''),("'",''),('`','`')]
pre=['','x ','{"m":"','<a b="','\n']; post=['',' tail','"}','"/>',',next=1','\\nnext']
bad={};n=0;am=0
for _ in range(120000):
    h=R.choice(heads); a,b=R.choice(wrap); p=R.choice(pre); q=R.choice(post)
    v=''.join(R.choice(al) for _ in range(R.randint(0,6)))+'QSECRETQ'
    amb=bool(a) and a[-1] in '"\'' and (v[0] in ',:}]>' or v[:2]=='/>')
    v=v+''.join(R.choice(al) for _ in range(R.randint(0,4)))
    t=p+h+a+v+b+q; n+=1
    if amb: am+=1; continue
    if 'QSECRETQ' not in o(t) and 'QSECRETQ' in x(t): bad.setdefault((h,a,p),[]).append((t,x(t)))
print(sys.argv[2],n,'cases, of them left out as ambiguous',am,'; hidden before, shown now:',sum(map(len,bad.values())))
for k in list(bad)[:12]: print('  ',repr(k),bad[k][0])
# json stays valid
br=0;ex=None
for _ in range(40000):
    v=''.join(R.choice(al) for _ in range(R.randint(1,10))); a,b=R.choice([('',''),('"','"'),("'","'")]); t=json.dumps({'k':'l\n'+R.choice([h for h in heads[:7] if 'token' not in h])+a+v+b+R.choice(['',' z']),'n':['Bearer ','x','Basic ']},separators=R.choice([(',',':'),(', ',': ')]))
    try: json.loads(x(t))
    except Exception: br+=1; ex=ex or (t,x(t))
print('  json broken',br,'of 40000',ex)
for unit in ('Bearer "','aws_secret_access_key=\\"','\\\\\\"','%20Bearer%20'):
    t=unit*(300000//len(unit)); s=time.time(); x(t); print('  1 long line',repr(unit),round(time.time()-s,2),'s')
