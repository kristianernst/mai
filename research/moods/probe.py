"""Install the silent test used for capture in a disposable copy only."""
import sys
from pathlib import Path

lab = Path("/tmp/mai-lab-moods")
if not Path.cwd().samefile(lab):
    raise SystemExit(f"Run only in {lab}")
if sys.argv[1:] not in (["old"], ["new"]):
    raise SystemExit("Pass old or new")
arm = sys.argv[1]
folder = lab / "research/moods"
(folder / arm).mkdir(exist_ok=True)
src = (folder / "BlindProbe.swift.in").read_text().replace("ARM/", arm+"/")
with (lab / "MaiTests/BlindProbe.swift").open("x") as out:
    out.write(src)
