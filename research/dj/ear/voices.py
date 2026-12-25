"""CC0 language/no-language and lyricist assertions. Keep track and artist labels only."""

from extra import query
import json, time, sys
from pathlib import Path

out = Path(sys.argv[1])
for field, pattern in [
    (
        "instrumental",
        "VALUES ?kind {wd:Q7366 wd:Q134556 wd:Q7302866 wd:Q2188189 wd:Q105543609} ?s wdt:P31 ?kind; wdt:P136 wd:Q639197.",
    ),
    (
        "no_language",
        "VALUES ?g {wd:Q22282939 wd:Q83700388} VALUES ?kind {wd:Q7366 wd:Q134556 wd:Q7302866 wd:Q2188189 wd:Q105543609} ?s wdt:P31 ?kind; wdt:P407 ?g.",
    ),
    (
        "words",
        "VALUES ?kind {wd:Q7366 wd:Q134556 wd:Q7302866} ?s wdt:P31 ?kind; wdt:P676 ?writer; wikibase:sitelinks ?n. FILTER(?n>=3)",
    ),
]:
    p = out / (field + ".json")
    if p.exists():
        continue
    q = (
        """SELECT DISTINCT ?s ?title ?artist WHERE { """
        + pattern
        + """
      ?s wdt:P175 ?a ; rdfs:label ?title. FILTER(lang(?title)="en")
      ?a rdfs:label ?artist. FILTER(lang(?artist)="en")
      FILTER NOT EXISTS { ?s wdt:P175 ?other. FILTER(?other!=?a) }
    } LIMIT 40000"""
    )
    start = time.monotonic()
    try:
        vs = query(q)
        p.write_text(json.dumps(vs, ensure_ascii=False))
        print(field, len(vs), flush=True)
    except Exception as e:
        print(field, type(e).__name__, getattr(e, "code", ""), flush=True)
        if getattr(e, "code", 0) == 429:
            break
    time.sleep(2 + time.monotonic() - start)
