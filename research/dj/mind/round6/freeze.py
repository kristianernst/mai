"""Public music metadata only. Make two matched panels, withhold one until the code is locked."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from urllib.request import urlopen
from urllib.parse import urlencode,quote
import json,random,unicodedata,hashlib,time
base='http://127.0.0.1:18766/'
assert json.load(urlopen(base+'health'))['authenticated'] is False
pairs=[
 ('narrow','Bill Evans|Dave Brubeck|Oscar Peterson','Otis Redding|Al Green|Sam Cooke'),
 ('split','Marvin Gaye|Aretha Franklin|Stevie Wonder|Charlotte de Witte|Amelie Lens|Boris Brejcha','John Coltrane|Miles Davis|Chet Baker|Metallica|Iron Maiden|Black Sabbath'),
 ('danish','Kim Larsen|Gasolin’|Thomas Helmig|Anne Linnet|TV-2|Peter Sommer','Rasmus Seebach|Medina|Burhan G|Tobias Rahim|Blæst|Gilli'),
 ('family','ABBA|Queen|Dua Lipa|Taylor Swift|Bruno Mars|Adele','Fleetwood Mac|Elton John|Billie Eilish|Olivia Rodrigo|Beyoncé|Harry Styles'),
 ('likes','Sade|Erykah Badu|Lauryn Hill|D’Angelo|Jill Scott','Radiohead|The Cure|The Smiths|The National|The Strokes'),
 ('skips','Drake|Bad Bunny|Lady Gaga|Ed Sheeran|Coldplay','David Guetta|Benson Boone|The Weeknd|Justin Bieber|Post Malone'),
 ('empty','',''),
 ('return','Dolly Parton|Willie Nelson|Johnny Cash|Patsy Cline|Kenny Rogers','Massive Attack|Portishead|Tricky|Morcheeba|Zero 7')]
lists=['feel good classics','soul classics','pop hits','disco classics','danske hits','rock classics']
def get(key):
    path=Path('.lab/pool')/(hashlib.sha256(key.encode()).hexdigest()+'.json')
    if path.exists(): return json.loads(path.read_text())[1]
    url='related/'+quote(key[1:])+'?limit=20' if key.startswith('@') else 'search?'+urlencode({'q':key,'limit':15})
    for n in range(3):
        try:
            a=json.load(urlopen(base+url,timeout=12))['tracks']
            if a: break
        except Exception: a=[]
        time.sleep(1)
    for t in a: t.pop('artwork_url',None)
    path.write_text(json.dumps([key,a],ensure_ascii=False))
    return a
def folded(s): return ''.join(c for c in unicodedata.normalize('NFKD',s.casefold()) if c.isalnum())
def artist(q):
    rows=get(q)
    return [t for t in rows if folded(q) in folded(t['artist']) and 95<=(t.get('duration_seconds') or 0)<=600][:5]
def make():
    Path('.lab/pool').mkdir(exist_ok=True)
    split=Path('.lab/assignment')
    if not split.exists(): split.write_text(str(random.SystemRandom().randrange(2**62)))
    rng=random.Random(int(split.read_text()))
    a,b=[],[]
    for name,p,q in pairs:
        if rng.randrange(2): p,q=q,p
        a.append((name,p)); b.append((name,q))
    tasks=[q for _,p in a+b for q in p.split('|') if q]+['Stevie Wonder','Nina Simone']+['mai:playlist:'+q for q in lists]
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(get,sorted(set(tasks))))
        for side,group,ask in [('open',a,'Nina Simone'),('blind',b,'Stevie Wonder')]:
            profiles=[]
            for name,p in group:
                songs=[artist(q) for q in p.split('|') if q]
                positive=name not in ('empty','skips')
                before=21 if name=='return' else 1
                days=rng.randint(19,35)
                hearts=[s for g in songs for s in g[:(4 if name=='likes' else 1)]] if positive and name!='return' else []
                plays=[]
                if name not in ('likes','empty'):
                    for day in range(before,before+days):
                        for j in range(4):
                            deck=songs[:3] if name=='split' and j<2 else songs[3:] if name=='split' else songs
                            t=rng.choice(rng.choice([g for g in deck if g]))
                            plays.append(dict(song=t,day=day,hour=(20 if j<2 else 11) if name=='split' else rng.choice([8,12,16,20]),requested=positive and rng.randrange(9)==0,skip=not positive))
                profiles.append(dict(name=name,days=days,likes=hearts,plays=plays,request=artist(ask)[0],danish=name=='danish' or (name=='empty' and side=='blind')))
            Path('.lab/'+side+'/panel.json').write_text(json.dumps(profiles,ensure_ascii=False))
        ids={t['id'] for q in tasks if not q.startswith('mai:') for t in artist(q)}
        list(pool.map(get,['@'+s for s in sorted(ids)]))
    rows=dict(json.loads(p.read_text()) for p in Path('.lab/pool').glob('*.json'))
    Path('.lab/music.json').write_text(json.dumps(rows,sort_keys=True,ensure_ascii=False))
    print(len(rows),'frozen,',sum(not v for v in rows.values()),'empty')
if __name__=='__main__': make()
