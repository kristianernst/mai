"""Original editorial passes. Dashes are explicit abstentions, never imputed."""
import csv
import gzip
from pathlib import Path
import re

PASSES = Path(__file__).with_name("passes")
FEELS = dict(b="bright", p="playful", w="warm", s="wistful", t="tense", d="dark", c="calm")
LEVELS = {"1": 24, "2": 50, "3": 76}


def annotations():
    seen = set()
    for part in "ABC":
        with gzip.open(PASSES / f"{part}.tsv.gz", "rt", encoding="utf-8") as file:
            songs = file.read().splitlines()
        blocks = (PASSES / f"{part}.raw").read_text(encoding="utf-8").splitlines()
        if len(songs) != 10 * len(blocks):
            raise ValueError(f"{part} has the wrong number of rows")
        for index, block in enumerate(blocks):
            number, *codes = block.split()
            if number != str(index + 1) or len(codes) != 10:
                raise ValueError(f"Bad block {part} {index + 1}")
            for slot, code in enumerate(codes):
                artist, title, key = songs[10 * index + slot].split("\t")
                if not key or key in seen or not re.fullmatch(r"[123][123][bpwstdc]|-", code):
                    raise ValueError(f"Bad or repeated annotation {key} {code}")
                seen.add(key)
                if code != "-":
                    yield (artist, title), key, code


def apply(rows, keys, curated, entries):
    # Independent review of every proposed slow/mid, gentle, calm track.
    # Mixed-in controls never generate additional labels.
    calm = set()
    with (PASSES / "check.tsv").open(encoding="utf-8") as file:
        for _, _, key, vote in csv.reader(file, delimiter="\t"):
            if re.fullmatch(r"[12]1[bpwstdc]{1,3}", vote) and "c" in vote[2:]:
                calm.add(key)
    for pair, key, code in entries:
        if keys.get(pair) != key or key not in rows or key in curated:
            raise ValueError(f"Recheck the identity for {pair} before rebuilding")
        row = rows[key]
        # Replace even the old tempo when assessed. Pace describes the perceived beat.
        # Keep any existing measured sound on its own provenance.
        row[3:6] = [LEVELS[code[0]], LEVELS[code[1]], [FEELS[code[2]]]]
        # A subdued groove isn't sufficient evidence for a calm request.
        if code[2] == "c" and (code not in {"11c", "21c"} or key not in calm):
            row[5] = []
        row[8] = "s" if row[8] == "m" and row[6] else "c"


def danish():
    """Only add a missing song when both judgments agree on the three axes."""
    with (PASSES / "danish.psv").open(encoding="utf-8") as file:
        for artist, title, code, genres, sound, vote in csv.reader(file, delimiter="|"):
            if not re.fullmatch(r"[123][123][bpwstdc]", code) or not re.fullmatch(r"[123][123][bpwstdc]{1,3}|-", vote):
                raise ValueError(f"Bad assessment of {title}")
            if vote[:2] == code[:2] and code[2] in vote[2:]:
                yield (artist, title), ["", "da", genres, LEVELS[code[0]], LEVELS[code[1]],
                                        FEELS[code[2]], sound, "", "c"]
