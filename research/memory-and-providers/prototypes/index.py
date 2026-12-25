"""python3 index.py <existing scratch directory>. Only creates synthetic rows."""
import math, os, sqlite3, sys, tempfile, time
from pathlib import Path

clock = time.perf_counter
print(sys.version.split()[0], sqlite3.sqlite_version, flush=True)

def bench(name, sql, args, trials=51):
    samples = []
    hits = 0
    for i in range(-2, trials):
        params = args(i % trials)
        start = clock()
        hits += len(db.execute(sql, params).fetchall())
        if i >= 0:
            samples.append(1000 * (clock() - start))
    samples.sort()
    assert hits > 0
    print(name, trials, 'ms med/p95', *(round(samples[math.ceil(q*trials)-1], 3)
                                         for q in (0.50, 0.95)), flush=True)

def rows(n):
    for i in range(1, n+1):
        a,b = (i*37)%3799, (i*23)%143
        tags = ('soul pop','jazz brass','indie pop','funk soul','ambient')[i%5]
        yield i, f'song{a} moon{i//3799}', f'band{b}', tags, i%100

for n in (10000, 100000, 1000000):
    with tempfile.TemporaryDirectory(dir=sys.argv[1]) as folder:
        path = Path(folder)/'index.db'
        db = sqlite3.connect(path)
        db.execute('pragma cache_size=-8192')
        t = clock()
        db.execute('create table song(id integer primary key,title,artist,tags,energy)')
        db.executemany('insert into song values(?,?,?,?,?)',rows(n))
        db.execute('create index exact on song(title,artist)')
        db.commit()
        base = path.stat().st_size
        t1 = clock()
        db.execute("""create virtual table ft using fts5(title,artist,tags,
                    content=song,content_rowid=id,tokenize='unicode61 remove_diacritics 2')""")
        db.execute("insert into ft(ft) values('rebuild')")
        db.commit()
        print(n, 'table+tree bytes', base, 'with FTS bytes', path.stat().st_size,
              'base + FTS build sec', round(t1-t,3), round(clock()-t1,3), flush=True)
        bench('exact','select * from song where title=? and artist=?',
              lambda i: (f'song{(i+1)*37%3799} moon{(i+1)//3799}',f'band{(i+1)*23%143}'))
        bench('scan','select id from song where title like ? limit 20',
              lambda i: (f'%song{3000+i} %',),11)
        bench('prefix','select rowid from ft where ft match ? limit 80',
              lambda i: (f'song{200+i}*',))
        bench('broad','select rowid from ft where ft match ? order by rank limit 20',
              lambda i: (('soul','pop')[i%2],),11)
        db.execute('create table heard(event integer primary key,song_id,day,heart,replayed)')
        db.executemany('insert into heard values(?,?,?,?,?)',
           ((i,(i*73)%n+1,i//100,int(i%13==0),int(i%11==0)) for i in range(36500)))
        db.execute('create index by_day on heard(day,song_id)')
        db.commit()
        bench('week-first', """select song_id,sum(3*heart+replayed) +
            2*(tags like '%soul%')+2*(tags like '%pop%') as score
            from heard join song on song.id=heard.song_id
            where day>=? and day<? group by song_id order by score desc,song_id limit 3""",
            lambda i: (i*7,i*7+7))
        db.close()
