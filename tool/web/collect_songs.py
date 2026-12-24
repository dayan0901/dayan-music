import sys,os,pickle,re
from youtube_music import *
sys.stdout.reconfigure(line_buffering=True)
P='songs.pkl'
st=pickle.load(open(P,'rb')) if os.path.exists(P) else dict(search={},radio={},pl={})
names=[x.strip() for x in open('artists.txt').read().replace('\n',',').split(',') if x.strip()]
names=list(dict.fromkeys(names))
extra=[f'{l} {m}' for l in('Hindi','Urdu','Punjabi','English','Pakistani','Bollywood','Tamil','Arabic','Spanish','K-pop') for m in('hits 2026','new songs 2026','romantic songs','sad songs','party songs','workout songs','lofi','90s hits','old songs','wedding songs')]
extra+=['naat','hamd','qawwali','ghazal','OST Pakistani drama','rain songs','road trip songs','sleep music','study music','focus piano','happy birthday song','Christmas songs','Eid songs','cricket anthem','motivational songs','chill songs','throwback 2000s','throwback 2010s','TikTok viral songs 2026','rock classics','jazz classics','acoustic covers','summer hits','gym motivation','deep house','phonk','trap','drill','R&B classics','disco classics','reggae classics','country hits 2026','indie hits 2026','latin hits 2026','afrobeats 2026','anime openings','movie soundtracks','kids songs','piano covers','instrumental hindi']
extra+=['romantic songs', 'party dance songs', 'sad songs', 'energetic workout songs', 'chill songs', 'soft lofi songs', 'old hit songs'] #moods
seedsof=names+extra
def radio(v):
    out=[]
    for p in walk(post('next',{"videoId":v,"playlistId":"RDAMVM"+v,"isAudioOnly":True}).get('contents'),'playlistPanelVideoRenderer'):
        t=lambda n:''.join(r['text'] for r in (n or {}).get('runs',[]))
        if p.get('videoId') and t(p.get('title')): out.append(dict(id=p['videoId'],title=t(p['title']),artist=t(p.get('longBylineText')).split(' • ')[0].strip(),secs=secs(t(p.get('lengthText'))),explicit='EXPLICIT' in json.dumps(p.get('badges') or '')))
    return out
def pl(i):
    d=post('browse',{"browseId":'VL'+i}); out=[]
    for it in walk(d.get('contents'),'musicResponsiveListItemRenderer'):
        vid=(it.get('playlistItemData') or {}).get('videoId')
        cols=[''.join(r['text'] for r in ((c.get('musicResponsiveListItemFlexColumnRenderer') or {}).get('text') or {}).get('runs',[])) for c in it.get('flexColumns',[])]
        fx=[''.join(r['text'] for r in ((c.get('musicResponsiveListItemFixedColumnRenderer') or {}).get('text') or {}).get('runs',[])) for c in it.get('fixedColumns',[])]
        if vid and len(cols)>1 and cols[0]: out.append(dict(id=vid,title=cols[0],artist=cols[1],secs=secs(fx[0]) if fx else 0,explicit='EXPLICIT' in json.dumps(it.get('badges') or '')))
    return out
import glob
pls=[]
for f in glob.glob('../../lib/database/[ap]l*.dart'): pls+=re.findall(r"'ytid': '([^']+)'",open(f).read())
def run(kind,keys,fn):
    todo=[k for k in keys if not st[kind].get(k)]
    print(kind,len(todo),'of',len(keys)); n=0
    with cf.ThreadPoolExecutor(4) as p:
        for k,r in zip(todo,p.map(fn,todo)):
            st[kind][k]=r; n+=1
            if n%40==0: pickle.dump(st,open(P,'wb')); print(kind,n,len({s['id'] for d in st.values() for l in d.values() for s in l}))
    pickle.dump(st,open(P,'wb'))
run('pl',pls,pl); run('search',names+extra,songs)
seeds=[]
for q in names+extra:
    for s in (st['search'].get(q) or [])[:2]:
        if s['id'] not in seeds: seeds.append(s['id'])
run('radio',seeds,radio)
print('DONE',len({s['id'] for d in st.values() for l in d.values() for s in l}),sum(not v for v in st['pl'].values()),'empty playlists')
