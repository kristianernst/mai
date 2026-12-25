"""Audit the post-comparison recording-facts integration without any network."""
import csv
import json
from blind import answer, cases, here, songs

rated = list(csv.DictReader((here / "mac-results.tsv").open(), delimiter="\t"))
assert len(rated) == 55
for label,rows in [("all",rated), ("parsed", [r for r in rated if r["parsed"] == "1"])]:
    choices = [(int(r["text_fit"]), int(r["facts_fit"])) for r in rows]
    print(label, len(rows), "text / facts / gained / lost", sum(a for a,b in choices), sum(b for a,b in choices),
          sum(b>a for a,b in choices), sum(a>b for a,b in choices))
print("losses", [r["request"] for r in rated if r["text_fit"] > r["facts_fit"]])

if (here / "ranked.tsv").exists():
    assert (here / "ranked.tsv").read_bytes() == (here / "mac-results.tsv").read_bytes()
if not (here / "integration.jsonl").exists():
    raise SystemExit(0)
fresh = list(map(json.loads, (here / "integration.jsonl").open()))
assert [d["id"] for d in fresh] == [r["id"] for r in cases]
catalog = {t["title"]+" — "+t["artist"] for entry in map(json.loads,(here/"catalog.jsonl").open())
           for t in entry["data"].get("tracks",[])}
assert all(song in catalog for d in fresh for song in songs(d))
for label,items in [("all",list(zip(cases,fresh))), ("test", [(r,d) for r,d in zip(cases,fresh) if r["split"]=="test"])]:
    pairs = [(songs(answer("new",r)),songs(d)) for r,d in items]
    print(label, len(items), "answered / same opener / same queue / songs", sum(bool(b) for a,b in pairs),
          sum(a[:1]==b[:1] for a,b in pairs),sum(a==b for a,b in pairs),sum(len(b) for a,b in pairs))
print("short", [(d["id"],len(songs(d))) for d in fresh if len(songs(d))<8])
