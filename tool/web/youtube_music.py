import json,urllib.request,concurrent.futures as cf,re,time
C={"client":{"clientName":"WEB_REMIX","clientVersion":"1.20260707.12.00","hl":"en"}}
UA='Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15'
def post(action,body):
    for n in range(3):
        try:
            r=urllib.request.Request('https://www.youtube.com/youtubei/v1/%s?prettyPrint=false'%action,json.dumps({"context":C,**body}).encode(),{'Content-Type':'application/json','User-Agent':UA,'Origin':'https://www.youtube.com'})
            return json.load(urllib.request.urlopen(r,timeout=20))
        except Exception as e:
            time.sleep(1+n)
    return {}
def walk(n,key):
    if isinstance(n,list):
        for x in n: yield from walk(x,key)
    elif isinstance(n,dict):
        if key in n: yield n[key]
        else:
            for x in n.values(): yield from walk(x,key)
def secs(t):
    if not re.fullmatch(r'\d+(:\d\d)+',t or ''): return 0
    s=0
    for p in t.split(':'): s=s*60+int(p)
    return s
def songs(q):
    out=[]
    for it in walk(post('search',{"query":q,"params":"EgWKAQIIAWoKEAkQBRAKEAMQBA=="}).get('contents'),'musicResponsiveListItemRenderer'):
        vid=(it.get('playlistItemData') or {}).get('videoId')
        cols=[[r['text'] for r in ((c.get('musicResponsiveListItemFlexColumnRenderer') or {}).get('text') or {}).get('runs',[])] for c in it.get('flexColumns',[])]
        if not vid or len(cols)<2: continue
        line=''.join(cols[1]).split(' • ')
        out.append(dict(id=vid,title=''.join(cols[0]),artist=line[0],secs=secs(line[-1]),explicit='EXPLICIT' in json.dumps(it.get('badges') or '')))
    return out
def embeddable(vid):
    for n in range(3):
        try:
            r=urllib.request.Request('https://www.youtube.com/oembed?format=json&url=https://www.youtube.com/watch?v='+vid,headers={'User-Agent':UA})
            json.load(urllib.request.urlopen(r,timeout=15)); return True
        except urllib.error.HTTPError as e:
            if e.code in(401,403,404,400): return e.code
            time.sleep(1+n)
        except Exception: time.sleep(1)
    return None
