"""Serialized, cached WDQS requests. Only public stage names, item IDs and music metadata leave the lab."""

import csv
import fcntl
import gzip
import hashlib
import io
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

BASE = Path("base")
CACHE = BASE / "queries"
CACHE.mkdir(exist_ok=True, parents=True)


def query(key, text):
    url = "https://query.wikidata.org/sparql?" + urllib.parse.urlencode({"query": text})
    if len(url) > 7950:
        raise ValueError(len(url))
    path = CACHE / (key + "-" + hashlib.sha256(text.encode()).hexdigest()[:10] + ".csv.gz")
    with (CACHE / "next").open("a+") as gate:
        fcntl.flock(gate, fcntl.LOCK_EX)
        if not path.exists():
            gate.seek(0)
            time.sleep(max(0, float(gate.read() or "0") - time.time()))
            start = time.monotonic()
            delay = 1.3
            try:
                req = urllib.request.Request(
                    url,
                    headers={
                        "Accept": "text/csv",
                        "Accept-Encoding": "gzip",
                        "User-Agent": "PublicMusicMetadata/1.0",
                    },
                )
                with urllib.request.urlopen(req, timeout=80) as f:
                    data = f.read()
                    if f.headers.get("Content-Encoding") == "gzip":
                        data = gzip.decompress(data)
                if data.startswith(b"<") or b"Query deadline" in data:
                    raise ValueError("unexpected response")
                if b"SPARQL-QUERY:" in data:
                    # Some WDQS servers append an error message to a partial HTTP 200.
                    # Retain complete public names only on optional discovery scans.
                    if key not in {"mul", "lookup", "regional"}:
                        raise TimeoutError("truncated CSV")
                    print("Partial discovery. Discarding incomplete tail of", key, flush=True)
                    data = data.split(b"SPARQL-QUERY:")[0].rsplit(b"\n", 1)[0] + b"\n"
                if not data.endswith(b"\n"):
                    raise TimeoutError("truncated CSV")
                path.write_bytes(gzip.compress(data, mtime=0))
                print(key, len(data), round(time.monotonic() - start, 2), flush=True)
            except urllib.error.HTTPError as e:
                if e.code == 429:
                    delay = max(65, int(e.headers.get("Retry-After", "60")) + 2)
                elif e.code >= 500:
                    delay = 12
                print(key, "HTTP", e.code, flush=True)
                raise
            finally:
                gate.seek(0)
                gate.truncate()
                gate.write(str(time.time() + delay + 0.12 * (time.monotonic() - start)))
    raw = gzip.decompress(path.read_bytes())
    if not raw.endswith(b"\n") or b"SPARQL-QUERY:" in raw:
        raise TimeoutError("incomplete cache")
    return list(csv.DictReader(io.StringIO(raw.decode())))


def index(key, pattern):
    return query(
        "ix-" + key,
        """SELECT ?a ?name ?n WHERE {
    """
        + pattern
        + """
    ?a wikibase:sitelinks ?n ; rdfs:label ?name . FILTER(lang(?name)="en")
    }""",
    )


if __name__ == "__main__":
    result = index("band", "?a wdt:P31 wd:Q215380 .")
    print(len(result))
