"""Small intent experiment. Original seed sentences only, no data download."""
import collections, re, numpy as np
from pathlib import Path
C = 'music queue info nextInfo up down mute pause resume skip previous other'.split()
def words(x):
    return re.findall(r'[^\W_]+',x.lower().replace("'",'').replace("’",''))

def bucket(s):
    h=2166136261
    for byte in s.encode(): h=((h^byte)*16777619)&0xffffffff
    return (h^(h>>16))&32767

def features(x):
    f=collections.Counter()
    last='^'
    for w in words(x):
        f[bucket('='+w)]+=2.0
        f[bucket(last+' '+w)]+=1.3
        last=w
        padded='^'+w+'$'
        for i in range(len(padded)-2):
            f[bucket(padded[i:i+3])]+=0.55
    return f

def examples():
    for line in Path('prototypes.txt').read_text().splitlines():
        c,*xs=line.split('|')
        for x in xs: yield x,C.index(c)
        
if __name__=='__main__':
    data=list(examples())
    x=np.zeros((len(data),32768),np.float32)
    y=np.eye(len(C),dtype=np.float32)[[i for _,i in data]]
    for r,(s,_) in enumerate(data):
        for i,n in features(s).items(): x[r,i]=n
    x/=np.linalg.norm(x,axis=1,keepdims=True)
    gram=x@x.T
    a=np.zeros_like(y)
    for it in range(300):
        scores=gram@a
        z=np.exp(scores-scores.max(axis=1,keepdims=True))
        a+=.35*(y-z/z.sum(axis=1,keepdims=True)-.002*a)
    w=x.T@a
    q=np.round(w*10).clip(-127,127).astype(np.int8)
    print('examples',len(data),'weights',q.nbytes,'saturated',np.sum(np.abs(w)>12.7))
    Path('hints.bin').write_bytes(q.tobytes())
