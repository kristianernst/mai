"""Audit the freeze, completeness and metadata lineage without running the app."""
from collections import Counter
import json
from urllib.parse import parse_qs,urlsplit
from blind import here, cases, arms, songs, answer

assert Counter((r['split'],r['language']) for r in cases)=={(s,l):20 for s in ("dev","test") for l in ("en","da")}
assert len(set(r["id"] for r in cases))==80
entries = list(map(json.loads,(here/"catalog.jsonl").open()))
assert len(entries)==len(set(r['url'] for r in entries))
catalog=set()
for entry in entries:
    url=urlsplit(entry["url"])
    assert url.path in ("/search","/explore/new") or url.path.startswith("/related/")
    for track in entry["data"].get("tracks",[]):
        assert not set(track)-{"id","artist","title","album","duration_seconds","release_year"}
        catalog.add(track["title"]+" — "+track["artist"])
print("responses",len(entries),Counter(r['status'] for r in entries))
for a in arms:
    runs=[answer(a,r) for r in cases]
    missing=[song for d in runs for song in songs(d) if song not in catalog]
    assert not missing, (a,len(missing))
    print(a,len(runs),sum(len(d["asked"]) for d in runs),sum(len(songs(d)) for d in runs))
lists=[r for r in entries if parse_qs(urlsplit(r["url"]).query).get("q",[""])[0].startswith("mai:playlist:")]
print("playlist snapshots",len(lists),"nonempty",sum(bool(r["data"].get("tracks")) for r in lists))
