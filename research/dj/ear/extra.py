"""Optional, serialized refresh of structured CC0 P136 artist statements only."""

import csv, io, json, sys, time, urllib.parse, urllib.request
from pathlib import Path

terms = {
    "yacht rock": "yacht rock",
    "melodic techno": "melodic techno",
    "melodic house": "melodic house",
    "lo-fi": "lo-fi hip hop",
    "chillhop": "chillhop",
    "jazzhop": "jazzhop",
    "ambient hip hop": "ambient hip hop",
    "liquid drum and bass": "liquid funk",
    "atmospheric drum and bass": "atmospheric drum and bass",
    "neurofunk": "neurofunk",
    "singer songwriter": "singer-songwriter",
    "lo-fi house": "lo-fi house",
    "chillout": "chill-out music",
    "west coast jazz": "West Coast jazz",
    "afro house": "Afro house",
    "detroit techno": "Detroit techno",
    "disco house": "disco house",
    "soulful house": "soulful house",
    "retro": "retrowave",
    "uplifting trance": "uplifting trance",
    "industrial techno": "industrial techno",
    "acid techno": "acid techno",
    "ambient techno": "ambient techno",
    "hardcore techno": "hardcore",
    "drill": "drill",
    "garage punk": "garage punk",
    "punk rock": "punk rock",
    "skate punk": "skate punk",
    "noise pop": "noise pop",
    "cantopop": "Cantopop",
    "outlaw country": "outlaw country",
    "americana": "Americana",
    "chamber music": "chamber music",
    "swing": "swing",
    "city pop": "city pop",
    "hyperpop": "hyperpop",
    "afrobeats": "Afrobeats",
    "phonk": "phonk",
    "big room house": "big room house",
    "alternative hip hop": "alternative hip-hop",
    "synthwave": "synthwave",
    "reggaeton": "reggaeton",
    "metal": "heavy metal music",
    "hip hop": "hip-hop",
    "hard rock": "hard rock",
    "bebop": "bebop",
    "drum and bass": "drum and bass",
    "bluegrass": "bluegrass music",
}


def query(text):
    url = "https://query.wikidata.org/sparql?" + urllib.parse.urlencode({"query": text})
    req = urllib.request.Request(
        url, headers={"Accept": "text/csv", "User-Agent": "SongCatalogueResearch/1.0"}
    )
    with urllib.request.urlopen(req, timeout=60) as f:
        return list(csv.DictReader(io.StringIO(f.read().decode())))


if __name__ == "__main__":
    out = Path(sys.argv[1])
    out.mkdir(exist_ok=True)
    for i in range(0, len(terms), 4):
        rows = list(terms.items())[i : i + 4]
        p = out / f"{i}.json"
        if p.exists():
            continue
        values = " ".join(f'("{name}" "{label}"@en)' for name, label in rows)
        q = (
            """SELECT DISTINCT ?name ?genre ?artist ?a ?n WHERE {
        VALUES (?name ?label) { """
            + values
            + """ }
        ?genre rdfs:label ?label . ?a wdt:P136 ?genre ; wikibase:sitelinks ?n . FILTER(?n>=2)
        VALUES ?kind { wd:Q5 wd:Q215380 wd:Q5741069 wd:Q2088357 wd:Q11649 }
        ?a wdt:P31 ?kind ; rdfs:label ?artist . FILTER(lang(?artist)="en")
        } ORDER BY DESC(?n) LIMIT 12000"""
        )
        start = time.monotonic()
        try:
            result = query(q)
            p.write_text(json.dumps(result, ensure_ascii=False))
            print(
                i,
                len(result),
                {n: [x["artist"] for x in result if x["name"] == n][:4] for n, _ in rows},
                flush=True,
            )
        except Exception as e:
            print(i, type(e).__name__, getattr(e, "code", ""), flush=True)
            if getattr(e, "code", 0) == 429:
                break
        time.sleep(2 + time.monotonic() - start)
