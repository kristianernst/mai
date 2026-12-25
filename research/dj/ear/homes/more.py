"""Extend discovery to popular performers, specialist scenes and sparse markets."""

import sys
from collections import defaultdict

from collect import BASE, fetch, key, profiles, qid, read, write
from discover import genre_artists


def extra():
    core = read("pool")
    pool = defaultdict(dict)
    for f in sorted(BASE.glob("c-*.json.gz")):
        source = f.name[2:-8]
        for r in read("c-" + source):
            q = qid(r["a"])
            a = r["name"]
            n = int(r["n"])
            t = r.get("tag")
            if q in core or not a or len(a) > 90 or any(x in a for x in "\n\t|"):
                continue
            if (
                key(a) not in profiles
                and n < 35
                and not (
                    t
                    and (
                        n >= 4
                        or t
                        in [
                            "new beat",
                            "city pop",
                            "Irish folk music",
                            "Afrobeats",
                            "Austropop",
                            "bossa nova",
                        ]
                    )
                )
            ):
                continue
            e = pool[q]
            e.update(name=a, n=n)
            if t:
                e.setdefault("labels", set()).add(t)
            if source == "group2":
                e["band"] = True
            if source == "rapper":
                e["rap"] = True
    for r in pool.values():
        if "labels" in r:
            r["labels"] = sorted(r["labels"])
    print("extra", len(pool))
    write("more", pool)


if __name__ == "__main__":
    for cmd in sys.argv[1:]:
        if cmd == "tags":
            rows = genre_artists(
                [
                    "trance",
                    "hip-hop music",
                    "Danish hip-hop",
                    "progressive trance",
                    "vocal trance",
                    "new beat",
                    "Swedish house",
                    "Belgian new beat",
                ]
            )
            print("tags", len(rows))
            write("c-7", rows)
        if cmd == "index":
            extra()
        if cmd == "home":
            fetch(read("more"), "homes2")
        if cmd == "style":
            import styles

            styles.collect(read("more"), "genres2")
