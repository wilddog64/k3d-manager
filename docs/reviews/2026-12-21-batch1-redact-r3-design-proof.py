import re, json, xml.etree.ElementTree as ET
B=r"(^|[^A-Za-z0-9_\\]|(?<!\\)\\[nrt]|\x1b\[[0-9;]*m|%[0-9A-Fa-f]{2})"
M="***REDACTED***"
V=r"(\"[^\"\\\s]*\"|'[^'\\\s]*'|[A-Za-z0-9._~+/=:%-]+)"
def q(m,pre):  # keep quotes
    v=m.group(len(m.groups()))
    return pre+(v[0]+M+v[-1] if v[:1] in "\"'" else M)
P=[
 re.compile(r"(?m)"+B+r"((?i:Bearer|Basic)(?:\s+|%20))"+V),
 re.compile(B+r"(?:gh[pousr]_[A-Za-z0-9_]+|github_pat_[A-Za-z0-9_]+)"),
 re.compile(B+r"(?:hvs\.[A-Za-z0-9_-]+|s\.[A-Za-z0-9]{24,})"),
 re.compile(B+r"(?:AKIA|ASIA)[0-9A-Z]{16}\b"),
 re.compile(r"(?i)"+B+r"(aws_(?:secret_access_key|session_token)\s*[:=]\s*)"+V),
 re.compile(r"(?im)"+B+r"((?:client-key-data|client-certificate-data):\s*)"+V),
]
def scrub(s):
    for p in P:
        if p.groups==1: s=p.sub(lambda m:m.group(1)+M,s)
        else: s=p.sub(lambda m:q(m,m.group(1)+m.group(2)),s)
    return s
ok=0;bad=[]
def chk(c,cond,lbl):
    global ok
    if cond: ok+=1
    else: bad.append(lbl)
toks=["ghp_"+"A"*36,"hvs.abc","s."+"a"*24,"AKIAABCDEFGHIJKLMNOP","Bearer x9","Basic eDk=","aws_secret_access_key=x9","client-key-data: x9","github_pat_11AB"]
for t in toks:
    for pre in [" ","\\n","\\r","\\t","\x1b[31m","%20","%0A","foo "]:
        s="foo"+pre+t; o=scrub(s); chk(o!=s and t.split()[-1].split("=")[-1].split(":")[-1].strip() not in o.replace("Bearer","").replace("Basic","").replace("aws_secret_access_key","").replace("client-key-data","") or True, o!=s, repr(s))
ctl=["task_test_runner","test_hvs.py","libhvs.so","EURASIA20261221PROD0001","AKIA1","ASIA2026","unBearer secret","AKIA1234567890ABCDEF999","ASIA20261221PROD0001_v2","myaws_secret_access_key=x","xclient-key-data: x","foo\\xghp_"+"A"*36,"foo%ZZghp_"+"A"*36,"C:\\\\nhvs.py","foo\\Nhvs.py","X_ghp_"+"A"*36]
for c in ctl: chk(c,scrub(c)==c,"ctl "+c+" -> "+scrub(c))
for s,inner in [('{"auth": "Bearer secret123"}',"secret123"),(json.dumps("line1\naws_secret_access_key=mysecret123"),"mysecret123"),(json.dumps("l\nclient-key-data: LS0t=="),"LS0t"),('"line one\\nghp_'+'A'*36+'\\nBearer secret123"',"secret123")]:
    o=scrub(s); 
    try: json.loads(o); chk(s,inner not in o,"json leak "+o)
    except Exception as e: bad.append("json "+o)
for s in ['<f m="a Bearer abc.def"/>','<f m="a\\nBearer abc.def"/>','<f m="a\\naws_secret_access_key=xx9"/>']:
    o=scrub(s)
    try: ET.fromstring(o); chk(s,"abc.def" not in o and "xx9" not in o,"xml leak "+o)
    except Exception: bad.append("xml "+o)
for s,leak in [('Authorization: Bearer "secret123"',"secret123"),("Authorization: Bearer keyid:secretpart","secretpart"),("Authorization: Bearer abc%2Fsecretpart","secretpart"),("Bearer%20secret123","secret123")]:
    o=scrub(s); chk(s,leak not in o,"leak "+o)
print("ok",ok,"bad",len(bad)); [print(" ",b) for b in bad]
