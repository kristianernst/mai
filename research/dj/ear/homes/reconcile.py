"""Reconcile Wikidata public music identities, country statements and the existing style book."""

import gzip
import json
import subprocess
from collections import Counter, defaultdict

import styles as music
from collect import BASE, profiles, qid, read
from geography import adjectives, codes


def swift_folds(names):
    names = sorted(set(names))
    assert all(not set(a) & set("\r\n") for a in names)
    raw = subprocess.run(
        [BASE / "fold"], input="\n".join(names) + "\n", text=True, check=True, capture_output=True
    )
    lines = raw.stdout.split("\n")[:-1]
    assert len(names) == len(lines)
    return dict(zip(names, lines))


def nationalities(facts, island):
    # A workplace takes precedence over a passport. A band's current base does not
    # tell us where it started. Ignore unknown states and ambiguous lists of countries.
    def countries(k):
        return {codes.get(q, q) for q in facts.get(k, ())}

    if facts.get("human"):
        work = countries("work")
        home = countries("home")
        if island:
            work = {"FO"}
        if len(work) > 2:
            work = set()
        found = work or home
        path = "P937" if work else "P27"
        if not home and not island:
            return (), "-"
        if len(home) == 1 and len(work) == 1 and home != work and not island:
            found = work | home
            path = "P937+P27"
    else:
        formation = countries("formed")
        origin = countries("country")
        if island or ("FO" in origin and formation == {"DK"}):
            formation = {"FO"}
        found = formation or origin
        path = "P740" if formation else "P495"
    if not 0 < len(found) <= 2:
        return (), "-"
    known = tuple(sorted(x for x in found if x in adjectives))
    return known, path


def collect_ids():
    pool = {}
    home = {}
    genres = {}
    for name, suffix in [
        ("pool", ""),
        ("more", "2"),
        ("other", "3"),
        ("regional", "4"),
        ("scenes", "5"),
        ("rap", "6"),
        ("markets", "7"),
    ]:
        if (BASE / (name + ".json.gz")).exists():
            for q, row in read(name).items():
                item = pool.setdefault(q, row)
                for prop in ("rap", "islands", "band"):
                    if row.get(prop):
                        item[prop] = True
        for tag, out in [("homes", home), ("genres", genres)]:
            if (BASE / (tag + suffix + ".json.gz")).exists():
                out.update(read(tag + suffix))
    # Direct genre statements from specialist discovery also cover low-sitelink performers.
    for f in sorted(list(BASE.glob("c-[0-9].json.gz")) + list(BASE.glob("lang-[0-9].json.gz"))):
        for r in read(f.name.split(".")[0]):
            q = qid(r["a"])
            a = pool.get(q)
            if a is not None and r.get("tag"):
                a.setdefault("labels", []).append(r["tag"])
    for r in read("c-rapper"):
        if (q := qid(r["a"])) in pool:
            pool[q]["rap"] = True
    for q, r in pool.items():
        labels = set(genres.get(q, ())) | set(r.get("tags", ()))
        labels.update(music.style_name(t) for t in r.get("labels", ()))
        if r.get("rap"):
            labels.add("hip hop")
        labels.discard("")
        r["genres"] = sorted(labels)
    if (BASE / "credit.json.gz").exists():
        for q, a in read("credit").items():
            if q in pool:
                pool[q]["name"] = a
    if (BASE / "disputes.json.gz").exists():
        for q in read("disputes"):
            home.pop(q, None)
    return pool, home


def reduce_candidates(pool, home):
    choices = defaultdict(list)
    folded = swift_folds([r["name"] for r in pool.values()] + [p[0] for p in profiles.values()])
    original = {folded[p[0]]: k for k, p in profiles.items()}
    for q, r in pool.items():
        k = folded[r["name"]]
        if any(s in k for s in ("celebritys", "music official ", "www ", "http ", "https ")):
            continue
        if k:
            choices[k].append(q)
    resolved = {}
    for k, candidates in choices.items():
        profile = profiles.get(original.get(k))
        preferred = set(profile[1]) if profile else set()

        def weight(q):
            a = pool[q]
            corroborated = bool(preferred.intersection(a["genres"]))
            return (int(bool(a.get("song"))), int(corroborated), a["n"], q)

        ranked = sorted(candidates, key=weight, reverse=True)
        q = ranked[0]
        r = pool[q]
        if len(ranked) > 1:
            second = ranked[1]
            if weight(q)[:2] == weight(second)[:2] and r["n"] < 3 * max(pool[second]["n"], 1):
                continue
        if q not in home:
            continue
        places, path = nationalities(home[q], r.get("islands"))
        if not places:
            continue
        if not profile and not (r.get("genres") or r.get("band") or r.get("song") or r.get("islands")):
            continue
        resolved[k] = [profile[0] if profile else r["name"], q, r["n"], list(places), path, r["genres"]]
    return resolved


if __name__ == "__main__":
    pool, home = collect_ids()
    res = reduce_candidates(pool, home)
    print("country rows", len(home), "usable", len(res), "profiles", len(set(res) & profiles.keys()))
    print("sources", Counter(x[4] for x in res.values()))
    print(Counter(c for x in res.values() for c in x[3]))
    reach = read("reach")
    for row in res.values():
        row.append(reach.get(row[1], 0))
    path = BASE / "evidence.gz"
    path.write_bytes(
        gzip.compress(
            json.dumps(res, sort_keys=True, ensure_ascii=False, separators=(",", ":")).encode(), mtime=0
        )
    )
