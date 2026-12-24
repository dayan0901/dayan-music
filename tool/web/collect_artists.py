import sys,os,pickle,time
from youtube_music import *
sys.stdout.reconfigure(line_buffering=True)
P='artists.pkl'
st=pickle.load(open(P,'rb')) if os.path.exists(P) else dict(find={},page={},album={})
names=[x.strip() for x in open('artists.txt').read().replace('\n',',').split(',') if x.strip()]
names=list(dict.fromkeys(names))
T=lambda n:''.join(r['text'] for r in (n or {}).get('runs',[]))
def thumb(o):
    t=next(walk(o,'musicThumbnailRenderer'),None)
    return t['thumbnail']['thumbnails'][-1]['url'] if t and t.get('thumbnail',{}).get('thumbnails') else ''
def find(q):
    d=post('search',{"query":q,"params":"EgWKAQIgAWoKEAkQChAFEAMQBA=="})
    for it in walk(d.get('contents'),'musicResponsiveListItemRenderer'):
        b=(it.get('navigationEndpoint') or {}).get('browseEndpoint',{}).get('browseId','')
        if b.startswith('UC'):
            return dict(id=b,name=T(it['flexColumns'][0]['musicResponsiveListItemFlexColumnRenderer']['text']),image=thumb(it))
    return {}
def page(b):
    d=post('browse',{"browseId":b}); out=dict(albums=[],related=[],image='')
    h=d.get('header') or {}; out['image']=thumb(h)
    for sh in walk(d.get('contents'),'musicCarouselShelfRenderer'):
        for it in walk(sh.get('contents'),'musicTwoRowItemRenderer'):
            r=(it.get('title') or {}).get('runs',[{}])[0]
            i=(r.get('navigationEndpoint') or it.get('navigationEndpoint') or {}).get('browseEndpoint',{}).get('browseId','')
            if i.startswith('MPRE'): out['albums'].append(dict(id=i,title=r['text'],sub=T(it.get('subtitle')),image=thumb(it)))
            elif i.startswith('UC'): out['related'].append(dict(id=i,name=r['text'],image=thumb(it)))
    return out
def album(b):
    d=post('browse',{"browseId":b}); out=[]
    for it in walk(d.get('contents'),'musicResponsiveListItemRenderer'):
        vid=(it.get('playlistItemData') or {}).get('videoId')
        cols=[T((c.get('musicResponsiveListItemFlexColumnRenderer') or {}).get('text')) for c in it.get('flexColumns',[])]
        fx=[T((c.get('musicResponsiveListItemFixedColumnRenderer') or {}).get('text')) for c in it.get('fixedColumns',[])]
        if vid and cols and cols[0]: out.append(dict(id=vid,title=cols[0],artist=cols[1] if len(cols)>1 else '',secs=secs(fx[0]) if fx else 0,explicit='EXPLICIT' in json.dumps(it.get('badges') or '')))
    return out
def run(kind,keys,fn):
    todo=[k for k in dict.fromkeys(keys) if not st[kind].get(k)]
    print(kind,len(todo)); n=0
    def safe(k):
        try: return fn(k)
        except Exception as e: return None
    with cf.ThreadPoolExecutor(5) as p:
        for k,r in zip(todo,p.map(safe,todo)):
            if r: st[kind][k]=r
            n+=1
            if n%50==0: pickle.dump(st,open(P,'wb')); print(kind,n)
    pickle.dump(st,open(P,'wb'))
if __name__=='__main__':
    run('find',names,find)
    run('page',[v['id'] for v in st['find'].values() if v],page)
    ids=[a['id'] for v in st['page'].values() for a in v['albums'][:5]]
    run('album',ids,album)
    print('DONE',len(st['album']))
