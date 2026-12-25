# What the pictures of all pairs say: light, grey, flashes, the face. The ten worst come first.
import numpy as np, sys
path=sys.argv[1]; lines=open(path+'.txt').read().split('\n'); steps,gx,gy,n=map(int,lines[0].split()); names=lines[1:]
d=np.fromfile(path,dtype=np.float32).reshape(steps,len(names),-1); face=d[...,-2:]; d=d[...,:-2].reshape(steps,len(names),gy,gx,3)
fps=15; through=np.clip((np.arange(steps)/fps-2/fps)/2.6,0,1)
L=d@np.array([.2126,.7152,.0722],dtype=np.float32); light=L.mean((2,3)); top=d.max(-1); low=d.min(-1)
colour=((top-low)/(top+.02)*top).sum((2,3))/top.sum((2,3))               # how colourful the light is, 0 grey … 1 pure
white=((L>.72)&(top-low<.15)).mean((2,3))
red=((d[...,0]/(d.sum(-1)+1e-4)>.8)&(d[...,0]>.45)).mean((2,3))
def flashes(L):
    # The share of the picture that flashes more than three times in a second: opposite changes of 0.1 where the darker one is below 0.8.
    ref=L[0].copy(); way=np.zeros(L.shape[1:],np.int8); turns=np.zeros(L.shape,np.int8)
    for i in range(1,len(L)):
        up=(L[i]-ref>=.1)&(ref<.8); down=(ref-L[i]>=.1)&(L[i]<.8); turns[i]=(up&(way<0))|(down&(way>0))
        way=np.where(up,1,np.where(down,-1,way)); ref=np.where(up|down,L[i],np.where(way>0,np.maximum(ref,L[i]),np.where(way<0,np.minimum(ref,L[i]),ref)))
    c=np.cumsum(turns.astype(np.int16),0); w=c.copy(); w[fps:]-=c[:-fps]; return (w>=6).mean((2,3)).max(0)
flash=flashes(L); index={k:i for i,k in enumerate(names)}; rows=[]
for p,name in enumerate(names):
    if ' ' not in name: continue
    a,b=(index[k] for k in name.split()); mid=slice(int(.1*2.6*fps)+2,int(.9*2.6*fps)+2)
    lo=np.minimum(light[:,a],light[:,b]); hi=np.maximum(light[:,a],light[:,b])
    r={'dark':np.max((lo-light[:,p])[mid]/(lo[mid]+.02)),                    # darker than both worlds
       'bright':np.max((light[:,p]-hi)[mid]/(hi[mid]+.05)),                  # brighter than both
       'grey':np.max((np.minimum(colour[:,a],colour[:,b])-colour[:,p])[mid]),# greyer than both
       'white':np.max((white[:,p]-np.maximum(white[:,a],white[:,b]))[mid]),
       'jump':np.max(np.abs(np.diff(light[:,p]))-np.maximum(np.abs(np.diff(light[:,a])),np.abs(np.diff(light[:,b])))),
       'flash':flash[p]-max(flash[a],flash[b]),
       'red':np.max((red[:,p]-np.maximum(red[:,a],red[:,b]))[mid]),
       'face':np.max(np.maximum(np.minimum(face[:,a,0],face[:,b,0])/(face[:,p,0]+1e-3),face[:,p,0]/(np.maximum(face[:,a,0],face[:,b,0])+1e-3))[mid])-1}
    limit={'dark':.35,'bright':.25,'grey':.08,'white':.03,'jump':.03,'flash':.02,'red':.05,'face':.30}
    if not np.isfinite(light[:,p]).all(): r['dark']=9
    r={k:float(v) for k,v in r.items()}; rows.append((sum(max(0,r[k]/limit[k])**3 for k in limit),name,r,limit))
rows.sort(reverse=True); over=[r for r in rows if any(r[2][k]>r[3][k] for k in r[3])]; keys=list(rows[0][3])
print(f"{len(rows)} pairs of {n} worlds. {len(rows)-len(over)} are fine, {len(over)} go over a limit.")
print('limit'.ljust(24)+''.join(f"{rows[0][3][k]:>9.2f}" for k in keys)); print('median'.ljust(24)+''.join(f"{np.median([r[2][k] for r in rows]):>9.2f}" for k in keys)); print(' '*24+''.join(f"{k:>9s}" for k in keys))
for _,name,r,limit in rows[:int(sys.argv[2]) if len(sys.argv)>2 else 10]: print(name.replace(' ',' → ').ljust(24)+''.join((f"{r[k]:.2f}"+('*' if r[k]>limit[k] else ' ')).rjust(9) for k in keys))
for k in keys:
    who={}
    for _,name,r,limit in over:
        if r[k]>limit[k]:
            for i,w in enumerate(name.split()): who[(w,'from' if i==0 else 'into')]=who.get((w,'from' if i==0 else 'into'),0)+1
    if who: print(f"{k}: {sum(1 for r in over if r[2][k]>r[3][k])} pairs, most often "+', '.join(f"{b} {a} {c}×" for (a,b),c in sorted(who.items(),key=lambda x:-x[1])[:4]))
open(path+'.worst','w').write(','.join(r[1].replace(' ','-') for r in rows[:10]))
