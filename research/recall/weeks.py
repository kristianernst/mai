"""Original fictional histories. No accounts, media, downloads or human data.
Usage: python3 weeks.py > weeks.json
"""
import datetime as dt
import json
import random

# Noon Wednesday 23 Dec 2026 in Copenhagen. Offsets from previous Monday.
base = dt.datetime(2026, 12, 14, tzinfo=dt.timezone(dt.timedelta(hours=1)))
styles = [
    ('pop', 'bright', 'vocals', .57, .72),
    ('soul', 'warm', 'vocals', .4, .55),
    ('jazz', 'calm', 'piano', .42, .32),
    ('folk', 'wistful', 'acoustic', .35, .37),
    ('house', 'playful', 'electronic', .74, .82),
    ('rock', 'dark', 'guitar', .6, .86),
    ('indie pop', 'bright', 'guitar', .58, .67),
    ('hip hop', 'dark', 'vocals', .45, .68),
    ('ambient', 'calm', 'electronic', .2, .22),
    ('disco', 'playful', 'brass', .72, .85),
    ('funk', 'warm', 'bass', .65, .71),
    ('blues', 'wistful', 'guitar', .37, .44),
]
# A week remembered in scenes. Most other choices come from a changing pool
# of regulars and discoveries, independent of the question.
special = [
    ('Paper Kites', 'Ember Row', 'soul|pop', 'warm', 'vocals', .51, .55),
    ('Watermark', 'Juniper Isles', 'folk', 'calm', 'piano', .18, .2),
    ('Orbit', 'Velvet Transit', 'house', 'playful', 'electronic', .84, .89),
    ('Blue Hour', 'Nella Vale', 'jazz', 'wistful', 'brass', .38, .4),
    ('Sundial', 'Bramble City', 'rock', 'dark', 'guitar', .72, .94),
    ('Glass Harbour', 'Atlas Avenue', 'ambient', 'calm', 'instrumental', .25, .16),
    ('Polaroid', 'April Pilot', 'disco', 'bright', 'brass', .71, .8),
    ('Backyard', 'Cloud Quarry', 'indie pop', 'warm', 'acoustic', .48, .54),
    ('Signal Fire', 'Linen Parade', 'funk', 'playful', 'bass', .68, .85),
    ('Kobber', 'Vild Silke', 'pop', 'wistful', 'piano', .29, .41),
    ('Passenger', 'Metro Ferry', 'hip hop', 'dark', 'vocals', .51, .69),
    ('Open Road', 'Violet Cabin', 'blues', 'warm', 'guitar', .42, .37)
]

def profile(seed):
    rng = random.Random(seed)
    library = special.copy()
    for i in range(150):
        genre, feel, sound, pace, energy = rng.choice(styles)
        title = rng.choice('Short Quiet Wild Broken Little Falling Cold Thin Yellow Purple'.split())
        title += ' ' + rng.choice('Light Train Waltz Wind Run Heart Lines Fields Rain Letters Dreams'.split())
        artist = rng.choice('Seabird Mango Pine Canyon October Border Cedar Copper Fox Willow'.split())
        artist += ' ' + rng.choice('Lane Band Dawn Sound District Place Street Club Peak Bay'.split())
        library.append((title, artist, genre if rng.random() > .15 else '',
                        feel if rng.random() > .3 else '', sound if rng.random() > .4 else '',
                        pace if rng.random() > .25 else None, energy if rng.random() > .25 else None))
    # (day, first/second set, position, song, event). Sessions vary in length.
    scenes = [(0,0,3,5,''), (0,1,2,2,'request'), (1,1,3,0,''), (1,1,4,0,'heart'),
              (2,0,2,7,'request'), (2,1,1,10,'skip'), (3,1,2,11,''), (3,1,3,3,'heart'),
              (3,1,4,8,''), (4,0,2,0,'request'), (4,1,4,4,'heart'), (5,0,1,9,''),
              (5,1,1,6,'heart'), (5,1,2,2,''), (6,0,3,7,''), (6,1,4,6,'request'),
              (7,0,4,8,'heart'), (7,1,2,10,'request'), (8,0,2,11,'skip'),
              (8,1,2,1,'heart'), (8,1,3,9,''), (9,0,0,3,'')]
    fixed = {(day, s, pos):(song,event) for day, s, pos, song, event in scenes}
    plays = []
    hearts = set()
    for day in range(-4, 10):
        for s in range(1 if day == 9 else 2):
            start = base + dt.timedelta(days=day, hours=(rng.randrange(7,10) if not s else rng.randrange(18,22)))
            for pos in range(rng.randint(6,13)):
                song = rng.randrange(12, 48 if rng.random()<.45 else len(library))
                event = rng.choices(['','heart','skip','request'],[78,3,13,6])[0]
                if song in hearts and event == 'heart': event = ''
                song,event = fixed.get((day,s,pos),(song,event))
                if event == 'heart': hearts.add(song)
                heard = rng.randrange(4,26) if event == 'skip' else rng.randrange(151,221)
                plays.append([int(start.timestamp()),day*2+s+9,pos,song,event,heard])
                start += dt.timedelta(seconds=heard+1)
    return dict(library=library,plays=plays)

def generate():
    lines = open('questions.tsv').read().splitlines()
    questions = [line.split('\t') for line in lines if line and not line.startswith('#')]
    assert len({q for lang,expected,q in questions}) == len(questions)
    assert sum(expected=='-' for _,expected,_ in questions)>=30
    assert sum(expected!='-' for _,expected,_ in questions)>=100
    profiles = [profile(i+142) for i in range(12)]
    return dict(now=int((base+dt.timedelta(days=9,hours=12)).timestamp()),
                profiles=profiles,questions=[(i%12,*row) for i,row in enumerate(questions)])

if __name__ == '__main__': print(json.dumps(generate(),ensure_ascii=False))
