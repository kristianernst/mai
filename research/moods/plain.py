import csv, json, time, urllib.parse, urllib.request
from pathlib import Path
lab = Path("research/moods")
(lab / "plain").mkdir(exist_ok=True)
for case in csv.DictReader((lab/"requests.tsv").open(), delimiter="\t"):
    output = lab / "plain" / (case["id"]+".json")
    if output.exists():
        continue
    q = case["request"]
    start = time.monotonic()
    with urllib.request.urlopen("http://127.0.0.1:18777/search?q="+urllib.parse.quote(q)+"&limit=8") as r:
        tracks = [t["title"]+" — "+t["artist"] for t in json.load(r)["tracks"]][:8]
    output.write_text(json.dumps(dict(id=case["id"],now=(tracks or [""])[0], queue=tracks[1:],
        asked=[q],seconds=time.monotonic()-start), ensure_ascii=False))
