"""Install a second, fully offline check in the integrated lab after the blind comparison."""
from pathlib import Path
import sys
import json

root = Path("/tmp/mai-lab-moods")
if not Path.cwd().samefile(root):
    raise SystemExit(f"Use only from {root}")
data = root / "research/moods"
if sys.argv[1:] == ["pack"]:
    runs = [json.loads(p.read_text()) for p in sorted((data / "recheck").glob("*.json"))]
    assert len(runs) == 80
    with (data / "integration.jsonl").open("x") as f:
        for r in runs:
            print(json.dumps({k:r[k] for k in ("id","now","queue","asked")}, ensure_ascii=False, separators=(",",":")), file=f)
    sys.exit()

src = (data / "BlindProbe.swift.in").read_text().replace("ARM/", "recheck/")
src = src.replace("config.urlCache = nil", "config.urlCache = nil\n        config.protocolClasses = [MockURLProtocol.self]")
src = src.replace("        continueAfterFailure = true", r'''
        let fixture = try String(contentsOfFile: "/tmp/mai-lab-moods/research/moods/catalog.jsonl", encoding: .utf8)
        let rows = try fixture.split(separator: "\n").map { line -> (String, Data) in
            let row = try JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
            return (row["url"] as! String, try JSONSerialization.data(withJSONObject: row["data"]!))
        }
        let catalog = Dictionary(uniqueKeysWithValues: rows)
        MockURLProtocol.handler = { request in
            guard let url = request.url, url.host == "127.0.0.1", url.port == 18777 else {
                throw URLError(.unsupportedURL)
            }
            let key = String(url.absoluteString.dropFirst("http://127.0.0.1:18777".count))
            guard let data = catalog[key] else {
                print("FIXTURE MISS", key)
                throw URLError(.resourceUnavailable)
            }
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }
        defer { MockURLProtocol.handler = nil }
        continueAfterFailure = true''')
(data / "recheck").mkdir(exist_ok=True)
with (root / "merged/MaiTests/BlindProbe.swift").open("x") as out:
    out.write(src)
with (root / "merged/MaiTests/MoodPools.swift").open("x") as out:
    out.write((data / "Pools.swift.in").read_text())
