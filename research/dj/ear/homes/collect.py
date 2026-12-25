"""Generate country-only inputs. Run inside a lab checkout, never in the app."""

import csv
import gzip
import json
import re
import sys
import unicodedata
from collections import defaultdict
from pathlib import Path

from wd import BASE, query

HERE = Path(__file__).resolve().parent
EAR = HERE.parent
ROOT = EAR.parents[2]
profiles = json.loads(gzip.decompress((EAR / "inputs/profiles.gz").read_bytes()))


def key(s):
    s = unicodedata.normalize("NFKC", s.casefold()).replace("'", "").replace("’", "")
    return " ".join(
        re.findall(
            r"[^\W_]+", "".join(c for c in unicodedata.normalize("NFD", s) if not unicodedata.combining(c))
        )
    )


def qid(s):
    return s.rsplit("/", 1)[-1]


def write(name, data):
    (BASE / (name + ".json.gz")).write_bytes(
        gzip.compress(
            json.dumps(data, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode(), mtime=0
        )
    )


def read(name):
    return json.loads(gzip.decompress((BASE / (name + ".json.gz")).read_bytes()))


def chunks(items, n):
    ss = sorted(set(items))
    for i in range(0, len(ss), n):
        yield " ".join("wd:" + x for x in ss[i : i + n])


def songs():
    works = {}
    for line in gzip.open(ROOT / "tools/songs/catalogue.jsonl.gz"):
        q, n, w, a, *_ = json.loads(line)
        if key(a) in profiles and (n, q) > works.get(a, (-1, "")):
            works[a] = (n, q)
    rows = []
    for qs in chunks([q for n, q in works.values()], 380):
        rows.extend(
            query(
                "songs",
                """SELECT DISTINCT ?a ?name ?n WHERE {
            VALUES ?song { """
                + qs
                + """ } ?song wdt:P175 ?a .
            ?a wikibase:sitelinks ?n ; rdfs:label ?name . FILTER(lang(?name)="en")
        }""",
            )
        )
    print("songs", len(rows), flush=True)
    write("songs", rows)


if __name__ == "__main__" and sys.argv[1] == "songs":
    songs()


def index_files():
    extra = BASE / "extra"
    byid = defaultdict(dict)
    for f in sorted(extra.glob("*.json")):
        for r in json.loads(f.read_text()):
            q = qid(r["a"])
            a = r["artist"]
            n = int(r["n"])
            e = byid[q]
            e.update(name=a, n=n)
            e.setdefault("tags", set()).add(r["name"])
    bands = next((BASE / "queries").glob("ix-band-*.gz"))
    for source, rows in [("band", csv.DictReader(gzip.open(bands, "rt"))), ("song", read("songs"))]:
        for r in rows:
            e = byid[qid(r["a"])]
            e.update(name=r["name"], n=int(r["n"]))
            e[source] = True
    pool = {}
    for q, r in byid.items():
        name = r["name"]
        if not name or len(name) > 90 or any(x in name for x in "\n\t|"):
            continue
        targets = [key(name), key(name).removeprefix("the "), "the " + key(name)]
        if not any(t in profiles for t in targets) and r["n"] < 15:
            continue
        if "tags" in r:
            r["tags"] = sorted(r["tags"])
        pool[q] = r
    write("pool", pool)
    print("available", len(pool), "exact", len({key(r["name"]) for r in pool.values()} & profiles.keys()))


def origins(nodes):
    # No dates, membership, place names, identifiers of cities or personal attributes projected.
    # Return only current unqualified country values, using workplace and formation where possible.
    return query(
        "home",
        """SELECT DISTINCT ?a ?human ?formed ?work ?country ?home WHERE {
      VALUES ?a { """
        + nodes
        + """ }
      BIND(EXISTS{?a wdt:P31 wd:Q5} AS ?human)
      FILTER NOT EXISTS { ?a (wdt:P27|wdt:P740|wdt:P495|wdt:P937) ?unknown . FILTER(isBlank(?unknown)) }
      FILTER NOT EXISTS { ?a a ?none . VALUES ?none { wdno:P27 wdno:P740 wdno:P495 wdno:P937 } }
      FILTER NOT EXISTS { ?a (p:P27|p:P740|p:P495|p:P937) ?unclear . ?unclear a wikibase:BestRank ; (pq:P1480|pq:P5102|pq:P1310) ?flag }
      OPTIONAL { ?a wdt:P740 ?at . ?at wdt:P17 ?formed }
      OPTIONAL { ?a p:P937 ?job . ?job a wikibase:BestRank ; ps:P937 ?in .
                 FILTER NOT EXISTS { ?job pq:P582 ?ended } ?in wdt:P17 ?work }
      OPTIONAL { ?a wdt:P495 ?country }
      OPTIONAL { ?a p:P27 ?s . ?s a wikibase:BestRank ; ps:P27 ?home
                 FILTER NOT EXISTS { ?s (pq:P582|pq:P585) ?past } FILTER(isIRI(?home)) }
    }""",
    )


def fetch(keys, name):
    facts = {}
    for group in chunks(keys, 325):
        for r in origins(group):
            a = qid(r["a"])
            d = facts.setdefault(a, {"human": r["human"] == "true"})
            for k in ("formed", "work", "country", "home"):
                if r[k]:
                    d.setdefault(k, set()).add(qid(r[k]))
    write(
        name,
        {a: {k: sorted(v) if isinstance(v, set) else v for k, v in row.items()} for a, row in facts.items()},
    )


if __name__ == "__main__" and sys.argv[1] == "index":
    index_files()
if __name__ == "__main__" and sys.argv[1] == "home":
    fetch(read("pool"), "homes")
