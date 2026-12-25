"""Offline inference only, except public byte ranges from real_samples. No saved audio or embeddings."""
import os, sys, resource, time
os.environ.update(HF_HUB_OFFLINE='1',TOKENIZERS_PARALLELISM='false',HF_HUB_DISABLE_TELEMETRY='1')
import torch
torch.set_num_threads(2)
torch.set_num_interop_threads(1)
import numpy as np
from transformers import AutoProcessor,AutoModel
from evaluate import path,real_samples,Engine
from fixtures import facts,prompts,tunes,make

@torch.inference_mode()
def encode(x):
    if isinstance(x,str):
        inputs=processor.tokenizer([x],return_tensors='pt')
    else:
        inputs=processor(audio=x,sampling_rate=16000,return_tensors='pt')
        assert 'input_features' in inputs and inputs['input_ids'].shape[1]>20
    h=model(**inputs).last_hidden_state
    mask=inputs['attention_mask'].unsqueeze(-1).float()
    v=torch.nn.functional.normalize(((h.float()*mask).sum(1)/mask.sum(1)),dim=-1)
    assert v.shape==(1,768) and torch.isfinite(v).all() and abs(v.norm().item()-1)<1e-4
    return v[0].numpy()

def test(label,samples):
    bank=[]
    ranks=[]; scores=[]; times=[]
    for take,i,x in samples:
        start=time.perf_counter()
        v=encode(x)
        if not take:
            bank.append(v)
        else:
            sim=np.stack(bank)@v
            order=np.argsort(-sim,kind='stable')
            times.append((time.perf_counter()-start)*1000)
            if i<len(bank): ranks.append(int(np.flatnonzero(order==i)[0])+1)
            scores.append(float(sim.max()))
        del x
    print(label,'top1/3',ranks.count(1),sum(r<=3 for r in ranks),'ranks',ranks,
          'max cosine min/median/max known',np.percentile(scores[:len(ranks)],[0,50,100]),
          'absent',np.percentile(scores[len(ranks):],[0,50,100]) if len(scores)>len(ranks) else '-',
          'ms p50/95',np.percentile(times,[50,95]),'maxrss',resource.getrusage(resource.RUSAGE_SELF).ru_maxrss,flush=True)

def text(lang):
    for i,d in enumerate(facts): yield 0,i,'title: none | text: '+d
    for p in prompts: yield 1,p[0],'task: search result | query: '+p[lang]

def arrangement(tune):
    # A plucked lead over a bass drone, fifth and a regular percussion pulse.
    n,d=tune
    seq=[]
    for step,seconds in zip(n,d):
        t=np.arange(round(seconds*16000))/16000
        p=440*2**((step+67-69)/12)*t*2*np.pi
        seq.append(.25*np.exp(-3*t)*(np.sin(p)+.52*np.sin(2*p)+.33*np.sin(3*p)))
    y=np.concatenate(seq)
    t=np.arange(len(y))/16000
    y+=.09*np.sin(2*np.pi*98*t)+.06*np.sin(2*np.pi*147*t)
    y+=.15*np.exp(-30*(t%.44))*np.sin(2*np.pi*60*t)
    return y.astype('<f4')

def arranged():
    ts=list(tunes(65931))[:24]
    for i,t in enumerate(ts[:16]): yield 0,i,arrangement(t)
    for i,t in enumerate(ts): yield 1,i,make(65931,i,t,'hum')

def native():
    from evaluate import report
    e=Engine()
    queries=[]
    for take,i,x in arranged():
        if not take: e.run(x,i)
        else: queries.append(e.run(x))
    print('native arranged enrolled',e.count)
    report('native arranged',queries,16)
    e.close()

if __name__=='__main__':
    start=time.perf_counter()
    processor=AutoProcessor.from_pretrained(path('gemma'),local_files_only=True)
    model=AutoModel.from_pretrained(path('gemma'),local_files_only=True,dtype=torch.float32).eval()
    print('load seconds',time.perf_counter()-start,'rss',resource.getrusage(resource.RUSAGE_SELF).ru_maxrss,flush=True)
    if 'check' in sys.argv:
        t=time.perf_counter()
        print(encode('sample').shape,encode(np.sin(np.arange(96000)*.1).astype('f')).shape,time.perf_counter()-t)
    if 'text' in sys.argv:
        test('English',text(1))
        test('Danish',text(2))
    if 'real' in sys.argv: test('real',real_samples())
    if 'arranged' in sys.argv:
        test('arranged',arranged())
        native()
