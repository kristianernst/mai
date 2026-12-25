"""Prepare the local copy of UseCaseProbe in each lab checkout, never the main project."""
import csv
from pathlib import Path

scratch = Path("/tmp/juju-lab-mind/.lab")
with (scratch / "open.tsv").open() as source, (scratch / "cases.txt").open("w") as cases:
    for row in csv.DictReader(source, delimiter="\t"):
        words = " >> ".join(filter(None, (row["prior"], row["request"])))
        print(row["id"], "", words, row["must"], sep="|", file=cases)
for build in ("base", "new"):
    root = scratch / "base" if build == "base" else scratch.parent
    probe = (root / "benchmarks/usecases/UseCaseProbe.swift").read_text()
    probe = probe.replace("18766", "18796").replace("/tmp/mai-probe/cases", str(scratch))
    probe = probe.replace("/partial.json", f"/{build}-partial.json").replace("/out.json", f"/{build}.json")
    probe = probe.replace("0..<4", "0..<1").replace("let before = app.currentTrack", "var before = app.currentTrack")
    probe = probe.replace("began = Date()\n            app.send", "began = Date()\n            before = app.currentTrack\n            app.send")
    probe = probe.replace("try? await Task.sleep(for: .seconds(1))", "try? await Task.sleep(for: .milliseconds(50))")
    probe = probe.replace("(took * 10).rounded() / 10", "took")
    (root / "MaiTests/UseCaseProbe.swift").write_text(probe)
