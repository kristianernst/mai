"""Fit and report per-signal models. Imports the local reduction stage without shadowing tools/songs/build."""

from reduce import HERE, BASE, LIBRARY, styles, ancestors, expanded, fold, genre, norm, load, simple
from collections import Counter
import hashlib, gzip, json
import pack
import numpy as np

TAGS = list(styles)
INDEX = {n: i for i, n in enumerate(TAGS)}


def hashcode(s):
    return int.from_bytes(hashlib.sha256(("ear-v1|" + s).encode()).digest()[:8], "little")


def challenge(keys_needed=True):
    labels = []
    for line in (HERE / "challenge.psv").read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        a, lang, style, vocal, titles = line.split("|")
        for t in titles.split("~"):
            labels.append((a, t, lang, style, int(vocal)))
    keys = norm((a, t) for a, t, *_ in labels) if keys_needed else {}
    return [(keys.get((a, t), ""), a, t, lang, style, vocal) for a, t, lang, style, vocal in labels]


def fit(inputs, balance=False):
    # Regularized logistic regression. No tuning on evaluation labels.
    x = np.array([v for v, y in inputs], dtype=float)
    y = np.array([y for v, y in inputs], dtype=float)
    weights = np.ones(len(y))
    if balance:
        weights = np.where(y == 1, 0.5 / y.mean(), 0.5 / (1 - y.mean()))
    w = np.zeros(x.shape[1])
    for step in range(24):
        p = 1 / (1 + np.exp(-(x @ w)))
        delta = np.linalg.solve(
            (x.T * (p * (1 - p) * weights)) @ x + np.eye(len(w)) * 2, x.T @ ((p - y) * weights) + 2 * w
        )
        w -= delta
        if np.max(np.abs(delta)) < 1e-8:
            break
    return [round(float(v), 5) for v in w]


def matched(profile, target):
    return max([v for t, v in profile.items() if target in ancestors(t)] + [0])


def features(tag, record, profile, votes, title):
    direct = matched(record, tag)
    grade = matched(profile, tag)
    # A missing leaf is not a negative. Require an alternative genre, not just its umbrella.
    against = any(t not in ancestors(tag) for t in record)
    other = any(t not in ancestors(tag) and v >= 2 for t, v in profile.items())
    mentions = (" " + fold(tag) + " ") in (" " + fold(title) + " ")
    if not (direct or grade or against or other or votes or mentions):
        return
    return [
        1,
        direct >= 1,
        direct >= 2,
        grade >= 1,
        grade >= 2,
        grade >= 3,
        against and not direct,
        other and not grade and not direct,
        min(2, votes),
        mentions,
    ]


def voice_kind(ts):
    # Use only positive evidence. In particular do not assume that jazz has no singer.
    if ts & {
        "solo piano",
        "instrumental rock",
        "instrumental hip hop",
        "ambient",
        "classical",
        "film score",
        "bebop",
        "hard bop",
        "modal jazz",
        "post bop",
        "cool jazz",
        "jazz fusion",
        "new age",
        "idm",
    }:
        return -1
    if ts & {
        "opera",
        "vocal jazz",
        "choral",
        "a cappella",
        "hip hop",
        "soul",
        "r&b",
        "pop",
        "country",
        "rock",
        "metal",
        "folk",
        "reggae",
        "punk",
        "gospel",
    }:
        return 1
    return 0


def voice_features(bits):
    # Weak cues may conflict. A guest credit is deliberately not treated as proof of rapping.
    return [1] + [int(bool(bits & (1 << i))) for i in range(9)]


def levels(exclude):
    import audit

    groups = [[], []]
    for row in audit.references():
        k = row["key"]
        if "blind" not in row or "prior" in row or k not in LIBRARY or k in exclude:
            continue
        for axis in (0, 1):
            value = LIBRARY[k][axis + 3]
            if value and hashcode(k) % 3 != 0:
                groups[axis].append(genre.level(value) == row["blind"][axis])
    return [round((sum(g) + 1) / (len(g) + 2), 4) for g in groups]


def development():
    data = {}
    for line in (HERE / "development.psv").read_text().splitlines():
        if line.startswith("#"):
            continue
        a, v, titles = line.split("|")
        for title in titles.split("~"):
            data[a, title] = int(v)
    return {k: data[p] for p, k in norm(data).items() if k}


def compute():
    seeds = load("seeds.gz")
    actors = load("profiles.gz")
    profiles = {a: r for a, (_, r) in actors.items()}
    oracle = load("wiki.gz")
    joined = load("joined.gz")
    votes = load("comp.gz")
    voice = load("voices.gz")
    test = challenge()
    exclude = {k for k, *_ in test}
    train = []
    for k, tags in sorted(oracle.items()):
        if k in exclude:
            continue
        a, title = k.split("|")
        h = hashcode(k)
        label = tags[h % len(tags)]
        record = {t: 1 + joined[k][3] for t in joined[k][0]} if k in joined else {}
        profile = profiles.get(a, {})
        yes = expanded(tags)
        near = [t for t in styles[label][1] if t not in yes and not ancestors(t) & set(tags)]
        alt = near[h % len(near)] if near else TAGS[(h // 7) % len(TAGS)]
        # Choose requests without reference to the predictive signals.
        targets = {label, alt}
        for target in sorted(targets):
            if target not in yes and ancestors(target) & set(tags):
                continue
            v = features(target, record, profile, votes.get(k, {}).get(target, 0), title)
            y = int(target in yes)
            if v:
                train.append((v, y))
            # Also observe songs while their artist or recording remains unknown.
            if record and profile:
                for r, p in ((record, {}), ({}, profile)):
                    if x := features(target, r, p, votes.get(k, {}).get(target, 0), title):
                        train.append((x, y))
    sw = fit(train)
    print("style", len(train), sw)
    rows = {}
    for a, p in profiles.items():
        kind = voice_kind(expanded({t for t, v in p.items() if v >= 2}))
        rows[a] = [
            32 if kind == 1 else 64 if kind == -1 else 0,
            sorted(10 * INDEX[t] + n for t, n in p.items()),
        ]
    voices = []
    labelled = {**voice, **development()}
    for k in sorted(oracle.keys() | joined.keys() | LIBRARY.keys() | labelled.keys()):
        a, title = k.split("|")
        w = set(oracle.get(k, []))
        d, credit, instrumental, single, ref = joined.get(k, [[], 0, 0, 0, ""])
        flags = 0
        row = LIBRARY.get(k, [""] * 9)
        language = row[1] and row[1] not in ("zxx", "und", "mul")
        signal = voice_kind(expanded(w | set(d)))
        artist = voice_kind(expanded({t for t, v in profiles.get(a, {}).items() if v >= 2}))
        flags = sum(
            (1 << i)
            for i, x in enumerate(
                [
                    language,
                    credit,
                    instrumental,
                    signal > 0,
                    signal < 0,
                    artist > 0,
                    artist < 0,
                    "vocals" in row[6],
                    "instrumental" in row[6] or row[1] == "zxx",
                ]
            )
            if x
        )
        if k in labelled and k not in exclude and flags:
            voices.append((voice_features(flags), labelled[k]))
            for part in (flags & 96, flags & ~96):
                if part and part != flags:
                    voices.append((voice_features(part), labelled[k]))
        if flags & 384 and row[8] in ("s", "m"):
            flags |= 2048
        if k in voice:
            flags |= 1 << (9 if voice[k] else 10)
        codes = sorted(
            10 * INDEX[t] + (6 if t in w and t in d else 5 if t in w else 4 if single else 3)
            for t in w | set(d)
        )
        # Never put development examples in the app on their own.
        if k in LIBRARY or k in joined:
            if flags or codes:
                rows[k] = [flags, codes]
    vw = fit(voices, balance=True)
    print("voice", Counter(y for _, y in voices), vw)
    credits = [y for x, y in voices if x[2] and not x[6] and not x[7]]
    credit = round((sum(credits) + 1) / (len(credits) + 2), 4)
    import audit

    baseline = genre.read_table(BASE / "Baseline.bin")
    pulses = [
        int(genre.level(baseline[r["key"]][3]) == r["blind"][0])
        for r in audit.references()
        if r["key"] in baseline
        and r["key"] not in exclude
        and "prior" not in r
        and "blind" in r
        and baseline[r["key"]][8] == "m"
        and baseline[r["key"]][3]
        and hashcode(r["key"]) % 3 != 0
    ]
    assert pulses
    pulse = round((sum(pulses) + 1) / (len(pulses) + 2), 4)
    print("level support, direct voice support", len(pulses), len(credits))
    model = {"fit": sw, "voice": vw, "levels": levels(exclude), "credit": credit, "pulse": pulse}
    print("confidence", model["levels"])
    # Cap the mapped file by dropping only supplemental recordings.
    estimated = sum(
        len(k.encode()) + 7 + len(str(flags)) + len(",".join(map(str, codes)))
        for k, (flags, codes) in rows.items()
    )
    if estimated > 3400000:
        extras = [k for k in rows if "|" in k and k not in LIBRARY]
        keep = {
            simple(a)
            for s in (
                "lo-fi",
                "chillhop",
                "drill",
                "jazzhop",
                "liquid drum and bass",
                "boom bap",
                "melodic techno",
                "hard rock",
                "bebop",
                "thrash metal",
                "yacht rock",
                "southern rock",
            )
            for a in seeds[s]
        }
        for k in sorted(
            extras, key=lambda k: (simple(k.split("|")[0]) in keep, joined[k][1], joined[k][3], hashcode(k))
        ):
            if estimated <= 3400000:
                break
            flags, codes = rows.pop(k)
            estimated -= len(k.encode()) + 7 + len(str(flags)) + len(",".join(map(str, codes)))
    print(
        "coverage",
        len(profiles),
        len(rows) - len(profiles),
        sum(bool(c) and "|" in k for k, (_, c) in rows.items()),
    )
    print(
        "credits",
        {str(b): sum(bool(flags & b) for flags, c in rows.values()) for b in (1, 2, 4, 128, 256, 512, 1024)},
    )
    data = {"seeds": {s: list(v) for s, v in seeds.items()}, "model": model, "rows": rows}
    target = BASE / "evidence.json.gz"
    target.write_bytes(
        gzip.compress(
            json.dumps(data, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode(), mtime=0
        )
    )
    with (BASE / "artists.tsv").open("w") as f:
        print("style", "artist", "source tag or proxy", "source ID", sep="\t", file=f)
        for t in TAGS:
            for a, (tag, ref) in seeds[t].items():
                if tag == "lo-fi" and a != "Kupla":
                    tag = "instrumental hip hop + jazzy or downtempo"
                if tag in ("piano", "solo piano"):
                    tag = "pianist + piano (editorial selection)"
                if tag == "acoustic soul":
                    tag = "acoustic + soul"
                if tag == "uk drill":
                    tag = "drill (UK selection)"
                if tag == "chillhop" and ref.startswith("M"):
                    tag = "instrumental hip hop + jazzy or downtempo"
                if tag == "jazzhop" and ref.startswith("M"):
                    tag = "instrumental hip hop + jazzy"
                print(t, a, tag, ref, sep="\t", file=f)
    pack.rebuild(target, BASE)


if __name__ == "__main__":
    compute()
