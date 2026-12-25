"""Optional online refresh of the CC0 input slice. Run inside an empty scratch directory."""
import csv
import gzip
import json
import re
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path
from urllib.error import HTTPError

HERE = Path(__file__).resolve().parent
LIMIT = 320


def get(url, content="application/json"):
    request = urllib.request.Request(url, headers={
        "User-Agent": "SongCatalogueResearch/1.0", "Accept-Encoding": "gzip", "Accept": content
    })
    for attempt in range(3):
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                raw = response.read()
                if int(response.headers.get("X-RateLimit-Remaining", 5)) <= 2:
                    time.sleep(int(response.headers.get("X-RateLimit-Reset-In", 10)) + 1)
                return gzip.decompress(raw) if response.headers.get("Content-Encoding") == "gzip" else raw
        except HTTPError as e:
            if e.code not in (429, 502, 503, 504) or attempt == 2:
                raise
            time.sleep(int(e.headers.get("Retry-After", 60)) + 1)


def query(file, text):
    path = Path(file)
    if not path.exists():
        start = time.monotonic()
        result = get("https://query.wikidata.org/sparql?" + urllib.parse.urlencode({"query": text}), "text/csv")
        if not result.startswith(b"s,") or not result.endswith(b"\n"):
            raise ValueError(f"Incomplete response for {file}")
        path.write_bytes(result)
        time.sleep(2 + time.monotonic() - start)
    with path.open(encoding="utf-8", newline="") as source:
        return list(csv.DictReader(source))


def wikidata(works):
    votes = {}
    if works:
        sources = {"works": "?s wdt:P31 wd:Q105543609; wikibase:sitelinks ?n. FILTER(?n>=4)"}
    else:
        sources = {q: f"?s wdt:P31 wd:{q}; wikibase:sitelinks ?n. FILTER(?n>=3)"
                   for q in ["Q7366", "Q134556", "Q7302866"]}
        sources["dk"] = ("VALUES ?kind { wd:Q7366 wd:Q134556 wd:Q7302866 wd:Q105543609 } "
                         "?s wdt:P31 ?kind; wdt:P407 wd:Q9035; wikibase:sitelinks ?n.")
    for name, pattern in sources.items():
        for r in query(name, "SELECT DISTINCT ?s ?n WHERE { " + pattern + " }"):
            votes[r["s"].split("/")[-1]] = 500 if name == "dk" else int(r["n"])
    ids = sorted(votes, key=lambda x: (-votes[x], x))
    for offset in range(0, len(ids), LIMIT):
        part = ids[offset:offset+LIMIT]
        if not all(re.fullmatch("Q[0-9]+", x) for x in part):
            raise ValueError("Invalid item ID")
        values = " ".join("wd:" + x for x in part)
        credit = "?s p:P175 ?credit. ?credit ps:P175 ?a ." if works else "?s wdt:P175 ?a."
        year = "OPTIONAL { ?credit pq:P577 ?year. BIND(YEAR(?year) AS ?artistYear) }" if works else ""
        rows = query(("works" if works else "songs") + str(offset), """
        SELECT ?s ?title ?name ?genre ?date ?lang """ + ("?artistYear" if works else "") + """ WHERE {
          VALUES ?s { """ + values + """ }
          """ + credit + """
          ?s rdfs:label ?title. FILTER(lang(?title)="en")
          ?a rdfs:label ?name. FILTER(lang(?name)="en")
          """ + year + """
          OPTIONAL { ?s wdt:P136 ?g. ?g rdfs:label ?genre. FILTER(lang(?genre)="en") }
          OPTIONAL { ?s wdt:P577 ?d. BIND(YEAR(?d) AS ?date) }
          OPTIONAL { ?s wdt:P407 ?l. ?l wdt:P218 ?lang. }
        }""")
        for r in rows:
            q = r["s"].split("/")[-1]
            yield (q, votes[q], int(works), r["name"], r["title"], r["genre"], r["date"],
                   r["lang"], r.get("artistYear", ""))


def recordings():
    source = Path("lb1000")
    if not source.exists():
        source.write_bytes(get("https://api.listenbrainz.org/1/stats/sitewide/recordings?range=all_time&count=1000"))
    chart = {}
    for entry in json.loads(source.read_bytes())["payload"]["recordings"]:
        mbid = entry.get("recording_mbid") or ""
        if re.fullmatch("[a-f0-9-]{36}", mbid):
            chart.setdefault(mbid, entry)
    ids = list(chart)
    for start in range(0, len(ids), 25):
        batch = ";".join(ids[start:start+25])
        def fetch(kind):
            path = Path(f"ab_{start}_{kind}.json.gz")
            if not path.exists():
                extra = "&features=rhythm.bpm;lowlevel.average_loudness;rhythm.onset_rate" if kind == "low" else ""
                data = get(f"https://acousticbrainz.org/api/v1/{kind}-level?recording_ids={batch}{extra}")
                path.write_bytes(gzip.compress(data))
                time.sleep(1.2)
            return json.loads(gzip.decompress(path.read_bytes()))

        high, low = fetch("high"), fetch("low")
        for mbid in ids[start:start+25]:
            if mbid not in high or mbid not in low:
                continue
            h, l = high[mbid]["0"], low[mbid]["0"]
            tags = h["metadata"]["tags"]
            def tag(key):
                return (tags.get(key) or [""])[0]
            r = chart[mbid]
            models = h["highlevel"]
            features = [round(models[k]["all"][k.removeprefix("mood_")], 3)
                        for k in ("mood_aggressive", "mood_relaxed", "mood_happy", "mood_sad",
                                  "mood_acoustic", "mood_electronic", "mood_party")]
            features.append(round(models["voice_instrumental"]["all"]["voice"], 3))
            yield [mbid, r["listen_count"], r["artist_name"], r["track_name"], tag("artist"), tag("title"),
                   tag("originaldate")[:4], tag("language"), round(l["rhythm"]["bpm"], 2),
                   round(l["rhythm"]["onset_rate"], 2), round(l["lowlevel"]["average_loudness"], 3),
                   round(l["metadata"]["audio_properties"]["length"]), *features]


def save(name, items):
    data = "\n".join(json.dumps(row, ensure_ascii=False, separators=(",", ":")) for row in sorted(items))
    (HERE / name).write_bytes(gzip.compress(data.encode(), mtime=0))


if __name__ == "__main__":
    if "acoustic" in sys.argv:
        save("recordings.jsonl.gz", recordings())
    if "wiki" in sys.argv:
        save("catalogue.jsonl.gz", set(wikidata(False)) | set(wikidata(True)))
