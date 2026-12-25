"""Research only. See PROTOCOL.md and REPORT.md before running."""
import sys, os, subprocess, struct, time, hashlib, zipfile, zlib, io, wave
import numpy as np
from fixtures import make,tunes,facts,prompts

tmp = os.environ['TMPDIR']
def path(name): return os.path.join(tmp,name)

class Engine:
    def __init__(self, encoder=None):
        self.encoder = encoder
        self.proc = subprocess.Popen([path('bench')],stdin=subprocess.PIPE,stdout=subprocess.PIPE)
        self.count = 0
    def run(self,x,i=-1):
        extra = 0
        if self.encoder:
            start = time.perf_counter()
            x = self.encoder(x)
            extra = (time.perf_counter()-start)*1000
        p = self.proc
        p.stdin.write(struct.pack('<4i',len(x),i,int(bool(self.encoder)),0))
        p.stdin.write(x.astype('<f4').tobytes())
        p.stdin.flush()
        dt,valid,pick,*pairs = p.stdout.readline().decode().split()
        if i>=0: self.count += int(valid)
        ranks = [(int(a),float(b)) for a,b in (pair.split('=') for pair in pairs)]
        return ranks, int(pick) if pick!='-' else None, extra+int(dt)*1e-6
    def close(self):
        self.proc.stdin.close()
        assert self.proc.wait() == 0

def report(label,results,n,show=False):
    first=three=accept=wrong=fp=empty=hint=hint3=loo=0
    times=[]
    for i,(r,pick,dt) in enumerate(results):
        times.append(dt)
        ids=[j for j,s in r]
        if i<n:
            first += (ids[:1]==[i])
            three += i in ids[:3]
            accept += i==pick
            wrong += pick!=None and i!=pick
            empty += not ids
            subset=[j for j in ids if j%2==i%2]
            hint += subset[:1]==[i]
            hint3 += i in subset[:3]
            alt=[s for j,s in r if j!=i]
            loo += len(alt)>1 and alt[0]<.75 and alt[0]<.65*alt[1]
        else:
            fp += pick!=None
        if show: print('probe',i,ids[:3], [round(s,3) for j,s in r[:2]],pick)
    print(label,'N',n,len(results)-n,'top1/3',first,three,'auto+/wrong/absent',accept,wrong,fp,
          'empty+',empty,'paired false',loo,'hint1/3',hint,hint3,
          'ms p50/95',np.round(np.percentile(times,[50,95]),3),flush=True)

def synth(seed,encoder=None):
    bank=list(tunes(seed))
    e=Engine(encoder)
    for i,t in enumerate(bank[:128]): e.run(make(seed,i,t,'ref'),i)
    print('enrolled',e.count,flush=True)
    for mode in (['hum'] if encoder else ['hum','whistle','bad','fragment','tap']):
        res=[]
        for i,t in enumerate(bank): res.append(e.run(make(seed,i,t,mode)))
        report(mode,res,128)
        if seed==99:
            for a,b in [(.5,.55),(.8,.6),(1,.65),(1.2,.7),(1.5,.75)]:
                picks=[(i,r[0][0]) for i,(r,p,d) in enumerate(res) if len(r)>1 and r[0][1]<a and r[0][1]<r[1][1]*b]
                print(a,b,'correct',sum(i==j for i,j in picks),'wrong',sum(i!=j for i,j in picks))
    e.close()
    if not encoder: rhythm(seed,bank)

def rhythm(seed,bank):
    # Template timing supplied exactly. Queries use thresholded click onsets.
    db=np.log(np.array([d[:-1] for n,d in bank[:128]]))
    db-=db.mean(1,keepdims=True)
    res=[]
    for t in bank:
        x=make(seed,len(res),t,'tap')
        start=time.perf_counter()
        idx=np.flatnonzero(abs(x)>.05)
        onsets=idx[np.r_[True,np.diff(idx)>800]]
        assert len(onsets)==16
        v=np.log(np.diff(onsets))
        distances=np.mean(abs(db-(v-v.mean())),axis=1)
        res.append((sorted(enumerate(distances),key=lambda p:p[1]),None,(time.perf_counter()-start)*1000))
    report('timing only',res,128)

if __name__=='__main__' and sys.argv[1]=='dev': synth(99)

def tiny():
    """CREPE tiny, weights only. Reimplement published forward pass, no remote code."""
    import torch
    import torch.nn.functional as F
    torch.set_num_threads(1)
    torch.set_num_interop_threads(1)
    raw = open(path('tiny.pth'),'rb').read()
    assert hashlib.sha1(b'blob '+str(len(raw)).encode()+b'\0'+raw).hexdigest()=='18d881163b9f7ddf8daf0709c75cf204f5570da5'
    m = torch.load(io.BytesIO(raw), map_location='cpu',weights_only=True)
    @torch.inference_mode()
    def infer(x):
        frames = torch.from_numpy(x).unfold(0,1024,320)
        frames = (frames-frames.mean(1,keepdim=True))/frames.std(1,keepdim=True).clamp(min=1e-6)
        outputs=[]
        for a in frames.split(64):
            a=a[:,None,:,None]
            for k in range(1,7):
                name='conv'+str(k)
                a=F.pad(a,(0,0,254,254) if k==1 else (0,0,31,32))
                a=F.conv2d(a,m[name+'.weight'],m[name+'.bias'],stride=(4 if k==1 else 1,1))
                bn=name+'_BN.'
                a=F.batch_norm(a.relu(),m[bn+'running_mean'],m[bn+'running_var'],m[bn+'weight'],m[bn+'bias'],eps=.001)
                a=F.max_pool2d(a,(2,1))
            a=a.permute(0,2,1,3).reshape(-1,256)
            p=F.linear(a,m['classifier.weight'],m['classifier.bias']).sigmoid()
            mx,idx=p.max(1)
            w=p*((torch.arange(360)-idx[:,None]).abs()<=4)
            cents=1997.3794084376191+20*(w@torch.arange(360,dtype=w.dtype))/w.sum(1).clamp(min=1e-6)
            outputs.append(torch.where(mx>=.35,69+12*np.log2(10/440)+cents/100,0).numpy())
        return np.concatenate(outputs)
    # Single-threaded CPU matrix products for the same strided convolutions.
    weights = {k:v.numpy() for k,v in m.items()}
    def fast(x, hop=5):
        a = np.lib.stride_tricks.sliding_window_view(x,1024)[::320*hop]
        a = ((a-a.mean(1,keepdims=True))/np.maximum(a.std(1,keepdims=True,ddof=1),1e-6))[:,:,None]
        for k in range(1,7):
            name = 'conv'+str(k)
            w = weights[name+'.weight']
            step = 4 if k==1 else 1
            a = np.pad(a,((0,0),(254,254) if k==1 else (31,32),(0,0)))
            a = np.lib.stride_tricks.sliding_window_view(a,w.shape[2],axis=1)[:,::step]
            size = a.shape[:2]
            a = np.ascontiguousarray(a).reshape(size[0]*size[1],-1) @ w.reshape(len(w),-1).T
            a = np.maximum(0,a+weights[name+'.bias'])
            bn = name+'_BN.'
            a = ((a-weights[bn+'running_mean'])*(weights[bn+'weight']/np.sqrt(weights[bn+'running_var']+.001))+weights[bn+'bias'])
            a = a.reshape(size[0],size[1],-1)
            a = np.maximum(a[:,::2],a[:,1::2])
        z=a.reshape(len(a),256)@weights['classifier.weight'].T+weights['classifier.bias']
        p=1/(1+np.exp(-np.clip(z,-80,80)))
        w=p*(np.abs(np.arange(360)-p.argmax(1)[:,None])<=4)
        cents=1997.3794084376191+20*(w@np.arange(360,dtype='f'))/np.maximum(w.sum(1),1e-6)
        return np.repeat(np.where(p.max(1)>=.35,69+12*np.log2(10/440)+cents/100,0).astype('<f4'),hop)[:750]
    return fast, infer

def real_samples():
    # HTTP ranges only. No local audio file, no API key or user data.
    import urllib.request
    archive = zipfile.ZipFile(path('index'))
    rows={}
    for info in sorted(archive.infolist(),key=lambda i:i.filename):
        name=info.filename.split('/')[-1]
        fields=name[:-4].split('_')
        if not name.endswith('.wav') or len(fields)!=4 or fields[2]!='0001': continue
        who,song,_,_=fields
        rows.setdefault(song,{}).setdefault(who,info)
    songs=sorted((id for id,v in rows.items() if len(v)>1),key=lambda id:hashlib.sha256(('h1'+id).encode()).digest())[:24]
    assert len(songs)==24
    total=0
    lengths=[]
    for take in [0,1]:
        for i,song in enumerate(songs[:16 if take==0 else 24]):
            info=list(rows[song].values())[take]
            offset=0x36b38cdd7+info.header_offset
            assert info.compress_type==8
            url='https://huggingface.co/datasets/dadinghh2/HumTrans/resolve/c3c8504280cbdef0f00bb8119f16f034bea2bd9f/all_wav.zip'
            end=offset+448*1024-1
            r=urllib.request.Request(url,headers={'Range':f'bytes={offset}-{end}'})
            for attempt in range(3):
                try:
                    with urllib.request.urlopen(r,timeout=15) as stream:
                        assert stream.status==206 and stream.headers['Content-Range'].startswith(f'bytes {offset}-{end}/')
                        data=stream.read(448*1024)
                    break
                except (TimeoutError,urllib.error.URLError):
                    if attempt==2: raise
            assert data[:4]==b'PK\x03\x04'
            a,b=struct.unpack_from('<HH',data,26)
            assert data[30:30+a].decode()==info.filename
            pcm=zlib.decompressobj(-15).decompress(data[30+a+b:],1800000)
            total+=len(data)
            with wave.open(io.BytesIO(pcm)) as f:
                assert (f.getsampwidth(),f.getnchannels(),f.getframerate())==(2,1,44100)
                buf=f.readframes(44100*8)
                y=np.frombuffer(buf,count=len(buf)//2,dtype='<i2').astype('f')/32768
                del buf
            # 47-tap Hann-windowed sinc before linear rate conversion.
            t=np.arange(-23,24)
            h=np.sinc(t*14000/44100)*np.hanning(47)
            x=np.interp(np.arange(0,len(y)-1,44100/16000),np.arange(len(y)),np.convolve(y,h/h.sum(),'same')).astype('<f4')
            lengths.append(len(x)/16000)
            del data,pcm,y
            yield take,i,x
            del x
    print('bytes',total,'clip seconds min/median/max',np.percentile(lengths,[0,50,100]))

def real():
    f,_=tiny()
    engines=[Engine(),Engine(f)]
    results=[[],[]]
    for take,i,x in real_samples():
        for j,e in enumerate(engines):
            r=e.run(x,i if not take else -1)
            if take: results[j].append(r)
        del x
    for name,e,row in zip(['native','tiny'],engines,results):
        print('enrolled',e.count)
        report(name,row,16,True)
        e.close()

# Deliberately small, hand-authored concept dictionary. This is a feasibility
# ceiling on known vocabulary, not a held-out language generalization test.
ALIASES = {
 'wistful':'sad trist melancholy vemodig',
 'calm':'quiet rolig stille',
 'warm':'varm',
 'bright':'happy glad sunny lys',
 'playful':'fun sjov legende',
 'dark':'moody mørk dyster',
 'intense':'powerful hård',
 'gentle':'soft mellow blød',
 'lively':'upbeat energetic livlig',
 'fast':'quick hurtig',
 'slow':'langsom',
 'vocals':'vocal singing singer sang vokal',
 'piano':'klaver',
 'brass':'horns blæsere',
 'acoustic':'akustisk',
 'drums':'trommer',
 'electronic':'elektronisk',
 'dance':'danse',
 'english':'engelsk',
 'french':'fransk',
 'danish':'dansk'}
def words():
    import re
    mapping={w:k for k,v in ALIASES.items() for w in v.split()}
    db=[set(s.split()) for s in facts]
    for lang in (1,2):
        for expand in [False,True]:
            ranks=[]
            ties=empty=0
            latency=[]
            for row in prompts:
                start=time.perf_counter()
                q=row[lang].lower()
                if expand:
                    q=re.sub('without (words|singing)|no sing(er|ing)|uden (sang|vokal|ord)','instrumental',q)
                terms=set(re.findall(r'\w+',q))
                if expand: terms={mapping.get(w,w) for w in terms}
                scores=[len(terms&d) for d in db]
                ranking=sorted(range(len(db)),key=lambda i:-scores[i])
                latency.append((time.perf_counter()-start)*1000)
                ranks.append(ranking.index(row[0])+1)
                ties+=scores.count(max(scores))>1
                empty+=max(scores)==0
            print('text',lang,expand,'ranks',ranks,'top1/3',ranks.count(1),sum(i<=3 for i in ranks),'ties',ties,'no overlap',empty,'ms',np.percentile(latency,[50,95]))
if __name__=='__main__':
    if sys.argv[1]=='real': real()
    if sys.argv[1]=='test': synth(8753)
    if sys.argv[1]=='neural': synth(8753,tiny()[0])
    if sys.argv[1]=='text': words()
