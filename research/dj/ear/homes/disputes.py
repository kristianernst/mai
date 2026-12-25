"""Exclude explicitly disputed home statements, irrespective of how many sitelinks an act has."""

from collect import qid, write
from wd import query

if __name__ == "__main__":
    rows = query(
        "disputed",
        """SELECT DISTINCT ?a WHERE {
        ?claim pq:P1310 [] . VALUES ?property { p:P27 p:P937 p:P740 p:P495 }
        ?a ?property ?claim . ?claim a wikibase:BestRank .
        FILTER(EXISTS{ ?a wdt:P106 ?job . VALUES ?job {wd:Q177220 wd:Q639669 wd:Q2252262 wd:Q130857 wd:Q36834 wd:Q183945} }
            || EXISTS{ ?a wdt:P31 ?t . VALUES ?t {wd:Q215380 wd:Q5741069 wd:Q2088357} }
            || EXISTS{ ?a wdt:P434 [] })
    }""",
    )
    print("disputes", len(rows))
    write("disputes", sorted(qid(r["a"]) for r in rows))
