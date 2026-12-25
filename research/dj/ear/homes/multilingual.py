"""Find public credits which use Wikidata's language-independent (mul) label."""

import json
import sys
import urllib.parse
from urllib.error import HTTPError

from collect import BASE, fetch, key, profiles, qid, read, write
from discover import labels
from wd import query


def missing_labels():
    seen = {key(r["name"]) for r in read("pool").values()}
    for f in sorted(BASE.glob("c-*.json.gz")):
        seen.update(key(x["name"]) for x in read(f.name.split(".")[0]))
    words = []

    def find(words):
        return query(
            "lookup",
            """SELECT DISTINCT ?a ?name ?n WHERE {
            VALUES ?name { """
            + " ".join(words)
            + """ }
            ?a rdfs:label ?name ; wikibase:sitelinks ?n .
            FILTER(EXISTS{ ?a wdt:P434 [] } || EXISTS{ ?a wdt:P1953 [] } ||
                 EXISTS{ ?a wdt:P106 ?job . VALUES ?job {wd:Q177220 wd:Q639669 wd:Q2252262 wd:Q130857 wd:Q36834 wd:Q183945} } ||
                 EXISTS{ ?a wdt:P31 ?t . VALUES ?t {wd:Q215380 wd:Q5741069 wd:Q2088357} })
        }""",
        )

    rows = []
    for k in sorted(profiles.keys() - seen):
        label = json.dumps(profiles[k][0], ensure_ascii=False)
        for lang in ["mul", "en"]:
            words.append(label + "@" + lang)
            if len(urllib.parse.quote_plus(" ".join(words))) > 6450:
                rows.extend(find(words))
                words = []
    if words:
        rows.extend(find(words))
    return rows


def supplement():
    used = set(read("pool")) | set(read("more"))
    third = {}
    for f in sorted(BASE.glob("lang-*.json.gz")):
        for r in read(f.name.split(".")[0]):
            if not r.get("name") or not r.get("n"):
                continue
            q = qid(r["a"])
            a = r["name"]
            n = int(r["n"])
            if q in used or not a or len(a) > 90 or any(x in a for x in "\n\t|"):
                continue
            if (
                n < 15
                and key(a) not in profiles
                and not (
                    r.get("tag")
                    and (
                        n >= 3
                        or r["tag"]
                        in [
                            "new beat",
                            "city pop",
                            "Irish folk music",
                            "Afrobeats",
                            "bossa nova",
                            "Austropop",
                        ]
                    )
                )
            ):
                continue
            e = third.setdefault(q, dict(name=a, n=n))
            if r.get("tag"):
                e.setdefault("labels", []).append(r["tag"])
            if "band" in f.name:
                e["band"] = True
    write("other", third)
    print("other", len(third))


if __name__ == "__main__":
    for cmd in sys.argv[1:]:
        try:
            if cmd == "index":
                supplement()
                continue
            if cmd == "home":
                fetch(read("other"), "homes3")
                continue
            if cmd == "style":
                import styles

                styles.collect(read("other"), "genres3")
                continue
            if cmd == "lookup":
                rows = missing_labels()
            else:
                if cmd.isdigit():
                    terms = " ".join(json.dumps(t, ensure_ascii=False) + "@en" for t in labels[int(cmd)])
                    where = (
                        "VALUES ?tag { "
                        + terms
                        + " } ?g rdfs:label ?tag . ?a wdt:P136 ?g ; wdt:P31 ?t . VALUES ?t {wd:Q5 wd:Q215380 wd:Q5741069 wd:Q2088357}"
                    )
                elif cmd == "band":
                    where = "?a wdt:P31 wd:Q215380 ."
                elif cmd == "dj":
                    where = "?a wdt:P106 wd:Q130857 ."
                elif cmd == "rap":
                    where = "?a wdt:P106 wd:Q2252262 ."
                elif cmd == "vocal":
                    where = "?a wdt:P106 wd:Q177220 . FILTER(?n>=25)"
                rows = query(
                    "mul",
                    """SELECT DISTINCT ?a ?name ?n ?tag WHERE {
                    """
                    + where
                    + """
                    ?a rdfs:label ?name ; wikibase:sitelinks ?n . FILTER(lang(?name)="mul")
                    }""",
                )
            write("lang-" + cmd, rows)
            print(cmd, len(rows), flush=True)
        except (HTTPError, TimeoutError) as e:
            print(cmd, type(e).__name__, getattr(e, "code", ""), flush=True)
            if getattr(e, "code", 0) == 429 or cmd in ("home", "style"):
                raise
