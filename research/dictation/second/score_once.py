"""One joined evaluation. Exact entities as in round one, plus actual first search hits."""
from search import w,read,tracks,query,file
import csv, json, statistics, re, sys, hashlib
from pathlib import Path
sys.path.insert(0,'research/dictation/bench')
from score import named,fold
out=Path('research/dictation/results/second')
out.mkdir(exist_ok=True)
d='test2'
gold={r['id']:r for r in json.load(open('work/test2.json'))}
models='original first second service plain para whisper qwenauto paraslot whisperslot qwenautoslot'.split()
labels={m:read(d,m) for m in models}
for m in models:assert list(labels[m])==list(gold) and len(labels[m])==456
raw={m:{x[0]:x[1:]for x in csv.reader(open(w/f'{d}-{m}.tsv'),delimiter='\t',quoting=csv.QUOTE_NONE)} for m in models if m!='plain'}
names=[i for i in gold if gold[i]['name']]
controls=[i for i in gold if not gold[i]['name']]
assert len(names)==192 and len(controls)==264
def right(r,pair):
    if not pair:return False
    if r['kind']=='artist':
        return fold(r['name']) in [fold(a) for a in [pair[0],*pair[0].split(', ')]]
    # Do not silently score a remix, cover or live recording as the requested title.
    title=re.sub(r'(?i)\s*(?:\(|- |\[)(?:\d{4} )?remaster(?:ed)?(?: \d{4})?[)\]]?$','',pair[1])
    return fold(r['name'])==fold(title)
def hit(m,i):
    q=query(labels[m][i])
    hits=tracks(q)
    return hits[0] if hits else None
def latency(m,i):
    apple=float(raw['first'][i][4])
    if m=='original':return float(raw[m][i][4])
    if m in ['first','second','service']:return apple+float(raw['second'][i][0])*(m!='first')
    if m=='plain':return max(apple,.18+float(raw['para'][i][0]))
    engine=m.removesuffix('slot')
    return max(apple,.18+float(raw[engine][i][int(engine=='para')]))
def med(v):return round(statistics.median(v)*1000)
def p90(v):return round(sorted(v)[int(len(v)*.9)]*1000)
def memory(m):
    if m=='plain':return ('shared','shared')
    engine='first' if m in ('second','service') else m.removesuffix('slot')
    data=(w/f'{d}-{engine}.log').read_text()
    return tuple(round(max(int(x) for x in re.findall(r'(\d+)  '+key,data))/1e6,1) for key in ('maximum resident set size','peak memory footprint'))
def exact(m,i):return fold(labels[m][i])==fold(gold[i]['text'])
def qualifies(r,g):
    if g=='native':return r['native']
    if g=='cleanOther':return r['mix']=='clean'and not r['native']
    if g=='dkNameEN':return r['lang']=='en' and r['origin']=='Sara'
    if g=='enNameDK':return r['lang']=='da' and r['origin'] in ['Samantha','Daniel']
    return g in ('all',r['mix'],r['lang'],r['kind'])
groups='all clean room music chatter native cleanOther en da artist song dkNameEN enNameDK'.split()
for i in names:
    for m in models:hit(m,i)
with open(out/'summary.tsv','x')as f,open(out/'pairs.tsv','x')as table,open(out/'first.tsv','x')as hits:
    def emit(*a):print(*a,sep='\t',file=f);print(*a,sep='\t')
    print('id','requested','name','language','voice','mix','native',*models,sep='\t',file=table)
    print('id','candidate','term','first artist','first title','right','search ms',sep='\t',file=hits)
    for i,r in gold.items():
        print(i,r['text'],r['name'],r['lang'],r['voice'],r['mix'],int(r['native']),*[labels[m][i] for m in models],sep='\t',file=table)
    emit('candidate',*[g+' /'+str(sum(qualifies(gold[i],g)for i in names)) for g in groups],'first','withQuery','exact','lostOriginal','lostFirst','lostSecond','newNameVsFirst','p50ms','p90ms','maxRSSMB','footprintMB')
    for m in models:
        texts=labels[m]
        for i in names:
            q=query(texts[i])
            h=hit(m,i)
            ms=round(json.loads(file(q).read_text())['seconds']*1000) if q else 0
            print(i,m,q,*(h or ['','']),int(right(gold[i],h)),ms,sep='\t',file=hits)
        results=[sum(named(gold[i],texts[i])for i in names if qualifies(gold[i],g)) for g in groups]
        losses=[sum(exact(base,i) and not exact(m,i)for i in controls)for base in ('original','first','second')]
        introduced=sum(any(named(gold[j],texts[i]) and not named(gold[j],labels['first'][i])for j in names)for i in controls)
        lat=[latency(m,i)for i in list(gold)[:16]]
        emit(m,*results,sum(right(gold[i],hit(m,i))for i in names),sum(bool(query(texts[i]))for i in names),
            sum(exact(m,i)for i in controls),*losses,introduced,med(lat),p90(lat),*memory(m))
    for m in ('original','first'):
        seconds=[float(raw[m][i][2])for i in list(gold)[:16] if float(raw[m][i][2])>=0]
        print('first word',m,len(seconds),med(seconds),p90(seconds))
    for m in ('whisper','qwenauto','para'):
        secs=[float(x[int(m=='para')])for x in raw[m].values()]
        print('standalone',m,med(secs),p90(secs))
    print('CTC responses',sum(x[2]=='true'for x in raw['para'].values()),'changed',sum(x[-1]!=x[-2]for x in raw['para'].values()))
    for m in ['second','service','whisperslot','qwenautoslot','paraslot']:
        changed=[i for i in gold if labels['first'][i]!=labels[m][i]]
        print(m,'changed',len(changed),[(i,gold[i]['text'],labels['first'][i],labels[m][i])for i in changed][:15])
        if m=='service':
            delta=[float(raw['service'][i][0])for i in gold if labels['second'][i]!=labels[m][i]]
            if delta:print('service wait',len(delta),med(delta),p90(delta))
