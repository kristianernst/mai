"""Resolve professional genre labels with the ear's existing dictionary."""

import sys
from collections import defaultdict

from collect import EAR, chunks, qid, read, write
from wd import query

sys.path.insert(0, str(EAR))
from reduce import ancestors as ancestors  # noqa: E402
from reduce import source_tag, styles


def style_name(tag):
    special = {
        "new beat": "new beat",
        "New Beat": "new beat",
        "New beat": "new beat",
        "techno music": "techno",
        "hip hop music": "hip hop",
        "hip-hop music": "hip hop",
        "Irish traditional music": "irish folk",
        "traditional Irish music": "irish folk",
        "folk music of Ireland": "irish folk",
        "Celtic music": "celtic",
        "rock music": "rock",
        "alternative rock music": "alternative rock",
        "trance music": "trance",
        "vocal trance": "trance",
        "tech house": "tech house",
        "J-pop": "j pop",
        "popular music": "",
        "electronic body music": "ebm",
        "French electronic music": "electronic",
        "Austropop": "pop",
        "synth-pop": "synth pop",
        "dance-pop": "dance pop",
        "Swedish pop music": "pop",
        "pop music": "pop",
        "heavy metal music": "heavy metal",
        "electronic dance music": "edm",
        "Afrobeats": "afrobeats",
        "bossa nova": "bossa nova",
        "city pop": "city pop",
    }
    t = special.get(tag, source_tag(tag))
    return t if t in styles or t == "new beat" else ""


def collect(artists, file):
    tags = defaultdict(set)
    for group in chunks(artists, 385):
        for r in query(
            "genres",
            """SELECT DISTINCT ?a ?label WHERE { VALUES ?a { """
            + group
            + """ }
        ?a wdt:P136 ?genre . ?genre rdfs:label ?label . FILTER(lang(?label)="en") }""",
        ):
            t = style_name(r["label"])
            if t:
                tags[qid(r["a"])].add(t)
    write(file, {q: sorted(v) for q, v in tags.items()})


if __name__ == "__main__":
    pool = read("pool")
    collect(pool, "genres")
