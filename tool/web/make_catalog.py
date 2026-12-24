# Writes catalog.json from what build2.py and artists.py collected.
import pickle,json,re,sys,glob,collections
st=pickle.load(open('songs.pkl','rb')); ar=pickle.load(open('artists.pkl','rb'))
def b36(n):
    d='0123456789abcdefghijklmnopqrstuvwxyz'; s=''
    while True:
        n,r=divmod(n,36); s=d[r]+s
        if not n: return s
clean=lambda t:re.sub(r'\s+',' ',(t or '')).strip()
junk=re.compile(r'\b(karaoke|8d audio|nightcore|sped up|slowed|reverb|tribute to|made famous|ringtone|workout mix|originally performed)\b',re.I)
S={}; count=collections.Counter(); rank={}
def add(s,w=1):
    t=clean(s['title']); a=clean(s['artist'])
    if not re.fullmatch(r'[\w-]{11}',s['id']) or not t: return None
    if s['secs'] and not 40<=s['secs']<=1500: return None
    if junk.search(t): return None
    if s['id'] not in S: S[s['id']]=dict(t=t,a=a,s=s['secs'],e=s['explicit'])
    o=S[s['id']]
    if not o['a'] and a: o['a']=a
    o['s']=o['s'] or s['secs']; o['e']=o['e'] or s['explicit']
    count[s['id']]+=w
    return s['id']
db={}
for f in glob.glob('../../lib/database/[ap]l*.dart'):
    for m in re.finditer(r"'ytid': '([^']+)',\s*'title': ([\"'])(.+?)\2,",open(f).read()): db[m[1]]=(m[3],'albums' in f)
names=list(ar['find']); lists=[]
for i,v in st['pl'].items():
    ids=[x for x in (add(s,2) for s in v) if x]
    if ids: lists.append([i,'p',db.get(i,('',0))[0],'','',-1,ids])
for q,v in st['search'].items():
    ids=[]
    for n,s in enumerate(v or []):
        x=add(s,3 if n<5 else 2 if n<10 else 1)
        if x: ids.append(x)
    if ids and q not in ar['find'] and len(ids)>4:
        lists.append(['mix-'+re.sub(r'\W+','-',q.lower()).strip('-'),'q',q[0].upper()+q[1:],'','',-1,ids])
rel={}
for k,v in st['radio'].items():
    ids=[x for x in (add(s) for s in v or []) if x and x!=k]
    if ids and k in S: rel[k]=ids[:40]
A=[];pos={}
def artist(i,n,img):
    if i in pos or not n: return
    pos[i]=len(A); A.append([i,clean(n),re.sub(r'=w\d+-h\d+.*','=w544-h544-l90-rj',img or ''),[]])
for q,f in ar['find'].items():
    if f: artist(f['id'],f['name'],f['image'] or ar['page'].get(f['id'],{}).get('image'))
main=len(A)
for i,p in ar['page'].items():
    for al in p['albums']:
        v=ar['album'].get(al['id'])
        if not v: continue
        ids=[]
        for s in v:
            if not s['artist']: s['artist']=A[pos[i]][1]
            x=add(s,0)
            if x: ids.append(x)
        if ids: lists.append([al['id'],'a',clean(al['title']),al['image'],(re.search(r'\d{4}',al['sub']) or [''])[0],pos[i],ids])
    if i in pos: A[pos[i]][3]=[pos[r['id']] for r in p['related'] if r['id'] in pos and pos[r['id']]<main][:15]
seen=set(); lists=[l for l in lists if l[0] not in seen and not seen.add(l[0])]
order=sorted(S,key=lambda i:-count[i]); ix={i:n for n,i in enumerate(order)}
AN={}
for i in order: AN.setdefault(S[i]['a'],len(AN))
fame=lambda c:0 if c<1 else min(9,1+int(c**0.62))
rows=['\t'.join([i,S[i]['t'],b36(AN[S[i]['a']]),b36(S[i]['s']),str(fame(count[i]))+('e' if S[i]['e'] else '')]) for i in order]
J=lambda ids:' '.join(b36(ix[i]) for i in ids)
out=dict(names=list(AN),songs='\n'.join(rows),artists=[[a,b,c,' '.join(b36(x) for x in d)] for a,b,c,d in A],lists=[l[:6]+[J(l[6])] for l in lists],related={b36(ix[k]):J(v) for k,v in rel.items()})
t=json.dumps(out,ensure_ascii=False,separators=(',',':'))
open(sys.argv[1],'w').write(t)
import gzip; print(len(order),'songs',len(A),'artists',len(lists),'lists',len(rel),'related',round(len(t)/1e6,2),'MB',round(len(gzip.compress(t.encode()))/1e6,2),'MB packed'); print(collections.Counter(fame(count[i]) for i in order))
