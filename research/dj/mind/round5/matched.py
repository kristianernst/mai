"""Pair positions that were actually returned. Keep the two sources separate."""
from audit import assess, book, csv, collections, identity, lead, panel, statistics, Path, out
old, new = (panel('.lab/' + label + '.tsv') for label in ('original','revised'))
with open('research/dj/judge/open.tsv') as requests:
    simple = {r['id'] for r in csv.DictReader(requests, delimiter='\t')
              if r['kind']=='style' and ',' not in r['must'] and not r['exclude']}
for group in ('O','F'):
    for start, end in [(0,1),(8,30)]:
        changes = collections.Counter(
            (assess(k,a)[2], assess(k,b)[2])
            for (k,p),songs in old.items() if k.startswith(group)
            for a,b in zip(songs[start:end],new[k,p][start:end]))
        print(group, start+1,end, sorted(changes.items()))
with (out/'fixed-delay.tsv').open('w') as f:
    print('build','key','milliseconds','returned',sep='\t',file=f)
    for name,run in [('original',old),('revised',new)]:
        print(name)
        plain = [assess(k,t) for (k,p),songs in run.items() if k in simple for t in songs[8:]]
        print('single style requests',len(simple),'later',len(plain),'direct',sum(x[2] for x in plain))
        print('consecutive same lead by request',collections.Counter(
            k for (k,p),x in run.items() if k.startswith('O') for a,b in zip(x,x[1:]) if lead(a)==lead(b)))
        for artist in ('saib','noda yuki'):
            print(artist, 'most in 8',max(sum(lead(t)==artist for t in s[i:i+8])
                for (k,p),s in run.items() if k.startswith('O') for i in range(len(s)-7)))
        for g in 'OF':
            unique = {(k,identity(t)):assess(k,t) for (k,p),x in run.items() if k.startswith(g) for t in x[8:]}
            print(g,'distinct request/recording',len(unique),'direct',sum(v[2] for v in unique.values()))
        dated = [(year, int(book[identity(t)][0])) for n,year in enumerate((1971,1987,1996,2005,2016),13)
                 for p in range(4) for t in run['L%03d'%n,p]
                 if identity(t) in book and book[identity(t)][0].isdigit()]
        print('single-year positions with a local date, exact, outside tolerance',len(dated),
              sum(y==x for x,y in dated),sum(abs(y-x)>1 for x,y in dated))
        print('familiar list, exact local join',sum(identity(t) in book for p in range(4) for t in run['P005',p]))
        rows = [line.split('\t') for line in Path('.lab/'+name+'-delayed.tsv').read_text().splitlines()]
        times = [int(x[2]) for x in rows]
        print('fixed delay, median, p90, full',statistics.median(times),sorted(times)[21],sum(len(x[3].split(','))==8 for x in rows))
        for key,profile,duration,songs,first in rows:
            print(name,key,duration,len(songs.split(',')) if songs else 0,sep='\t',file=f)
