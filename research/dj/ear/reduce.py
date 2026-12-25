"""Reproducible offline packing. The reduced data and pinned source references live next to this file."""

from collections import Counter, defaultdict
from functools import lru_cache
import gzip, html, json, math, re, sys, unicodedata
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(ROOT / "tools/songs"))
import genre
from build import read, normalize

LIBRARY = genre.read_table(ROOT / "Mai/Resources/Songs/SongLibrary.bin")
BASE = Path("base")


def items(s):
    return [v for v in s.split(",") if v]


def fold(s):
    return " ".join(re.findall(r"[^\W_]+", unicodedata.normalize("NFKC", s.casefold()).replace("'", "")))


styles, mapping, aliases = {}, {}, {}
for line in (HERE / "styles.psv").read_text().splitlines():
    if not line or line.startswith("#"):
        continue
    name, parents, near, traits, other, extra = (line.split("|") + [""] * 5)[:6]
    for key in [name] + items(other):
        assert aliases.setdefault(fold(key), name) == name, (key, name, aliases.get(fold(key)))
    for key in [name] + items(other) + items(extra):
        mapping[fold(key)] = name
    styles[name] = (items(parents), items(near), items(traits), items(other))
for name, (parents, near, *_) in styles.items():
    assert not (set(parents + near) - styles.keys()), (name, set(parents + near) - styles.keys())
    assert name not in parents + near


@lru_cache(None)
def ancestors(name):
    return {name}.union(*(ancestors(n) for n in styles[name][0]))


def expanded(tags):
    return set().union(*(ancestors(t) for t in tags))


# These terms describe different things on records than in DJ requests.
mapping.update(
    {
        "lo fi": "lo-fi rock",
        "lo fi music": "lo-fi rock",
        "hip hop": "hip hop",
        "metal": "metal",
        "rock music": "rock",
        "stage screen": "soundtrack",
        "electronic": "electronic",
        "funk soul": "",
        "classical": "classical",
        "hip hop culture": "",
        "punk": "punk rock",
        "thrash": "thrash metal",
        "bop": "bebop",
        "drum n bass": "drum and bass",
        "prog rock": "progressive rock",
        "reggae pop": "reggae",
        "goth rock": "gothic rock",
        "p funk": "p funk",
        "lo fi hip hop": "lo-fi",
    }
)


@lru_cache(8192)
def source_tag(s):
    return mapping.get(fold(s), "")


@lru_cache(16384)
def release_styles(raw, genres):
    tags = set(raw.split("|"))
    groups = set(genres.split("|"))
    result = {source_tag(t) for t in tags | groups} - {""}
    if "Hip Hop" in groups:
        if "Instrumental" in tags:
            result.add("instrumental hip hop")
            if "Jazzy Hip-Hop" in tags:
                result.add("jazzhop")
            if "Downtempo" in tags or "Jazzy Hip-Hop" in tags:
                result.add("chillhop")
            if "Ambient" in tags:
                result.add("ambient hip hop")
            if "Lo-Fi" in tags:
                result.add("lo-fi")
        elif "Jazzy Hip-Hop" in tags:
            result.add("jazz rap")
    if "Lo-Fi" in tags:
        if "Rock" not in groups:
            result.discard("lo-fi rock")
        if "House" in tags:
            result.add("lo-fi house")
    if "Hardcore" in tags:
        if "Rock" in groups:
            result.add("hardcore punk")
        elif "Electronic" in groups:
            result.add("hardcore techno")
    if "Ambient" in tags and "Techno" in tags:
        result.add("ambient techno")
    if "Drum n Bass" in tags and "Ambient" in tags:
        result.add("atmospheric drum and bass")
    if "House" in tags and "Disco" in tags:
        result.add("disco house")
    if "House" in tags and "Funk" in tags:
        result.add("funky house")
    if "House" in tags and "Soul" in tags:
        result.add("soulful house")
    if "Synthwave" in tags and "Synth-pop" in tags:
        result.add("retrowave")
    if "Acid" in tags and "Techno" in tags:
        result.add("acid techno")
    if "Industrial" in tags and "Techno" in tags:
        result.add("industrial techno")
    if "Jazz" in groups and "Vocal" in tags:
        result.add("vocal jazz")
    return tuple(sorted(result))


def norm(pairs):
    return normalize(
        (p for p in set(pairs) if all(0 < len(x) <= 160 and not re.search(r"[\x00-\x1f]", x) for x in p)),
        BASE / "normalize",
    )


def wiki():
    raw = list(read("catalogue.jsonl.gz"))
    keys = norm((r[3], r[4]) for r in raw)
    songs = defaultdict(set)
    artists = defaultdict(dict)
    for q, n, work, a, t, g, date, lang, artistDate in raw:
        k = keys.get((a, t))
        tag = source_tag(g)
        if not tag or k not in LIBRARY or not date.isdigit() or str(int(date)) != LIBRARY[k][0]:
            continue
        if work and artistDate != date:
            continue
        songs[k].add(tag)
        artists[a][(tag, q)] = min(60, n) if n != 500 else 3
    return songs, artists


def fields(filename):
    with open(BASE / filename) as f:
        for line in f:
            yield line.rstrip("\n").split("\t")


def save(name, value):
    b = json.dumps(value, ensure_ascii=False, sort_keys=(name != "seeds.gz"), separators=(",", ":")).encode()
    (BASE / name).write_bytes(gzip.compress(b, mtime=0))


def load(name):
    return json.loads(gzip.decompress((BASE / name).read_bytes()))


def prepare():
    songs, artists = wiki()
    for path in sorted((BASE / "extra").glob("*.json")):
        for r in json.loads(path.read_text()):
            tag = {"retro": "retrowave"}.get(r["name"], r["name"])
            artists[r["artist"]][tag, r["a"].split("/")[-1]] = min(90, int(r["n"])) * 2
    count, first, total, discname = {}, {}, Counter(), {}
    # Drop artists with few releases unless there is independent evidence.
    for mid, rid, aid, a, y, t, g, s in fields("masters.tsv"):
        total[aid] += 1
        discname[aid] = a
    ids = defaultdict(list)
    for aid, a in discname.items():
        ids[a.casefold()].append(aid)
    primary = {
        max(candidates, key=lambda x: total[x])
        for candidates in ids.values()
        if len(candidates) == 1
        or sorted((total[i] for i in candidates), reverse=True)[0]
        >= 3 * sorted((total[i] for i in candidates), reverse=True)[1]
    }
    special = {
        "jinsang",
        "saib.",
        "eevee",
        "tomppabeats",
        "kudasai",
        "idealism",
        "kupla",
        "sleepy fish",
        "nujabes",
        "birocratic",
        "j dilla",
        "potsu",
        "joe hisaishi",
    }
    for mid, rid, aid, a, y, t, g, s in fields("masters.tsv"):
        if (aid not in primary and a.lower() not in special) or (
            total[aid] < 3 and a not in artists and a.lower() not in special
        ):
            continue
        for tag in release_styles(s, g):
            if tag not in styles:
                raise ValueError(tag)
            if tag not in count:
                count[tag] = Counter()
                first[tag] = {}
            count[tag][aid] += 1
            first[tag].setdefault(aid, mid)
    votes = defaultdict(lambda: defaultdict(dict))
    source = defaultdict(dict)
    byname = {a.casefold(): a for a in artists}
    for tag, counts in count.items():
        for aid, n in counts.items():
            a = discname[aid]
            a = byname.get(a.casefold(), a)
            if n < 2 and a not in artists and a.lower() not in special:
                continue
            if (n, total[aid]) > tuple(votes[a][tag].get("d", [0, 0])):
                votes[a][tag]["d"] = [n, total[aid]]
                source[a][tag] = "M" + first[tag][aid]
    for a, items in artists.items():
        for (tag, q), n in items.items():
            v = votes[a][tag]
            v["w"] = v.get("w", 0) + n
            if n > v.get("best", -1):
                v["best"] = n
                source[a][tag] = q

    def score(v):
        n, total = v.get("d", [0, 1])
        return (n / (total + 4)) ** 0.6 * math.log(1 + n) + math.log1p(v.get("w", 0)) * 0.71

    top = defaultdict(list)
    for a, tags in votes.items():
        for tag, v in tags.items():
            top[tag].append((round(score(v), 6), a))
    for tag in styles:
        top[tag].sort(key=lambda x: (-x[0], x[1]))
        print(tag, ":", ", ".join(a for _, a in top[tag][:7]))
    chosen = (
        {a for lst in top.values() for _, a in lst[:30]}
        | set(artists)
        | {a for a in votes if a.lower() in special}
    )
    save(
        "candidates.gz",
        {a: {k: [v, source[a][k]] for k, v in tags.items()} for a, tags in votes.items() if a in chosen},
    )
    save("top.gz", dict((t, lst[:80]) for t, lst in top.items()))
    save("wiki.gz", {k: sorted(v) for k, v in songs.items()})
    print("chosen", len(chosen), len(songs))


def make_profiles():
    tags = load("candidates.gz")
    top = load("top.gz")
    prefs = {
        n: p.split("~")
        for n, p in [
            s.split("|")
            for s in (HERE / "preferences.psv").read_text().splitlines()
            if s and not s.startswith("#")
        ]
    }
    # Pianist credits identify performers to search for. They cannot establish a solo arrangement.
    for source, groups in [("piano", ["piano", "solo piano"]), ("juju", ["jùjú"])]:
        facts = json.loads((BASE / (source + ".json")).read_text())
        for name in groups:
            for a in prefs[name]:
                row = next(r for r in facts if r["artist"] == a)
                tags.setdefault(a, {})[name] = [{"instrument": source == "piano"}, row["a"].split("/")[-1]]
    for a in prefs["acoustic soul"]:
        data = tags[a]
        data["acoustic soul"] = [{}, data["acoustic"][1] + " + " + data["soul"][1]]
    # Scene terms do not all have their own Discogs tag. Require independent musical evidence.
    for a, d in tags.items():
        if a in prefs["lo-fi"] and "instrumental hip hop" in d and ("chillhop" in d or "lo-fi" in d):
            d.setdefault("lo-fi", d.get("chillhop", d["instrumental hip hop"]))
        if a in prefs["uk drill"] and "drill" in d:
            d.setdefault("uk drill", d["drill"])
    seeds = {}
    for name in styles:
        order = prefs.get(name, []) + [a for _, a in top.get(name, [])]
        selected = {}
        for a in order:
            data = tags.get(a, {})
            supported = sorted((t for t in data if name in ancestors(t)), key=lambda t: (t != name, t))
            if not supported or any(c in a for c in "|\n\t"):
                if a in prefs.get(name, []):
                    print("no support:", name, a)
                continue
            if len(selected) >= 6 or (len(selected) >= 3 and name in prefs and a not in prefs[name]):
                break
            if fold(a) in {fold(x) for x in selected}:
                continue
            t = supported[0]
            selected[a] = (t, data[t][1])
        if not selected:
            raise ValueError(name)
        seeds[name] = selected
    save("seeds.gz", seeds)
    artists = defaultdict(set)
    for name, aa in seeds.items():
        for a in aa:
            artists[a].add(name)
    keys = norm((a, "example") for a in tags)
    profiles = {}
    for a, items in tags.items():
        key = keys.get((a, "example"), "").split("|")[0]
        if len(key) < 2:
            continue
        row = {}
        for t, (v, ref) in items.items():
            n, m = v.get("d", [0, 0])
            share = (n + 1) / (m + 4) if n >= 2 else 0
            kind = 3 if share >= 0.6 else 2 if share >= 0.28 else 1 if share >= 0.13 else 0
            # Knowing an instrument alone cannot rule out a genre or assert the absence of a singer.
            if v.get("instrument"):
                kind = 1
            elif t in artists[a]:
                kind = max(kind, 2)
            elif v.get("w", 0) > v.get("best", 0) or v.get("best", 0) >= 40 and not m:
                kind = max(kind, 1)
            if kind:
                row[t] = kind
        if not row:
            continue
        if key in profiles and a not in artists and len(profiles[key][1]) >= len(row):
            continue
        profiles[key] = [a, row]
    save("profiles.gz", profiles)
    print("artist profiles", len(profiles), len(seeds))


def simple(s):
    return "".join(c for c in unicodedata.normalize("NFD", s.casefold()) if c.isalnum())


def prepare_songs():
    profiles, seeds = load("profiles.gz"), load("seeds.gz")
    wiki = load("wiki.gz")
    acts = {simple(k.split("|")[0]) for k in LIBRARY}
    lead = {simple(a) for group in seeds.values() for a in list(group)[:4]}
    focus = {
        simple(a)
        for s in (
            "lo-fi",
            "chillhop",
            "jazzhop",
            "liquid drum and bass",
            "boom bap",
            "melodic techno",
            "hard rock",
            "bebop",
            "drill",
            "thrash metal",
            "yacht rock",
            "southern rock",
        )
        for a in seeds[s]
    }
    # A release marked instrumental may still have a singer or MC on individual tracks.
    # Include mixed beat catalogues even when none of their artists are among the first seeds.
    lead |= {simple(a) for a, r in profiles.values() if r.get("instrumental hip hop", 0) >= 2}
    lead |= focus
    ids = defaultdict(Counter)
    releases = {}
    searchable = acts | lead
    targets = {(simple(a), simple(t)) for a, t in (k.split("|") for k in LIBRARY)}
    for mid, rid, aid, a, y, t, g, s in fields("masters.tsv"):
        short = simple(a)
        if short not in searchable:
            continue
        ids[short][aid] += 1
        if not (tags := release_styles(s, g)) or int(y) < 1900:
            continue
        if re.search(
            r"\b(?:live|karaoke|tribute|remixes|greatest hits|best of|bootleg|unplugged)\b", t, re.I
        ):
            continue
        releases[rid] = (a, short, aid, int(y), simple(t), tags, "Instrumental" in s.split("|"))
    active = {
        n.most_common(1)[0][0]: a
        for a, n in ids.items()
        if len(n) == 1 or n.most_common(2)[0][1] >= 3 * n.most_common(2)[1][1]
    }
    print("releases", len(releases), "acts", len(active), flush=True)
    records = defaultdict(list)
    candidates = Counter()
    for rid, title, vocal in fields("credited.tsv"):
        if rid not in releases:
            continue
        a, short, aid, y, original, tags, inst = releases[rid]
        if aid not in active:
            continue
        title = html.unescape(title)
        stripped = simple(title)
        if not stripped or stripped in ("intro", "interlude", "outro", "untitled", "track1"):
            continue
        if (short, stripped) not in targets:
            if short not in lead or candidates[short] >= (340 if short in focus else 68):
                continue
            if short not in focus and stripped != original and vocal == "0" and not inst:
                continue
            candidates[short] += 1
        records[a, title].append([int(stripped == original), y, int(vocal), int(inst), tags, rid])
    print("discogs pairs", len(records), flush=True)
    keys = norm(records)
    bykey = defaultdict(list)
    for p, v in records.items():
        if k := keys.get(p):
            bykey[k].extend(v)
    joined = {}
    for k, data in bykey.items():
        if k in LIBRARY and LIBRARY[k][0]:
            data = [r for r in data if abs(int(LIBRARY[k][0]) - r[1]) <= 1]
        if not data:
            continue
        if max(x[1] for x in data) - min(x[1] for x in data) > 2:
            continue
        if any(x[0] for x in data):
            data = [x for x in data if x[0]]
        tags = set.intersection(*(set(x[4]) for x in data))
        if not tags:
            continue
        tags = {t for t in tags if not any(t in ancestors(o) and t != o for o in tags)}
        joined[k] = [
            sorted(tags),
            int(any(x[2] for x in data)),
            int(all(x[3] for x in data)),
            data[0][0],
            data[0][5],
        ]
    print(
        "discogs singles, albums, overlap",
        sum(x[3] for x in joined.values()),
        len(joined),
        len(wiki.keys() & joined.keys()),
        flush=True,
    )
    if "--reuse-compilations" in sys.argv:
        votes = load("comp.gz")
    else:
        comp = defaultdict(lambda: defaultdict(set))
        lookup = {(simple(a), simple(t)): k for k in wiki for a, t in [k.split("|")]}

        @lru_cache(maxsize=256)
        def tagged(title):
            words = fold(html.unescape(title)).split()
            labels = set()
            for i in range(len(words)):
                for length in range(1, min(6, len(words) - i) + 1):
                    if name := aliases.get(" ".join(words[i : i + length])):
                        labels.add(name)
            return labels

        for rid, t, aid, name in fields("comps.tsv"):
            if aid not in active:
                continue
            k = lookup.get((active[aid], simple(html.unescape(name))))
            if not k:
                continue
            for tag in tagged(t):
                comp[k][tag].add(fold(t))
        votes = {k: {t: min(len(ids), 2) for t, ids in tags.items()} for k, tags in comp.items()}
    print("compilation pairs", len(votes), flush=True)
    ref = defaultdict(set)
    for which in ["words", "instrumental", "no_language"]:
        pairs = [(r["artist"], r["title"]) for r in json.loads((BASE / (which + ".json")).read_text())]
        for k in norm(pairs).values():
            if k and (k in LIBRARY or k in joined):
                ref[k].add(int(which == "words"))
    voice = {k: next(iter(v)) for k, v in ref.items() if len(v) == 1}
    print("voice", Counter(voice.values()))
    save("joined.gz", joined)
    save("comp.gz", votes)
    save("voices.gz", voice)


if __name__ == "__main__":
    stages = {"prepare": prepare, "profiles": make_profiles, "songs": prepare_songs}
    if len(sys.argv) < 2 or sys.argv[1] not in stages:
        sys.exit("Choose prepare, profiles or songs.")
    stages[sys.argv[1]]()
