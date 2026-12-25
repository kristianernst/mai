"""Structured style and instrument evidence for legacy requests. No performer names in queries."""

from extra import query
from pathlib import Path
import json, time, sys

out = Path(sys.argv[1])
queries = {
    "juju": """VALUES ?label {"jùjú music"@en "Jùjú music"@en "juju music"@en "jùjú"@en "Jùjú"@en "acoustic soul"@en}
    ?genre rdfs:label ?label . ?a wdt:P136 ?genre.""",
    "piano": """?a wdt:P106 wd:Q486748 ; wdt:P1303 wd:Q5994 . FILTER(?n>=10) BIND("piano" AS ?label)""",
}
for key, pattern in queries.items():
    path = out / (key + ".json")
    if path.exists():
        continue
    q = (
        """SELECT DISTINCT ?a ?artist ?n ?label WHERE { ?a wikibase:sitelinks ?n. """
        + pattern
        + """
    ?a rdfs:label ?artist. FILTER(lang(?artist)="en")
    } ORDER BY DESC(?n) LIMIT 12000"""
    )
    start = time.monotonic()
    rows = query(q)
    path.write_text(json.dumps(rows, ensure_ascii=False))
    print(key, len(rows), flush=True)
    time.sleep(2 + time.monotonic() - start)
