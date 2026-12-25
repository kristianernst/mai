"""Eval only. Local file must be Amazon MASSIVE 1.1. No examples printed."""
from pathlib import Path
import json,tarfile,hashlib,collections,re,csv,os
from train import examples,words
os.umask(0o077)
bench=Path("massive.tar.gz")
assert hashlib.sha256(bench.read_bytes()).hexdigest()=="4cba5faa11c71437928e17cb1b9b3d8b8e727e7ea363a3a9a8045e19c0491577"
exclude={tuple(words(s)) for s,_ in examples()}
exclude.update(tuple(words(r['say'])) for r in csv.DictReader(open('astra.tsv'),delimiter='\t'))
# Also exclude worked examples in the frozen Apple prompt.
exclude.update(tuple(words(s)) for s in re.findall(r'says: "([^"]+)"',Path('../frozen/Mai/Services/Agent/Understanding.swift').read_text()))
group={'play_music':'music','music_query':'info','audio_volume_up':'up','audio_volume_down':'down','audio_volume_mute':'mute'}
others='play_radio play_podcasts play_audiobook play_game alarm_set iot_hue_lightoff iot_hue_lightup iot_hue_lightdim'.split()
labels=list(group.values())+['other']
rows=[]
with tarfile.open(bench) as archive:
    for locale in ('en-US','da-DK'):
        seen=exclude.copy()
        sets=collections.defaultdict(list)
        for r in map(json.loads,archive.extractfile(f'1.1/data/{locale}.jsonl')):
            if r['partition']!='test' or (r['intent'] not in group and r['intent'] not in others):continue
            s=r['utt'].strip()
            if any(k in s.lower() for k in ['spotify','@','http','|','\n','\t']) or re.search(r'\[(person|place_name|house_place|email_address|phone_number|event_name)\s*:',r['annot_utt']):continue
            key=tuple(words(s))
            if key in seen or not key: continue
            seen.add(key)
            i=locale[:2]+str(r['id'])
            sets[r['intent']].append((i,s,group.get(r['intent'],'other')))
        order=lambda r:hashlib.sha256(('listeners-1'+r[0]).encode()).digest()
        for intent,rr in sets.items(): rows.extend(sorted(rr,key=order)[:(8 if intent in others else len(rr))])
print(collections.Counter((i[:2],k) for i,s,k in rows))
assert len(rows)==len(set(i for i,s,k in rows))
def emit(name,data):
    with open(name,'w') as f:
        for i,s,k in data:print(i,'Fast Car / Tracy Chapman',s,k,sep='|',file=f)
emit('blind.txt',rows)
# Four utterances per locale per label, chosen by a fixed hash and without inspecting scores.
sample=[]
for code in ['en','da']:
    for k in labels: sample.extend(sorted((r for r in rows if r[0][:2]==code and r[2]==k),key=order)[:4])
emit('sample.txt',sorted(sample,key=order))
