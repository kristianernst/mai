# Can songs from one request be combined to end on a chosen minute?
# Asks the guest bridge for song lengths, general words only, then adds them up exactly.
import concurrent.futures as cf, json, random, statistics as st, urllib.parse, urllib.request

KINDS = ["mellow soul", "acoustic soul", "neo soul", "soul classics 70s", "instrumental focus electronic", "ambient piano",
         "deep focus electronic", "minimal techno", "disco house", "disco classics", "upbeat pop", "dance pop 2000s", "jazz standards",
         "bossa nova", "indie folk", "dansk pop", "80s hits", "90s hip hop", "italian classics", "french house"]

def lengths(kind):
    try:
        url = "http://127.0.0.1:18765/search?limit=15&q=" + urllib.parse.quote(kind)
        tracks = json.load(urllib.request.urlopen(url, timeout=25))["tracks"]
    except OSError:
        return []
    return sorted({t["id"]: round(t["duration_seconds"]) for t in tracks if 90 <= (t.get("duration_seconds") or 0) <= 660}.values())

def miss(songs, target):
    sums = {0}
    for song in songs: sums |= {s + song for s in sums if s + song <= target + 120}
    return min(abs(target - s) for s in sums if s)

with cf.ThreadPoolExecutor(4) as pool: found = [s for s in pool.map(lengths, KINDS) if len(s) >= 7]
print(len(found), "kinds of music,", sum(map(len, found)), "songs")
dice = random.Random(7)
print("minutes | median miss | worst | within 20 s | with only 8 songs, within 20 s")
for minutes in (5, 8, 9, 11, 15, 20, 25, 30, 45):
    full = [miss(s, minutes * 60) for s in found]
    few = [miss(dice.sample(s, min(8, len(s))), minutes * 60) for s in found for _ in range(20)]
    print(f"{minutes:7d} | {st.median(full):9.0f} s | {max(full):3d} s | {sum(m <= 20 for m in full)} of {len(full)} | {100 * sum(m <= 20 for m in few) / len(few):.0f}%")
