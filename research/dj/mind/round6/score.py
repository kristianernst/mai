"""Measure both engines against the same source records. Never use a planner's own reason as a label."""
import json,re,sys,unicodedata,itertools,statistics,math
from pathlib import Path
side=sys.argv[1]
folder=Path('.lab')/side
people={p['name']:p for p in json.load(open(folder/'panel.json'))}
music=json.load(open('.lab/music.json'))
def fold(s):return ''.join(c for c in unicodedata.normalize('NFKD',s.casefold()) if c.isalnum())
def act(t):return fold(t['artist'].split(', ')[0])
def title(t):return fold(re.split(r'\s*(?:\(|\[| - | – | — )',t['title'])[0])
def song(t):return (act(t),title(t))
def own(a):return {act(t) for t in a}
def radio(a):return {s['id'] for t in a for s in music.get('@'+t['id'],[])}
def mean(a):return round(statistics.mean(a),1) if a else '-'
def overlap(a,b):return 100*len(a&b)/max(1,min(len(a),len(b)))
def pc(n,d):return f'{n}/{d} ({100*n/max(1,d):.1f}%)'
examples={fold(k) for k in ['Daft Punk','Khruangbin','Men I Trust','Bonobo','Nujabes','Parcels','Kaytranada']}
popular={s['id'] for q,tracks in music.items() if q.startswith('mai:playlist:') for s in tracks}
for mode in sys.argv[2:]:
    print(side,mode)
    for case in ('day','surprise','skip','after'):
        sets={}; ms=[]; total=grounded=new=newGood=examplesN=dups=covers=ok=first=skips=same=chances=cap=titles=0
        dur=[]; sizes=[]; selves=[]; day1=[]; starters=[]; matched=0; afterStart=hours=0
        for key,p in people.items():
            pos=p['likes']+[row['song'] for row in p['plays'] if not row['skip']]
            prev={song(t) for t in pos}
            known={title(t) for t in pos}
            asked=[p['request']] if case=='after' else []
            skipped=[row['song'] for row in p['plays'] if row['skip']]
            if case=='skip':skipped+=[(p['likes']+[row['song'] for row in p['plays']]+[p['request']])[0]]
            anchors=pos+asked
            related=radio(anchors)
            names=own(anchors)
            def good(t):
                if title(t) in known and song(t) not in prev:return False
                return (act(t) in names or t['id'] in related or (not pos and t['id'] in popular)) and song(t) not in {song(x) for x in skipped}
            sets[key]=[]
            starts=[]
            for n in range(5 if case=='day' else 1):
                filename=folder/(mode+'-'+key+'-'+case+(str(n) if case=='day' else '')+'.json')
                pages=json.load(open(filename))
                ms+=[page['ms'] for page in pages]
                tracks=[t for page in pages for t in page['tracks']]
                dur.append(sum(t.get('durationSeconds') or 210 for t in tracks)/60)
                hours+=dur[-1]>=60
                sizes.append(len(tracks));sets[key].append({song(t) for t in tracks})
                first+=1
                if tracks:
                    t=tracks[0]
                    starts.append(song(t))
                    ok+=good(t) and (act(t) in names or not pos)
                    if case=='skip': same+=act(t)==act(skipped[-1])
                    if case=='after':afterStart+=t['id'] in radio(asked) or act(t) in own(asked)
                for i,t in enumerate(tracks):
                    total+=1
                    fit=good(t)
                    grounded+=fit
                    examplesN+=act(t) in examples
                    covers+=title(t) in known and song(t) not in prev
                    titles+=title(t) in names and act(t)!=title(t)
                    dups+=title(t) in {title(x) for x in tracks[:i]}
                    skips+=song(t) in {song(x) for x in skipped}
                    cap+=sum(act(x)==act(t) for x in tracks[max(i-9,0):i])>=2
                    if song(t) not in prev:
                        new+=1;newGood+=fit
            if case=='day':
                starters.append(len(set(starts)))
                selves.extend(overlap(x,y) for x,y in itertools.combinations(sets[key],2))
                day1.extend(overlap(x,y) for x,y in zip(sets[key],sets[key][1:]))
        allPairs=[overlap(x,y) for a,b in itertools.combinations(sets.values(),2) for x,y in zip(a,b)]
        print(case,'n',len(sizes),'size',mean(sizes),'ms median/p90',statistics.median(ms),sorted(ms)[math.ceil(.9*len(ms))-1],
              'supported',pc(grounded,total),'prompt',examplesN,'cover risks',covers,'double',dups,'artist titles',titles,'cap',cap,'skip',skips,
              'first',pc(ok,first),'new',pc(new,total),'new supported',pc(newGood,new),'between',mean(allPairs),
              'self',mean(selves),'next day',mean(day1),'starts',mean(starters),'mins',mean(dur),'hour',hours,'skip artist',same,'follows ask',afterStart)
