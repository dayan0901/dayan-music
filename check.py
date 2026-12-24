# Uses the app in Safari on a simulated iPhone, through Apple's safaridriver.
import threading,base64,json,os,subprocess,sys,time,urllib.request
os.makedirs('check',exist_ok=True); B='http://127.0.0.1:4444'; T0=time.time(); LOG=open('check/log.txt','w')
threading.Timer(960,lambda:os._exit(0)).start()
def log(*a):
    t='%5.1f '%(time.time()-T0)+' '.join(map(str,a)); print(t,flush=True); LOG.write(t+'\n'); LOG.flush()
def call(m,p,b=None,t=60):
    r=urllib.request.Request(B+p,json.dumps(b).encode() if b is not None else None,{'Content-Type':'application/json'},method=m)
    try: return json.load(urllib.request.urlopen(r,timeout=t))['value']
    except urllib.error.HTTPError as e: raise Exception(e.read().decode()[:400])
def ready():
    for _ in range(40):
        try: call('GET','/status',t=10); return log('driver ready')
        except Exception: time.sleep(3)
for n in range(6):
    ready()
    try: s=call('POST','/session',{'capabilities':{'alwaysMatch':{'browserName':'Safari','platformName':'iOS','safari:useSimulator':True,'safari:deviceType':'iPhone'}}},400); break
    except Exception as e:
        log('session',str(e)[:260])
        if 'already paired' in str(e):
            subprocess.run(['pkill','safaridriver']); time.sleep(2)
            try: subprocess.run(['xcrun','simctl','terminate','booted','com.apple.mobilesafari'],timeout=60)
            except Exception as x: log(x)
            subprocess.Popen(['safaridriver','-p','4444'])
        time.sleep(8)
I='/session/'+s['sessionId']; log(s['capabilities'])
def js(x,*a): return call('POST',I+'/execute/sync',{'script':x,'args':list(a)})
def shot(n):
    open(f'check/{n}.png','wb').write(base64.b64decode(call('GET',I+'/screenshot')))
def screen(n):
    try: shot(n)
    except Exception as e: log('no picture',n,str(e)[:80])
F=[0]
def act(*a): call('POST',I+'/actions',{'actions':[{'type':'pointer','id':f'f{F[0]}','parameters':{'pointerType':'touch'},'actions':list(a)}]})
def tap(x,y):
    x,y=int(x),int(y); go={'type':'pointerMove','duration':0,'x':x,'y':y}; P={'type':'pause','duration':60}
    for again in range(3):
        n=js('return __p.length'); F[0]+=1   # a new finger, as an old one presses where it was before
        act(go,{'type':'pointerDown','button':0},P,{'type':'pointerUp','button':0},P,P)
        for i in range(4):
            time.sleep(.5); e=js('return __p.slice(arguments[0])',n)
            if any(v.startswith('pointerup') for v in e): break
            act(P,go,P)   # the driver keeps the last step back until more follow
        log('tap',x,y,[v.split(' @')[0] for v in e])
        try: call('DELETE',I+'/actions')
        except Exception as x_: log('lift',str(x_)[:80])
        if any(v.startswith(f'pointerdown {x},{y} ') for v in e): return
def typ(t):
    call('POST',I+'/actions',{'actions':[{'type':'key','id':'k','actions':[a for c in t for a in({'type':'keyDown','value':c},{'type':'keyUp','value':c})]}]})
U='https://dayan0901.github.io/dayan-music/iphone/'
WATCH="""window.__p=[];for(const t of ["pointerdown","pointerup","pointercancel","touchstart","touchend","touchcancel","click"])addEventListener(t,e=>__p.push(t+" "+Math.round(e.clientX??e.changedTouches[0].clientX)+","+Math.round(e.clientY??e.changedTouches[0].clientY)+" @"+Math.round(performance.now())+" "+(e.target.tagName)),true);window.__f=0;(function g(){__f++;requestAnimationFrame(g)})();const lg=console.log;console.log=(...a)=>{__l.push("L "+a.join(" ").slice(0,200));lg(...a)};addEventListener("unhandledrejection",e=>__l.push("U "+e.reason));window.__l=[];const o=console.error;console.error=(...a)=>{__l.push(a.join(' ').slice(0,300));o(...a)};addEventListener('error',e=>__l.push('E '+(e.message||e.target?.src||'?')),true);addEventListener('message',e=>{try{const d=JSON.parse(e.data);if(d.event==='onStateChange'||d.event==='onError')__l.push(d.event+' '+d.info+' @'+Math.round(performance.now()))}catch(_){}});"""
STATE="const s=document.getElementById('dayan-stage').getBoundingClientRect();const v=window.YT&&YT.get&&YT.get('dayan-video');return JSON.stringify({size:[innerWidth,innerHeight],stage:[s.x,s.y,s.width,s.height].map(Math.round),state:v?.getPlayerState?.(),time:v?.getCurrentTime?.(),id:v?.getVideoData?.().video_id,title:v?.getVideoData?.().title,muted:v?.isMuted?.(),log:window.__l,area:dayanWeb.safeArea(),listen:dayanWeb.canListen(),media:navigator.mediaSession?.metadata?.title})"
def step(n,f):
    try: f()
    except Exception as e: log('FAILED',n,str(e)[:300])
def go():
    call('POST',I+'/url',{'url':U}); js(WATCH); time.sleep(3); shot('01-install')
    js("document.getElementById('dayan-here').click()"); time.sleep(20); shot('02-welcome'); log(js(STATE))
DB="""const done=arguments[arguments.length-1];(async()=>{const o={};for(const n of ['settings','user']){const d=await new Promise((r,x)=>{const q=indexedDB.open(n);q.onsuccess=()=>r(q.result);q.onerror=()=>x(q.error)});for(const st of d.objectStoreNames){o[n+'/'+st]=await new Promise((r,x)=>{const q=d.transaction(st).objectStore(st).getAllKeys();q.onsuccess=()=>r(q.result.slice(0,40));q.onerror=()=>x(q.error)})}d.close()}return JSON.stringify(o)})().then(done,e=>done('E '+e))"""
def see(n):
    f=js('return __f'); time.sleep(2); g=js('return __f'); log(n,'frames in 2s',g-f,js('return JSON.stringify([__p,__l.splice(0)])'))
    try: log(n,call('POST',I+'/execute/async',{'script':DB,'args':[]}))
    except Exception as e: log(n,'db',str(e)[:200])
def home():
    w=js('return innerWidth'); see('before'); tap(w-40,24); time.sleep(5); see('skip'); screen('03-home')
    if '"profile"' not in str(call('POST',I+'/execute/async',{'script':DB,'args':[]})): tap(w-40,24); time.sleep(4); see('again'); screen('03-home')
def search():
    w,h=js('return [innerWidth,innerHeight]'); tap(w*.375,h-35); time.sleep(2); tap(190,108); time.sleep(1.5); typ('tum hi ho'); time.sleep(2); screen('04-typing'); typ('\ue007'); time.sleep(5); shot('05-results'); log(js(STATE))
def play():
    for y in(514,370,440):
        tap(200,y); time.sleep(4); st=js(STATE); log(y,st)
        if json.loads(st).get('id'): break
    for i in range(6):
        time.sleep(2.5); log(js(STATE))
        if i in(0,5): screen(f'06-play{i}')
def next_():
    # Without a touch on the video itself: does the next song start?
    h=js('return document.getElementById("dayan-stage").getBoundingClientRect().bottom'); w=js('return innerWidth')
    tap(w-36,h-26)
    for i in range(5): time.sleep(2.5); log('next',js(STATE))
    screen('07-next')
def touch():
    r=js("const s=document.getElementById('dayan-stage').getBoundingClientRect();return [s.x+s.width/2,s.y+s.height/2]"); tap(*r)
    for i in range(5): time.sleep(2.5); log('touch',js(STATE))
    screen('08-touch'); next_()
def voice():
    log('mic',js('return typeof MediaRecorder+" "+MediaRecorder.isTypeSupported("audio/mp4")'))
def full():
    r=js("const s=document.getElementById('dayan-stage').getBoundingClientRect();return [s.right+40,s.y+20]"); tap(*r); time.sleep(4); screen('09-full'); shot('09-full-page'); log('full',js(STATE))
for n,f in (('go',go),('home',home),('search',search),('play',play),('next',next_),('touch',touch),('full',full),('voice',voice)): step(n,f)
try: call('DELETE',I)
except Exception as e: log(e)
