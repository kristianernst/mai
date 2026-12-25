"""Restore a disposable lab, score stored results and check a fresh offline replay."""
import gzip, json, statistics, math, sys, itertools
from collections import Counter
from pathlib import Path
from subprocess import run

folder=Path(__file__).parent
sample=folder/'guest.json.gz'
lab=Path('.lab')
sides=['open','blind']
modes=['apple','fallback','revised','rolling']
def plans(side,mode):return sorted((lab/side).glob(mode+'-*.json'))
def load(f): return json.loads(f.read_text())
def ids(side,mode):
    return {f.name:[[t['id'] for t in s['tracks']] for s in load(f)] for f in plans(side,mode)}
def percentiles(ns):
    return statistics.median(ns),sorted(ns)[math.ceil(.9*len(ns))-1]
if '--pack' in sys.argv:
    # Preserve the frozen input bytes and remove artwork URLs from all results.
    data={name:(lab/name).read_text() for name in ['music.json','credits.json']}
    for side in sides:
        for name in ['panel.json','locked.json','live.log']:
            data[side+'/'+name]=(lab/side/name).read_text()
        for mode in modes:
            for f in plans(side,mode):
                output=load(f)
                for page in output:
                    for song in page['tracks']:
                        song.pop('artworkURL',None)
                data[side+'/'+f.name]=json.dumps(output,ensure_ascii=False)
    sample.write_bytes(gzip.compress(json.dumps(data,ensure_ascii=False,sort_keys=True).encode(),mtime=0))
if '--restore' in sys.argv:
    assert not lab.exists(),'Use a clean disposable copy'
    for name,payload in json.loads(gzip.decompress(sample.read_bytes())).items():
        target=lab/name
        assert target.resolve().is_relative_to(lab.resolve())
        target.parent.mkdir(parents=True,exist_ok=True)
        target.write_text(payload)
    run(['shasum','-c',folder/'frozen.sha256'],check=True)
if '--run' in sys.argv:
    run([folder/'build.zsh','revised'],check=True)
    for side,mode in itertools.product(sides,['revised','rolling']):
        run([lab/'revised-bin/probe',side,mode],check=True)
for side in sides:
    run(['python3',folder/'score.py',side]+modes[:3],check=True)
    original=load(lab/side/'locked.json')
    replay=ids(side,'revised')
    print(side,'changed queues',sum(original[k]!=replay.get(k) for k in original),'of',len(original))
    days=ids(side,'rolling')
    pairs=[(set(a[0]),set(days[k.replace('day'+k[-6],'day'+str(int(k[-6])+1))][0])) for k,a in days.items() if not k.endswith('day4.json')]
    print(side,'rolling day pairs',len(pairs),'pairs with repeats',sum(bool(a&b) for a,b in pairs))
for mode in modes[:3]:
    pages=[load(f)[0] for side in sides for f in plans(side,mode) if '-day' in f.name]
    print(mode,Counter(p['engine'] for p in pages),percentiles([p['ms'] for p in pages]))
checks=[s.split() for side in sides for s in (lab/side/'live.log').read_text().splitlines() if not s.startswith('Missing')]
print('Live',len(checks),'plans, median/p90 ms',percentiles([int(r[1]) for r in checks]),'max',max(int(r[1]) for r in checks),
      'max after first',max(int(r[2]) for r in checks),'short',sum(int(r[3])<8 for r in checks))
