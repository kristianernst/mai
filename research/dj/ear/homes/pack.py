"""Pack a pinned reduction into a mapped directory of names and a stream of ranked styles."""

import gzip
import json
import struct
import sys
from collections import Counter

import styles as music
from collect import BASE, HERE, ROOT, profiles
from geography import adjectives, groups


def families(t):
    return {"new beat", "electronic"} if t == "new beat" else music.ancestors(t)


def tags(k, direct, works=None, uncommon=frozenset()):
    # Filter offhand associations. For a profile, trust the strongest existing
    # grades before applying Wikidata genre labels. Do not treat neighbours as parents.
    grades = profiles.get(k, [None, {}])[1]
    direct = set(direct)
    strong = {s for s, g in grades.items() if g == 3}
    medium = {s for s, g in grades.items() if g == 2}
    strongest = strong or medium
    if not grades and works is not None and len(direct) > max(3, works):
        # A long list of uncorroborated labels on a guest or member need not
        # describe what they release under their own name.
        if not set.intersection(*(families(t) for t in direct)):
            return []
    if direct:
        concordance = set().union(*(families(t) for t in direct))
        if strong:
            # One broad genre credit on a celebrity's page is weak evidence when
            # we have a substantial release catalogue in other styles.
            confirmed = set().union(*(families(t) for t in grades))
            retained = strong | (direct & confirmed)
            if len(direct) == 1 and len(grades) <= 2:
                retained.update(direct)
            if len(direct) <= 5:
                retained.update(direct & uncommon)
            if "eurodance" in direct and "house" not in concordance:
                retained.discard("euro house")
        else:
            retained = set(direct)
        retained.update(t for t in medium if t in concordance)
    else:
        retained = strongest
    # Generic release labels cover whole record-store shelves. A black metal
    # recording tagged simply "Rock" does not independently establish a rock act.
    evidence = set().union(*(families(t) for t in direct | strong | medium))
    if "metal" in evidence and "rock" not in direct:
        retained.discard("rock")
    # Store only the leaf styles. Families come from the same table as the ear.
    for t in list(retained):
        retained.difference_update(families(t) - {t})
    return sorted(retained)


def origins(iso):
    return sorted({adjectives[c] for c in iso} | {n for n, members in groups.items() if set(iso) & members})


def rows(evidence):
    ranked = []
    # Narrow genres are often absent from release tags. Let a direct statement
    # supply them for an artist with a focused genre list.
    frequency = Counter(t for r in evidence.values() for t in r[5])
    uncommon = {t for t, n in frequency.items() if n * 400 <= len(evidence)}
    for k, (a, q, n, iso, path, genres, works) in evidence.items():
        styles = tags(k, genres, works, uncommon)
        if k not in profiles and not styles and n < 12 and "FO" not in iso:
            continue
        # Square the score to avoid floating-point tie breaks. Sitelinks measure
        # recognition, while P175 credits distinguish musicians from famous guests.
        score = n * n * (1 + works)
        ranked.append([k, a, score, iso, origins(iso), styles, q, path])
    ranked.sort(key=lambda t: (-t[2], t[0]))
    return ranked


def choose(ranked):
    # Preserve the ear's profile coverage. Cap the extra tail separately in each
    # market so the largest countries do not crowd out less populous countries.
    count = Counter()
    for r in ranked:
        k, a, n, iso, labels, styles, q, path = r
        extra = k not in profiles
        if extra:
            if all(count[c] >= 550 for c in iso):
                continue
            count.update(iso)
        yield r


def pack(ranked):
    names = bytearray()
    directory = bytearray()
    ranks = bytearray()
    regions = sorted({",".join(r[4]) for r in ranked})
    genre_counts = Counter(t for r in ranked for t in r[5])
    genre_names = sorted(genre_counts, key=lambda t: (-genre_counts[t], t))
    labels = ("|".join(regions) + "\n" + "|".join(genre_names)).encode()
    assert len(regions) <= 4096 and len(genre_names) <= 382
    pos = {}
    for i, (k, a, n, iso, found, styles, q, path) in enumerate(sorted(ranked)):
        pos[k] = i
        assert len(names) < 1 << 20
        directory.extend(struct.pack("<I", regions.index(",".join(found)) << 20 | len(names)))
        names.extend(a.encode())
    directory.extend(struct.pack("<I", len(names)))
    for k, a, n, iso, found, styles, q, path in ranked:
        ranks.extend(struct.pack("<H", pos[k]))
        # Codes 1...126 are common styles. 127 escapes the next byte. The high bit ends a row.
        for j, t in enumerate(styles or [None]):
            code = genre_names.index(t) + 1 if t else 0
            ranks.append(min(127, code) | (128 if j + 1 >= len(styles) else 0))
            if code >= 127:
                ranks.append(code - 127)
    data = b"JH01" + struct.pack("<HH", len(pos), len(labels)) + labels + directory + names + ranks
    print(
        len(pos),
        "names",
        len(names),
        "index",
        len(directory),
        "labels",
        len(labels),
        "ranks",
        len(ranks),
        "total",
        len(data),
    )
    return data


if __name__ == "__main__":
    evidence = json.loads(
        gzip.decompress((BASE / "evidence.gz" if "fresh" in sys.argv else HERE / "evidence.gz").read_bytes())
    )
    ranked = list(choose(rows(evidence)))
    data = pack(ranked)
    print(
        "known profiles",
        sum(r[0] in profiles for r in ranked),
        "two countries",
        sum(len(r[3]) > 1 for r in ranked),
    )
    assert len(data) <= 352000
    (BASE / "ranked.json").write_text(json.dumps(ranked, ensure_ascii=False))
    (ROOT / "Mai/Resources/Songs/ArtistHomes.bin").write_bytes(data)
