"""Repair suspect public credits only where multiple Wikidata language labels agree."""

from collections import Counter, defaultdict

from collect import qid, write
from wd import query

if __name__ == "__main__":
    # Public multilingual labels checked after a malformed English entry appeared in discovery.
    subjects = ["Q18071093"]
    rows = query(
        "credit",
        """SELECT ?a ?label WHERE { VALUES ?a { """
        + " ".join("wd:" + q for q in subjects)
        + """ }
         ?a rdfs:label ?label . FILTER(lang(?label) IN ("mul","en","da","fr","sv","de","nl","it","es","pt","fi","no")) }""",
    )
    counts = defaultdict(Counter)
    for r in rows:
        counts[qid(r["a"])][r["label"]] += 1
    print(counts)
    write("credit", {q: max(t, key=t.get) for q, t in counts.items() if max(t.values()) >= 4})
