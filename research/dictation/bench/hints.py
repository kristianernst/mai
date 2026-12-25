"""Replicate the pre-change speechHints() for a fixed profile."""
from pathlib import Path
import re
import json

root = Path("work")
tracks = [line.split("\t") for line in (root/"profile.tsv").read_text().splitlines()]
source = Path("Mai/Services/Agent/OnDeviceFoundationAgent.swift").read_text()
public = []
for field in ["coreArtists", "discoveryArtists"]:
    for matches in re.findall(field+r": (\[[^\]]+\])", source):
        if '"' in matches:
            public.extend(json.loads(matches))
artists, titles = zip(*tracks)
def save(file, names, n):
    unique = {"juju": "Juju"}
    for s in names:
        if len(s)>1 and len(s.split())<=4:
            unique.setdefault(s.lower(), s)
    (root/(file+".txt")).write_text("\n".join(list(unique.values())[:n])+"\n")

# Five near, twelve loved, thirteen recent/library.
save("old", [*artists, *titles[:17], *public], 100)
for n in [12, 40, 64, 100]:
    save(str(n), [*(x for row in tracks[:17] for x in row), *artists[17:], *titles[17:], *public], n)
(root/"none.txt").write_text("")
# Same order as SpokenHints.make with this fixture.
save("new", [*(x for row in tracks[:17] for x in row), *artists[17:], *titles[17:], *public], 100)
