"""Public musical prominence. Count credited releases without fetching their titles."""

from collect import chunks, qid, write
from reconcile import collect_ids, reduce_candidates
from wd import query


def counts(items):
    result = {}
    for group in chunks(items, 385):
        rows = query(
            "reach",
            """SELECT ?a (COUNT(DISTINCT ?work) AS ?n) WHERE {
            VALUES ?a { """
            + group
            + """ }
            ?work wdt:P175 ?a .
        } GROUP BY ?a""",
        )
        for r in rows:
            result[qid(r["a"])] = int(r["n"])
    return result


if __name__ == "__main__":
    pool, home = collect_ids()
    artists = reduce_candidates(pool, home)
    ids = [r[1] for r in artists.values()]
    print("subjects", len(ids))
    write("reach", counts(ids))
