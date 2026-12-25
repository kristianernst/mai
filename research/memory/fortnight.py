"""fortnight.py > fortnight.json    two made-up weeks of listening, with real songs from the guest bridge (metadata only).

`weekday` is the last one before today (1 is Sunday), so “last Saturday” is right on any day the tests run. 0 is today and -1 yesterday. A star is a like, a minus an early skip.
"""
import concurrent.futures as pool, json, sys, urllib.parse, urllib.request

SESSIONS = [
    # weekday, when it began, what it was (only for whoever reads this), songs
    (7, "20:10", "a party", """ABBA – Dancing Queen*; Chic – Le Freak; Earth, Wind & Fire – September*; Bee Gees – Stayin' Alive; Madonna – Hung Up; Robyn – Dancing On My Own*; Daft Punk – One More Time;
        Whitney Houston – I Wanna Dance with Somebody; Michael Jackson – Don't Stop 'Til You Get Enough; Dua Lipa – Levitating; Lady Gaga – Just Dance; Boney M. – Rasputin; Gloria Gaynor – I Will Survive; Darude – Sandstorm-;
        Donna Summer – Hot Stuff; Kylie Minogue – Can't Get You Out of My Head; Beyoncé – Crazy in Love; OutKast – Hey Ya!; Mark Ronson – Uptown Funk; Scooter – How Much Is the Fish-; Cher – Believe; ABBA – Gimme! Gimme! Gimme!; Modjo – Lady (Hear Me Tonight);
        Stardust – Music Sounds Better with You; Prince – Kiss; Chic – Good Times"""),
    (5, "18:30", "a dinner", """Dave Brubeck – Take Five; Miles Davis – Blue in Green*; Bill Evans – Waltz for Debby; Chet Baker – I Fall in Love Too Easily; Stan Getz – The Girl from Ipanema; Nina Simone – Feeling Good;
        Ella Fitzgerald – Dream a Little Dream of Me; John Coltrane – Naima-; Norah Jones – Don't Know Why; Diana Krall – The Look of Love"""),
    (1, "10:20", "a slow Sunday", """Fleetwood Mac – Dreams*; Simon & Garfunkel – The Boxer; Nick Drake – Pink Moon; Joni Mitchell – A Case of You; Bon Iver – Holocene; Bill Withers – Ain't No Sunshine; Al Green – Let's Stay Together; Carole King – It's Too Late"""),
    (3, "19:00", "a run", """The Weeknd – Blinding Lights; Eminem – Lose Yourself; Kanye West – Stronger; Survivor – Eye of the Tiger; Calvin Harris – Feel So Close; AC/DC – Thunderstruck; Avicii – Levels; Rage Against the Machine – Killing in the Name"""),
    (6, "21:30", "loud guitars", """Nirvana – Smells Like Teen Spirit; Pearl Jam – Alive; Soundgarden – Black Hole Sun; Radiohead – Creep; Foo Fighters – Everlong*; Red Hot Chili Peppers – Under the Bridge; Arctic Monkeys – Do I Wanna Know?"""),
    (-1, "07:40", "a calm morning", """Nujabes – Aruarian Dance; Tycho – Awake; Bonobo – Kerala*; Air – La femme d'argent; Zero 7 – In the Waiting Line; Khruangbin – Texas Sun; Thievery Corporation – Lebanese Blonde"""),
    (0, "08:05", "Danish pop", """Kim Larsen – Midt om natten; Lukas Graham – 7 Years; MØ – Final Song; Medina – Kun for mig; Thomas Helmig – Stupid Man; Gasolin' – Kvinde min; The Minds of 99 – Hjertet er blæst i stykker"""),
]


def find(name):
    artist, title = [p.strip() for p in name.split(" – ", 1)]
    url = "http://127.0.0.1:18766/search?" + urllib.parse.urlencode({"q": f"{title} {artist}", "limit": 5})
    hits = json.load(urllib.request.urlopen(url, timeout=20))
    hits = hits if isinstance(hits, list) else hits.get("tracks") or hits.get("results") or []
    fold = lambda s: "".join(c for c in s.lower() if c.isalnum())
    best = next((h for h in hits if fold(title)[:8] in fold(h["title"]) and fold(artist)[:5] in fold(h.get("artist") or "")), None)
    return best


jobs = []
for weekday, start, what, songs in SESSIONS:
    for n, raw in enumerate(" ".join(songs.split()).split(";")):
        jobs.append((weekday, start, what, n, raw.strip()))
with pool.ThreadPoolExecutor(6) as crew:
    found = list(crew.map(lambda j: find(j[4].rstrip("*-")), jobs))
plays, missing = [], []
for (weekday, start, what, n, raw), hit in zip(jobs, found):
    if not hit:
        missing.append(raw)
        continue
    plays.append({"weekday": weekday, "start": start, "what": what, "position": n, "liked": raw.endswith("*"), "skipped": raw.endswith("-"), "track": hit})
json.dump(plays, sys.stdout, ensure_ascii=False, indent=1)
print(len(plays), "songs,", "missing:", missing, file=sys.stderr)
