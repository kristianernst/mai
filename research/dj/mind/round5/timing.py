import statistics,math,sys,csv,collections
from pathlib import Path
w=open('research/dj/mind/round5/timing.tsv','w')
print('build','round','key','milliseconds','songs','calls','http_errors','cancelled','slowest_query','slowest_ms',sep='\t',file=w)
for name in ['original','revised']:
 times=[]
 for n in sys.argv[1:]:
  events=collections.defaultdict(list)
  for k,q,status,size,duration in csv.reader(open('.lab/'+name+'-'+n+'-events.tsv'),delimiter='\t'):events[k].append((int(duration),q,status))
  current=[]
  for key,profile,duration,songs,first in csv.reader(open('.lab/'+name+'-'+n+'-live.tsv'),delimiter='\t'):
   es=events[key]
   slowest,query,_=max(es)
   failures=sum(status not in ('200','cancelled') for _,_,status in es); cancels=sum(status=='cancelled' for _,_,status in es)
   print(name,n,key,duration,len(songs.split(',')) if songs else 0,len(es),failures,cancels,query,slowest,sep='\t',file=w)
   current.append((int(duration),failures,cancels,len(es)))
  assert len(current)==24
  times+=current
  d,f,c,h=zip(*current);print(name,n,statistics.median(d),sorted(d)[math.ceil(.9*len(d))-1],max(d),sum(f),sum(c),sum(h))
 d,f,c,h=zip(*times);print(name,'all',statistics.median(d),sorted(d)[math.ceil(.9*len(d))-1],max(d),sum(f),sum(c),sum(h))
