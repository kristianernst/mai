"""Conservative title/artist joins. Evidence coverage is not a verdict on taste or correctness."""
import json,re,struct,unicodedata,csv,gzip,statistics,math,sys,collections,itertools
from pathlib import Path
from functools import lru_cache
from show import rows, db
out=Path('research/dj/mind/round5')
def fold(s):
 s=unicodedata.normalize("NFKD",s.casefold()).replace("'","").replace("’","")
 s="".join(c for c in s if not unicodedata.combining(c))
 return re.sub(r'[\W_]+',' ',s).strip()
def lead(t):
 return fold(re.split(r', | feat\.? | ft\.? ',t['artist'],maxsplit=1,flags=re.I)[0])
def identity(t):
 return fold(t['artist'])+'|'+fold(t['title'])
def table(name):
 b=Path('Mai/Resources/Songs/'+name+'.bin').read_bytes()
 size=struct.unpack_from('<I',b,4)[0]
 offsets=struct.unpack_from('<'+'I'*(size+1),b,8)
 return {r[0]:r[1:] for l,h in zip(offsets,offsets[1:]) for r in [b[l:h].decode().split('\t')]}
def source(name):
 with gzip.open('research/dj/ear/inputs/'+name+'.gz') as f:return json.load(f)
wiki,albums=source('wiki'),source('joined')
book=table('SongLibrary')
reference={}
for line in Path('research/dj/ear/challenge.psv').read_text().splitlines():
 if not line or line.startswith('#'):continue
 a,lang,style,voice,titles=line.split('|')
 for title in titles.split('~'):
  reference[fold(a)+'|'+fold(title)]=(fold(style),lang,voice)
parents={}
for line in Path('Mai/Core/Songs/StyleData.swift').read_text().splitlines():
 if line.count('|')!=5:continue
 a,b,*_=line.split('|')
 parents[fold(a)]=set(fold(x) for x in b.split(',') if x)
@lru_cache(None)
def family(label):
 y={label}
 while True:
  z=y.union(*(parents.get(v,set()) for v in y))
  if y==z:return z
  y=z
styles={r['id']:fold(r['must'].split(',')[0]) for r in csv.DictReader(open('research/dj/judge/open.tsv'),delimiter='\t')}
styles.update({'F%03d'%(n+1):s for n,s in enumerate('bluegrass|swing|hard bop|power metal|ambient|punk rock|synthwave|country rock|afro house|electronic|progressive house|dream pop|old school hip hop|neo soul|alternative metal|samba|jazz rap|acid jazz|piano|disco'.split('|'))})
styles={k:{'lofi beats':'lo fi','synthpop':'synth pop','rap':'hip hop'}.get(v,v) for k,v in styles.items()}
profiles=[['Muddy Waters','B.B. King','Etta James','Stevie Ray Vaughan','John Lee Hooker',"Howlin' Wolf"],
          ['AC/DC','Led Zeppelin','Black Sabbath',"Guns N' Roses",'Queen','Metallica'],
          ['Taylor Swift','Dua Lipa','Madonna','ABBA','Ariana Grande','Billie Eilish'],
          ['Jinsang','idealism','Nujabes','J Dilla','Saib.','Tycho']]
profiles=[set(map(fold,z)) for z in profiles]
def assess(k,t):
 style=styles[k]
 i=identity(t)
 def match(tags):return any(style in family(fold(x)) for x in tags)
 check=reference.get(i,('','',''))
 public=match(wiki.get(i,[]))
 curated=match([check[0]])
 release=match(albums.get(i,[[]])[0])
 labels=match(book.get(i,['','',''])[2].split(','))
 # Specific problems confirmed in the public report, plus the same track on other applicable requests.
 name=lead(t)
 title=fold(t['title'])
 clash=bool((k=='O003' and name=='miles davis' and (title.startswith('so what') or fold(t.get('album') or '').startswith('kind of blue'))) or
       (style=='ambient' and name=='sigur ros') or
       (k in ('O022','O025','O063','O077') and name=='idealism' and title=='sweven') or
       (k in ('O070','F010') and name=='boards of canada' and title=='julie and candy'))
 return (int(curated),int(public),int(curated or public),int(labels),int(release),int(curated or public or labels or release),int(clash))
def panel(path):
 parsed=list(rows(path))
 assert len(parsed)==504, (len(parsed),path)
 return {(k,p):songs for k,p,songs in parsed}
def evaluate(data):
 scores={}
 for group in 'OF':
  pairs=[(k,p,x) for (k,p),x in data.items() if k.startswith(group)]
  def stats(lo,hi):
   flags=[assess(k,t) for k,p,x in pairs for t in x[lo:hi]]
   return [len(flags),*[sum(v) for v in zip(*flags)]]
  scores[group]=dict(sets=len(pairs),eight=sum(len(x)>=8 for _,_,x in pairs),full=sum(len(x)==30 for _,_,x in pairs),first=stats(0,1),opening=stats(0,8),tail=stats(8,30),same=sum(lead(l)==lead(r) for _,_,x in pairs for l,r in zip(x,x[1:])),over=sum(max(collections.Counter(map(lead,x[n:n+8])).values(),default=0)>3 for _,_,x in pairs for n in range(len(x)-7)),distinct=sum(len(set(lead(t) for t in x[:8]))>=5 for _,_,x in pairs),own=sum(lead(t) in profiles[p] for _,p,x in pairs for t in x),firstOwn=sum(bool(x) and lead(x[0]) in profiles[p] for _,p,x in pairs))
 for group in 'LP':
  pairs=[(k,p,x) for (k,p),x in data.items() if k.startswith(group)]
  changed=[]; eligible=[]
  for k in sorted(set(k for k,_,_ in pairs)):
   keysets={tuple(sorted(identity(t) for t in data[k,p])) for p in range(4)}
   if all(len(x)==30 for x in keysets):
    eligible.append(k)
    if len(keysets)>1:changed.append(k)
  scores[group]=dict(full=sum(len(x)==30 for _,_,x in pairs),first=sum(len(x)>0 for _,_,x in pairs),changed=len(changed),comparable=len(eligible),same=sorted(set(eligible)-set(changed)),own=[sum(lead(t) in profiles[p] for k,p,x in pairs if p==q for t in x) for q in range(4)],peers=round(sum(lead(t) in profiles[q] for k,p,x in pairs for q in range(4) if q!=p for t in x)/3,1))
 return scores
if __name__=='__main__':
 data={name:panel('.lab/'+name+'.tsv') for name in sys.argv[1:]}
 for name,run in data.items():print(name,json.dumps(evaluate(run)))
 with (out/'results.tsv').open('w') as f:
  print('build','key','profile','returned','unique_first8','own','first_reference','first_wiki','first_union','first_catalogue','first_release','first_any','first_flags','later_reference','later_wiki','later_union','later_catalogue','later_release','later_any','later_flags','first',sep='\t',file=f)
  for build,run in data.items():
   for (k,p),songs in run.items():
    def stats(lo,hi):
     flags=[assess(k,t) for t in songs[lo:hi]] if k in styles else []
     return [sum(col) for col in zip(*flags)] if flags else ['']*7
    print(build,k,p,len(songs),len(set(map(lead,songs[:8]))),sum(lead(t) in profiles[p] for t in songs),*stats(0,1),*stats(8,30),songs[0]['title']+' — '+songs[0]['artist'] if songs else '',sep='\t',file=f)
