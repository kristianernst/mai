"""Last few missing styles, same CC0 query terms as extra.py."""

from extra import query
from pathlib import Path
import time, json, sys

out = Path(sys.argv[1])
for i, labels in enumerate(
    [
        {
            "liquid drum and bass": "liquid drum and bass",
            "old time": "old-time music",
            "irish folk": "Irish folk music",
            "christmas carol": "Christmas carol",
        },
        {
            "afrobeats": "Afrobeats",
            "amapiano": "amapiano",
            "lo-fi": "lo-fi hip-hop",
            "hip hop soul": "hip-hop soul",
            "funk carioca": "funk carioca",
            "latin rock": "Latin rock",
            "lo-fi house": "lo-fi house",
        },
        {
            "alternative r&b": "alternative R&B",
            "boom bap": "boom bap",
            "jazz rap": "jazz rap",
            "instrumental hip hop": "instrumental hip hop",
            "chillwave": "chillwave",
            "chillhop": "lofi hip hop",
        },
        {
            "indie folk": "indie folk",
            "alternative country": "alternative country",
            "drill": "UK drill",
            "electroclash": "electroclash",
            "electro swing": "electro swing",
            "edm": "electronic dance music",
        },
        {"singer songwriter": "singer-songwriter", "old time": "old-time music", "french pop": "French pop"},
    ]
):
    p = out / f"s{i}.json"
    if p.exists():
        continue
    values = " ".join(f'("{name}" "{label}"@en)' for name, label in labels.items())
    q = (
        """SELECT DISTINCT ?name ?genre ?artist ?a ?n WHERE {
        VALUES (?name ?label) { """
        + values
        + """ }
        ?genre rdfs:label ?label . ?a wdt:P136 ?genre ; wikibase:sitelinks ?n.
        VALUES ?kind { wd:Q5 wd:Q215380 wd:Q5741069 wd:Q2088357 wd:Q11649 }
        ?a wdt:P31 ?kind ; rdfs:label ?artist. FILTER(lang(?artist)="en")
    } ORDER BY DESC(?n) LIMIT 5000"""
    )
    start = time.monotonic()
    try:
        vs = query(q)
        p.write_text(json.dumps(vs, ensure_ascii=False))
        print(i, len(vs), {n: [r["artist"] for r in vs if r["name"] == n][:7] for n in labels}, flush=True)
    except Exception as e:
        print(i, type(e).__name__, getattr(e, "code", ""), flush=True)
        if getattr(e, "code", 0) == 429:
            break
    time.sleep(2 + time.monotonic() - start)
