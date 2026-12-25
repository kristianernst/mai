"""Public music credits for artists outside the recording table."""

import json
import sys
from urllib.error import HTTPError

from collect import write
from wd import index, query

CATEGORIES = {
    "dj": "?a wdt:P106 wd:Q130857 .",
    "rapper": "?a wdt:P106 wd:Q2252262 .",
    "producer": "?a wdt:P106 wd:Q183945 .",
    "group2": "VALUES ?t {wd:Q5741069 wd:Q2088357 wd:Q11649 wd:Q56816954 wd:Q9212979} ?a wdt:P31 ?t .",
    "vocal": "?a wdt:P106 wd:Q177220 . ?a wikibase:sitelinks ?n FILTER(?n>=12)",
    "musician": "?a wdt:P106 wd:Q639669 . ?a wikibase:sitelinks ?n FILTER(?n>=10)",
}
labels = [
    [
        "New Beat",
        "new beat",
        "New beat",
        "electronic body music",
        "Eurobeat",
        "acid house",
        "techno",
        "minimal techno",
        "Detroit techno",
    ],
    [
        "trance music",
        "progressive trance",
        "psychedelic trance",
        "tech house",
        "deep house",
        "house music",
        "electro house",
        "progressive house",
    ],
    [
        "city pop",
        "City pop",
        "J-pop",
        "bossa nova",
        "afrobeats",
        "Afrobeats",
        "Afropop",
        "alternative dance",
        "synthwave",
        "downtempo",
    ],
    [
        "Brazilian music",
        "MPB",
        "música popular brasileira",
        "Irish folk music",
        "Celtic music",
        "Irish traditional music",
        "traditional folk music",
        "Irish folk",
        "folk music of Ireland",
    ],
    [
        "Danish hip hop",
        "Norwegian rock",
        "Swedish pop",
        "Faroese music",
        "Eurotrance",
        "europop",
        "Eurodance",
        "French house",
        "French electronic music",
        "Austropop",
    ],
    ["electronica", "electronic dance music", "electronic music", "ambient music", "drum and bass"],
    ["hip hop music", "K-pop", "Indian classical music", "reggae", "dancehall"],
]


def genre_artists(names):
    words = " ".join(json.dumps(t, ensure_ascii=False) + "@en" for t in names)
    return query(
        "scenes",
        """SELECT DISTINCT ?a ?name ?n ?tag WHERE {
          VALUES ?tag { """
        + words
        + """ } ?g rdfs:label ?tag .
          ?a wdt:P136 ?g ; wdt:P31 ?t ; wikibase:sitelinks ?n ; rdfs:label ?name .
          VALUES ?t { wd:Q5 wd:Q215380 wd:Q5741069 wd:Q2088357 wd:Q11649 }
          FILTER(lang(?name)="en")
          }""",
    )


if __name__ == "__main__":
    for t in sys.argv[1:]:
        try:
            rows = genre_artists(labels[int(t)]) if t.isdigit() else index(t, CATEGORIES[t])
            print(t, len(rows), flush=True)
            write("c-" + t, rows)
        except (HTTPError, TimeoutError) as e:
            print(t, type(e).__name__, getattr(e, "code", ""), flush=True)
            if getattr(e, "code", 0) == 429:
                break
