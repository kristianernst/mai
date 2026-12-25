"""Freeze disjoint names and requests before inspecting any transcripts."""
import hashlib
import json
import random
from pathlib import Path

OUT = Path("work")
HERE = Path(__file__).parent
ARTISTS = """
Khruangbin|Kroong bin
Röyksopp|Royksopp
Sigur Rós|Seegur Rose
MØ|Møh
Rasmus Seebach
Nik & Jay|Nick and Jay
Fela Kuti
Rosalía
deadmau5|dead mouse
CHVRCHES|churches
Sade|Shah day
INXS|in excess
The The
Björk
Lukas Graham
Kim Larsen
Gilli
Medina
Tobias Rahim
Dizzy Mizz Lizzy
Agnes Obel
Aqua
Volbeat
Andreas Odbjerg
Kashmir
Lykke Li
Kylie Minogue
Dua Lipa
Billie Eilish
Daft Punk
Beyoncé
The Weeknd|the weekend
Burna Boy
Nina Simone
Joni Mitchell
Kendrick Lamar
Kavinsky
Bon Iver|bone ee vair
Hozier|hoh zier
SZA|sizza
alt-J|alt jay
MGMT|M G M T
AC/DC|A C D C
A Tribe Called Quest
Tyler, The Creator
The Beatles
Miles Davis
Pink Floyd
Taylor Swift
Radiohead
Arctic Monkeys
Fleetwood Mac
Søren Huss
Jada
Massive Attack
Led Zeppelin
The Rolling Stones
Gorillaz
Thom Yorke
Jamiroquai
Aphex Twin
Lana Del Rey
Stevie Wonder
Adele
"""
SONGS = """
Dreams
Yellow
Flowers
Blue Monday
Smooth Operator
Instant Crush
Nightcall
Wonderwall
Stay
Every Breath You Take
Hotel California
Enjoy the Silence
Let It Be
Rolling in the Deep
The Chain
Watermelon Sugar
Purple Rain
Crazy
Bad Guy
Running Up That Hill
Love Story
Fast Car
Good Luck Babe
Houdini
Midt om natten
Langebro
Du er
Kvinde min
Natteravn
Stupid Man
Den jeg elsker
Papirsklip
"""
# A single fictional queue, favourites and past plays. No per-request oracle.
PROFILE = """
Kavinsky|Nightcall
Agnes Obel|Riverside
Björk|Jóga
Dua Lipa|Houdini
Khruangbin|Maria También
Rasmus Seebach|Natteravn
Nina Simone|Sinnerman
Sade|Smooth Operator
Fleetwood Mac|Dreams
CHVRCHES|The Mother We Share
The Weeknd|Blinding Lights
Kim Larsen|Papirsklip
Daft Punk|Instant Crush
MØ|Final Song
Rosalía|Despechá
Röyksopp|Eple
Adele|Rolling in the Deep
Bon Iver|Holocene
Kendrick Lamar|Alright
Nik & Jay|Boing
Radiohead|Karma Police
Pink Floyd|Time
Søren Huss|Et hav af udstrakte hænder
Jamiroquai|Virtual Insanity
Prince|Purple Rain
TLC|Waterfalls
Coldplay|Yellow
Beach House|Space Song
New Order|Blue Monday
Gasolin'|Langebro
"""
# Include near-misses and titles which are ordinary words.
NEGATIVE = {
    "en": """something for the beach|make it slower|turn it down|play my mix|play that again|no I said slower|play something fresh|play in the kitchen|give me a beat|something like this|play some more|who sings this|what is this song|play the next song|play some jazz|put on something for dinner|skip this|play the last one|play some house|queue it next|play the best of the eighties|play it louder|give me something new|I like this song|play it on repeat|play my favourites|no I said faster|talk less please|play the remix|something quiet|play something to dance to|play some funk|start the music|something like that but softer|a song for my mum|play some heavy metal|play it from the start|play a song for a rainy day|a little more bass|play something by the same band|more like this please|play some deep house|play the original|who sings that song|play more of this|play less pop|something to wake me up|play a little soul|play some music for the road|shuffle the queue|play music from Denmark|no more of this|play something in Danish|tell me a joke|play a happy song|play the radio|something for a long drive|play a different song|play something mellow|play some rock|play some country|play that song next|no I said quieter|play five songs|play something romantic|play the first track|what was that|play a party mix|something for the weekend please|play songs from the nineties|play a bit of piano|play something with a fast beat""",
    "da": """spil noget pop|noget til stranden|skru op|skru ned|spil noget roligt|spil min musik|nej jeg sagde langsommere|hvem synger det her|spil noget andet|noget med guitar|spil den igen|kan vi få noget jazz|spil noget til festen|lidt mere fart|spil noget for børn|næste sang|hvad hedder sangen|spil dansk musik|spil noget med klaver|spil den sidste|spil noget fra halvfemserne|spil noget med mere bas|sæt musik på|noget til madlavning|jeg kan lide den her|noget som det her|spil en sang mere|spil rock|nej jeg sagde højere|spil lidt stille musik|noget til bilen|spil noget fra i går|skift sang|spil mere af det her|spil noget vi kan danse til|spil noget glad musik"""
}
FRAMES = {
    "artist": {"en": ["play", "something like", "no, I said", "play something by", "more by", "put on"],
               "da": ["spil", "noget med", "spil noget med", "nej, jeg sagde"]},
    "song": {"en": ["play", "who sings", "no, I said", "queue", "play the song"],
             "da": ["spil", "hvem synger", "spil sangen", "nej, jeg sagde"]}
}

def rows():
    rng = random.Random(23122026)
    groups = [[], []]
    for kind, source in [("artist", ARTISTS), ("song", SONGS)]:
        names = source.strip().splitlines()
        rng.shuffle(names)
        for i, line in enumerate(names):
            name, *reading = line.split("|")
            groups[i % 2].append((kind, name, (reading or [name])[0], None))
    for language, source in NEGATIVE.items():
        phrases = source.split("|")
        rng.shuffle(phrases)
        for i, phrase in enumerate(phrases):
            groups[i % 2].append(("control", "", phrase, language))
    for split, group in zip(["open", "hidden"], groups):
        result = []
        for i, (kind, name, speech, fixed) in enumerate(group):
            for j in range(4):
                language = fixed or ("da" if (i + j) % 3 == 0 else "en")
                prefix = "" if fixed else rng.choice(FRAMES[kind][language]) + " "
                speaker = (i + j) % 4
                voice = (["Sara", "es-da", "Sara", "Sara"] if language == "da"
                         else ["Samantha", "Daniel", "es-en", "Karen"])[speaker]
                result.append(dict(kind=kind, name=name, text=prefix+speech, lang=language,
                                   rate=[145, 172, 198, 218][(i + 3*j) % 4], voice=voice,
                                   mix=["clean", "clean", "room", ("music" if i%2 else "chatter")][j]))
        rng.shuffle(result)
        for i, row in enumerate(result):
            row["id"] = f"{split}-{i:03}"
        yield split, result

if __name__ == "__main__":
    for split, data in rows():
        assert len(data) == 408 and sum(not row["name"] for row in data) == 216
        raw = json.dumps(data, ensure_ascii=False, indent=1).encode()
        (OUT / f"{split}.json").write_bytes(raw)
        print(hashlib.sha256(raw).hexdigest(), f" work/{split}.json")
    (OUT / "profile.tsv").write_text(PROFILE.strip().replace("|", "\t")+"\n")
