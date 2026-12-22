"""Check an additive redact.py against the old one (v1.52.0 batch 1 rev 5, 2026-12-22). Made-up values only.

Usage: python3 <this file> DIR   with DIR/old/redact.py (before) and DIR/add/redact.py (after).
"""
import importlib.util,sys,random,json,time,xml.etree.ElementTree as ET
S=sys.argv[1]
def L(n):
    s=importlib.util.spec_from_file_location('r_'+n,f'{S}/{n}/redact.py'); m=importlib.util.module_from_spec(s); s.loader.exec_module(m); return m.scrub_credentials
o,x=L('old'),L('add'); R=random.Random(11)
toks=['ghp_'+'A'*36,'github_pat_'+'B'*30,'hvs.'+'C'*24,'s.'+'D'*24,'sk_live_'+'E'*24,'rk_test_'+'F'*24,'whsec_'+'G'*24,'AKIA'+'H'*16,'eyJabc.eyJdef.sig']
named=['Bearer ','Basic ','aws_secret_access_key=','client-key-data: ','client-certificate-data: ']
pre=[r'\n',r'\r',r'\t','\x1b[31m','%20','%0A']
miss=[(p,t) for p in pre for t in toks if t in x('foo'+p+t) or p not in x('foo'+p+t)]+[(p,h,a) for p in pre for h in named for a,b in [('',''),('"','"'),("'","'"),('\\"','\\"')] if 'ZZ9' in x('foo'+p+h+a+'ab\\/ZZ9'+b)]
print('joined shapes missed:',miss)
ctl=["task_test_runner","work_test_dir","highs_lows","test_hvs.py","libhvs.so","test_whsec_redaction","EURASIA20261221PROD0001","unBearer secret","xeyJabc.eyJdef.sig","AKIA1234567890ABCDEF999","myaws_secret_access_key=x","xclient-key-data: x",r"foo\xghp_abc","foo%ZZghp_abc",r"C:\\nhvs.py",r"foo\Nhvs.py","X_ghp_"+"A"*36,"a"*64]
print('controls changed by new pass:',[c for c in ctl if x(c)!=o(c)],' changed at all:',[c for c in ctl if x(c)!=c])
neon=['{"msg": "aws_secret_access_key=wJalr\\/QSECRETQ"}','{"msg": "aws_secret_access_key=\\"\\/QSECRETQ\\""}','{"auth": "Basic dX\\/QSECRETQ=="}','{"msg": "path\\\\ghp_QSECRETQ12345678901234567890"}','C:\\secrets\\ghp_QSECRETQ1234567','sh -c \'curl -H "Authorization: Bearer \'\\\'\'QSECRETQ\'\\\'\'"\'','"Authorization: Bearer ""QSECRETQ"""','Bearer  QSECRETQ','Bearer\tQSECRETQ','Bearer abc<QSECRETQ',"aws_secret_access_key='a QSECRETQ'"]
print('neon leaks:',[t for t in neon if 'QSECRETQ' in x(t)])
ok=['{"msg": "line1\\naws_secret_access_key=", "next": "ok"}','["line1\\naws_secret_access_key=", "ok"]','{"k":"l\\nBearer "}','["l\\nBearer ","x"]','{"l\\nBearer ":"x"}']
okx=['<f>x\\nBasic </f>','<f>x\\naws_secret_access_key=</f>','<f>x%20Bearer </f>','<f>x\\nBearer <c>ok</c></f>','<a/><!-- x\\nBearer -->','<f><![CDATA[x\\nBearer ]]></f>','<f m="a\\naws_secret_access_key=" other="ok"/>','<f m="x\\nBearer "/>','<f>client-key-data: </f>']
def v(f,t):
    try: f(t); return True
    except Exception: return False
print('json broken:',[t for t in ok if v(json.loads,o(t)) and not v(json.loads,x(t))]); print('xml broken:',[(t,x(t)) for t in okx if v(ET.fromstring,o(t)) and not v(ET.fromstring,x(t))])
frag=toks+named+pre+['QSECRETQ']*6+list(' \\"\'<>/,:;=}]{[(!@#$&|%\n\t')+['\\\\','\\/','""',"'\\''",'password=','token: ','X_','abc','https://u:','@h']
new=n=0
for _ in range(150000):
    t=''.join(R.choice(frag) for _ in range(R.randint(2,9))); n+=1; a,b=o(t),x(t)
    if b.count('QSECRETQ')>a.count('QSECRETQ') or any(b.count(k)>a.count(k) for k in toks): new+=1; print(repr(t),repr(a),repr(b))
print(n,'random lines, newly shown:',new)
jb=xb=0;e=None
for _ in range(40000):
    c=''.join(R.choice(frag) for _ in range(R.randint(0,5)))+R.choice(['']+[p+h for p in pre for h in named]); t=json.dumps({'k':c,'n':['Bearer ','x']},separators=(',',':'))
    if v(json.loads,o(t)) and not v(json.loads,x(t)): jb+=1; e=e or (t,x(t))
print('json valid before, broken now',jb,'of 40000',e)
from xml.sax.saxutils import escape,quoteattr
xb=n=0;e=None
for _ in range(40000):
    c=''.join(R.choice(frag) for _ in range(R.randint(0,5))).replace('\x1b','')+R.choice(['']+[p+h for p in pre if p[0]!='\x1b' for h in named]); c=c.replace('\x1b[31m','')
    t=R.choice(['<a>%s</a>'%escape(c),'<a m=%s o="k"/>'%quoteattr(c),'<a>%s<b/></a>'%escape(c)])
    if v(ET.fromstring,o(t)):
        n+=1
        if not v(ET.fromstring,x(t)): xb+=1; e=e or (t,x(t))
print('xml valid before',n,', broken now',xb,e)
for u in ('\\n','%20Bearer "','\\\\\\"','\\nBearer '): 
    t=u*(300000//len(u)); s=time.time(); L('add').__globals__['_scrub_joined'](t); print(repr(u),round(time.time()-s,2),'s')
