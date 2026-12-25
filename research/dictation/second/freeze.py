"""Fresh, independently shuffled targets. Hold out half of each language and type."""
from pathlib import Path
import random,json,hashlib,sys,re
sys.path.insert(0,"research/dictation/bench")
from corpus import ARTISTS,SONGS,FRAMES,NEGATIVE
targets={
("artist","Sara"):"Tina Dickow|Lars H.U.G.|Anne Linnet|Thomas Helmig|Dodo & The Dodos|TV-2|The Minds of 99~The Minds of ninety nine|Blæst|D-A-D~D A D|Burhan G|Benny Jamz|Natasja|Nephew|Suspekt|Sanne Salomonsen|Hjalmer",
("artist","Samantha"):"David Bowie|Leon Bridges|Florence + The Machine~Florence and the machine|Fleet Foxes|The xx~the ex ex|Anderson .Paak~Anderson Pack|The National|FKA twigs~F K A twigs|The Cure|Sufjan Stevens~Soof yan Stevens|The Chemical Brothers|Michael Kiwanuka|Jungle|Charli xcx~Charlie X C X|Tame Impala|Bonobo|Jorja Smith|Portishead|The Strokes|Queens of the Stone Age|Chappell Roan~Chapel Rone|Lorde~Lord|Janelle Monáe|Nine Inch Nails|Frank Ocean|Pet Shop Boys|Kacey Musgraves|Talking Heads|Guns N' Roses|Neil Young|No Doubt|Arlo Parks|Pearl Jam|Nirvana|The Who|Tracy Chapman",
("artist","Jacques"):"L'Impératrice|Stromae|Édith Piaf|Christine and the Queens",
("artist","Mónica"):"Bad Bunny|Julio Iglesias|C. Tangana|Aitana",
("artist","Anna"):"Kraftwerk|Rammstein",
("artist","Alva"):"First Aid Kit|Robyn",
("song","Sara"):"Kald det kærlighed|Smuk som et stjerneskud|Danse i måneskin|I Danmark er jeg født|Jeg vil la' lyset brænde|Susan Himmelblå|Vågner i natten|Gi' mig Danmark tilbage",
("song","Daniel"):"Heroes|Teardrop|Imagine|Take On Me|Mr. Brightside|Bad Romance|Don't Stop Me Now|Blackbird|The Sound of Silence|Heart of Glass|Toxic|Enjoy Yourself|Billie Jean|Under Pressure|Nothing Else Matters|Smells Like Teen Spirit|Hey Ya|Back to Black|Take Me to Church|Sweet Child O' Mine|Stairway to Heaven|Shape of You|I Will Always Love You|One More Time"
}
# Same fixed profile supplied for every utterance on both halves. Include plausible decoys.
profile="""Tame Impala|Let It Happen
David Bowie|Heroes
L'Impératrice|Vanille fraise
Thomas Helmig|Stupid Man
Tracy Chapman|Give Me One Reason
Michael Kiwanuka|Cold Little Heart
Blæst|Juice
Florence + The Machine|Dog Days Are Over
Massive Attack|Teardrop
Bonobo|Kerala
Anderson .Paak|Come Down
Lars H.U.G.|Elsker dig for evigt
The Strokes|Reptilia
Amy Winehouse|Back to Black
Rammstein|Sonne
Nirvana|Smells Like Teen Spirit
Suspekt|Kinky Fætter
Bill Withers|Lovely Day
Leon Bridges|River
Jorja Smith|Blue Lights
Lars Lilholt Band|Kald det kærlighed
The Weeknd|Save Your Tears
Portishead|Roads
TV-2|Bag duggede ruder
Queen|Under Pressure
Frank Ocean|Pink + White
Fleet Foxes|Mykonos
Prince|Kiss
Ariana Grande|Into You
Lorde|Royals"""
rng=random.Random(68042317)
groups=[[],[]]
for (kind,origin),names in targets.items():
    names=names.split('|')
    assert len(names)%2==0
    rng.shuffle(names)
    for i,entry in enumerate(names):
        name,*alt=entry.split('~')
        groups[i%2].append((kind,origin,name,(alt or [name])[0]))
old={a.split('|')[0].casefold() for a in (ARTISTS+SONGS).splitlines()}
allnames=[t[2].casefold() for g in groups for t in g]
assert len(set(allnames))==len(allnames)==96 and not old.intersection(allnames)
extra={"da":"spil lidt mere pop|spil noget fra i forgårs|spil noget rock|spil noget nyt|spil stille klaver|spil den der igen|ikke den her|lidt mindre snak|spil lidt hurtigere|skru lidt op|spil den nye|spil noget muntert",
       "en":"talk less now|play it back|play something from yesterday|less talking please|make this quieter|play my list|play anything else|turn this up|play this again please|more of the same|play a song I know|play a dance song"}
for lang in extra:
    for source in [NEGATIVE[lang],extra[lang]]:
        arr=source.split('|')
        rng.shuffle(arr)
        for i,p in enumerate(arr):groups[i%2].append(('control',lang,'',p))
w=Path('work/r2')
for split,g in zip(['dev2','test2'],groups):
    data=[]
    for i,(kind,origin,name,word) in enumerate(g):
        for j in range(4):
            lang=origin if not name else ('da' if (i+j)%2==0 else 'en')
            choice=(i//2+j)%4
            voice=(['Sara','Sara','es-da','Sara'] if lang=='da' else ['Daniel','Moira','es-en-us','Samantha'])[choice]
            prefix='' if not name else rng.choice(FRAMES[kind][lang])+' '
            # A separate, native-language reading of the name on one of the clean takes.
            native=bool(name) and j==(i//2)%2
            if native: voice='Sara' if lang=='da' else 'Daniel'
            data.append(dict(kind=kind,name=name,text=prefix+word,voice=voice,lang=lang,
                origin=origin,prefix=prefix,reading=word,native=native,rate=rng.choice([145,165,184,207]),
                mix=['clean','clean','room','chatter' if i%2 else 'music'][j]))
    rng.shuffle(data)
    assert len(data)==456 and sum(bool(r['name']) for r in data)==192
    pieces=[]
    for i,r in enumerate(data):
        r['id']=f'{split}-{i:03}'
        if r['native']:
            pieces.extend([dict(r,text=r['prefix'].strip()),dict(r,id=r['id']+'n',voice=r['origin'],text=r['reading'])])
        else:pieces.append(r)
    for f,items in [(split,data),(split+'parts',pieces)]:
        path=Path(f'work/{f}.json')
        path.write_text(json.dumps(items,ensure_ascii=False,indent=1))
        print(hashlib.sha256(path.read_bytes()).hexdigest(),str(path),sep='  ')
source=Path("Mai/Services/Agent/OnDeviceFoundationAgent.swift").read_text()
public=[]
for field in ["coreArtists","discoveryArtists"]:
    for matches in re.findall(field+r": (\[[^\]]+\])",source):
        if '"' in matches: public.extend(json.loads(matches))
tracks=[l.split('|') for l in profile.splitlines()]
a,t=zip(*tracks)
for label,values in [('old',[*a,*t[:17],*public]),('near',[*(s for row in tracks[:17] for s in row),*a[17:],*t[17:],*public])]:
    words=list(dict.fromkeys(['Juju']+[x for x in values if 2<=len(x)<=64 and len(x.split())<=4]))[:100]
    path=w/(label+'.txt')
    path.write_text('\n'.join(words)+'\n')
    print(hashlib.sha256(path.read_bytes()).hexdigest(),str(path),sep='  ')
vocab=set(words[1:])
for f in ['SongEarArtists','StyleData']:
    rows=Path('Mai/Core/Songs/'+f+'.swift').read_text().split('let rows = #"""')[1].split('"""#')[0]
    for line in rows.strip().splitlines():
        terms=line.rsplit('|',1)[-1].split('\t')
        vocab.update(t.strip() for t in terms if 2<=len(t.strip())<=64 and len(t.split())<=5)
(w/'vocab.txt').write_text('\n'.join(sorted(vocab))+'\n')
