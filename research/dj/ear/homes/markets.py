"""Small markets and local scenes with few globally prominent artists."""

from urllib.error import HTTPError

import styles
from collect import fetch, qid, read, write
from wd import query


def musicians(where):
    return query(
        "scenes",
        """SELECT DISTINCT ?a ?name ?n WHERE {
        """
        + where
        + """
        ?a wikibase:sitelinks ?n ; rdfs:label ?name . FILTER(lang(?name) IN ("en","mul"))
    }""",
    )


def discover(specs):
    pool = {}
    for tag, where in specs:
        try:
            rows = musicians(where)
        except (HTTPError, TimeoutError) as err:
            print(tag, type(err).__name__, getattr(err, "code", ""))
            if getattr(err, "code", 0) == 429:
                raise
            continue
        print(tag, len(rows))
        for r in rows:
            a = qid(r["a"])
            e = pool.setdefault(a, dict(name=r["name"], n=int(r["n"])))
            if tag in ("rap", "band", "islands"):
                e[tag] = True
    return pool


def smaller():
    yield (
        "band",
        """VALUES ?co {wd:Q4628 wd:Q912 wd:Q117 wd:Q189 wd:Q35 wd:Q20 wd:Q40}
            ?a wdt:P495 ?co ; wdt:P31 ?t . VALUES ?t {wd:Q215380 wd:Q5741069 wd:Q2088357}
            FILTER(?n>=3 || ?co=wd:Q4628 || ?co=wd:Q912 || ?co=wd:Q117)""",
    )
    for co in ("Q912", "Q117", "Q4628"):
        yield (
            co,
            """?a wdt:P27 wd:COUNTRY ; p:P27 ?s . ?s a wikibase:BestRank ; ps:P27 wd:COUNTRY .
               FILTER NOT EXISTS { ?s (pq:P582|pq:P585) ?past }
               FILTER EXISTS { ?a wdt:P106 ?job . VALUES ?job {wd:Q2252262 wd:Q130857 wd:Q177220 wd:Q639669} }""".replace(
                "COUNTRY", co
            ),
        )


def specialists():
    yield (
        "rap",
        """?a wdt:P136 wd:Q11401 ; wdt:P495 wd:Q35 ; wdt:P31 ?t .
          VALUES ?t {wd:Q215380 wd:Q5741069 wd:Q2088357}""",
    )
    yield (
        "islands",
        """?a wdt:P937 wd:Q4628 ; wdt:P106 ?job .
          VALUES ?job {wd:Q130857 wd:Q177220 wd:Q639669 wd:Q2252262}
          ?a p:P937 ?jobStmt . ?jobStmt a wikibase:BestRank ; ps:P937 wd:Q4628 .
          FILTER NOT EXISTS { ?jobStmt pq:P582 [] }""",
    )


def rap():
    # Project names only in discovery. Validate all current countries in collect.fetch.
    for country in ("Q35", "Q756617"):
        for role in ("wdt:P106 wd:Q2252262", "wdt:P136 wd:Q11401 ; wdt:P31 wd:Q5"):
            yield ("rap", "?a " + role + " ; wdt:P27 wd:" + country + " .")


def solo():
    for country in ("Q756617", "Q20", "Q40", "Q34"):
        threshold = 6 if country == "Q34" else 5
        yield (country, f"?a wdt:P106 wd:Q177220 ; wdt:P27 wd:{country} . FILTER(?n>={threshold})")


if __name__ == "__main__":
    prior = set(read("pool")) | set(read("more"))
    for i, (name, queries) in enumerate(
        [("regional", smaller), ("scenes", specialists), ("rap", rap), ("markets", solo)], 4
    ):
        pool = discover(queries())
        write(name, pool)
        fetch(pool.keys() - prior, "homes" + str(i))
        styles.collect(pool.keys() - prior, "genres" + str(i))
        prior.update(pool)
