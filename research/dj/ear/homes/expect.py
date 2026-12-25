"""Generate independent all-name/all-family checks for the release-mode Swift probe."""

import json

from collect import BASE
from pack import families

CASES = """Swedish pop
Swedish house
Norwegian rock
German techno
Danish hip hop
Danish pop
Italian pop
French electronic
Icelandic
Irish folk
British rock
Australian rock
Canadian indie
Japanese city pop
Brazilian bossa nova
Nigerian afrobeats
Belgian new beat
Dutch trance
Finnish metal
Austrian pop""".splitlines()
if __name__ == "__main__":
    ranked = json.loads((BASE / "ranked.json").read_text())
    assert ranked == sorted(ranked, key=lambda r: (-r[2], r[0]))
    assert len({r[0] for r in ranked}) == len(ranked)
    assert all(1 <= len(r[3]) <= 2 for r in ranked)
    with (BASE / "expected.tsv").open("w") as f:
        for k, name, n, iso, words, tags, q, path in ranked:
            expanded = set().union(*(families(t) for t in tags))
            print(name, ",".join(words), ",".join(sorted(expanded)), sep="\t", file=f)
    (BASE / "queries.tsv").write_text("\n".join(c.replace(" ", "\t", 1) for c in CASES) + "\n")
