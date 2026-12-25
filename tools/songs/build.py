"""Rebuild the mapped song table from the pinned CC0 inputs. No network."""
import argparse
import annotations
import collections
import csv
import gzip
import json
from pathlib import Path
import re
import struct
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
ALIASES = {"hip-hop": "hip hop", "synth-pop": "synth pop", "rhythm and blues": "R&B",
           "contemporary R&B": "R&B", "neo-soul": "neo soul", "rock and roll": "rock and roll",
           "drum and bass": "drum and bass", "trip hop": "trip hop", "French house": "French house",
           "city pop": "city pop", "deep house": "deep house", "indie rock": "indie rock",
           "indie pop": "indie pop", "dream pop": "dream pop", "bossa nova": "bossa nova"}
STYLES = set("pop rock soul jazz funk punk metal country reggae reggaeton dance disco house dub "
             "techno electronic trance ambient indie blues folk grunge gospel opera salsa afrobeats".split())


def genres(raw):
    styles = set()
    for name in raw:
        if name in ALIASES:
            styles.add(ALIASES[name])
        words = set(re.findall("[a-z]+", name.lower()))
        if name != "rhythm and blues":
            styles.update(STYLES & words)
        if words & {"electropop", "synthpop", "europop", "britpop"}:
            styles.add("pop")
        if "rap" in words or "hip-hop" in name:
            styles.add("hip hop")
        if "R&B" in name or name == "rhythm and blues":
            styles.add("R&B")
        if name in ("Eurodance", "dance-pop"):
            styles.add("dance")
        if name == "chanson":
            styles.add("chanson")
    return sorted(styles, key=lambda x: (-len(x), x))[:4]


def read(name):
    with gzip.open(HERE / name, "rt", encoding="utf-8") as file:
        for line in file:
            yield json.loads(line)


def unique(values):
    values = set(filter(None, values))
    return values.pop() if len(values) == 1 else ""


def year(value):
    return int(value) if re.fullmatch(r"[12][0-9]{3}", value) and 1900 <= int(value) <= 2026 else ""


def wiki():
    groups = collections.defaultdict(list)
    for q, links, work, artist, title, genre, date, lang, credit in read("catalogue.jsonl.gz"):
        groups[q, links, work].append((artist, title, genre, year(date), lang, year(credit)))
    for (q, links, work), group in groups.items():
        names = {r[0] for r in group}
        title = unique(r[1] for r in group)
        original = min((r[3] for r in group if r[3]), default="")
        if not title or not original or title.lower() in ("untitled", "intro", "unknown", "track 1"):
            continue
        styles = genres({r[2] for r in group})
        language = unique(r[4] for r in group)
        # Work-level dates, genres and languages cannot be copied to later covers.
        for artist in sorted(names):
            dates = {r[5] for r in group if r[0] == artist and r[5]}
            # Multiple re-recordings still document the work. Leave the edition unresolved.
            date = original if original in dates else unique(dates)
            if len(names) > 1 and work and not date:
                continue
            if len(names) > 1 and not work:
                continue
            if not artist or artist.lower() in ("various artists", "unknown", "anonymous", "various"):
                continue
            cover = date and date != original
            yield artist, title, (date or original, "" if cover else language,
                                  [] if cover else styles, q if work and date else "")


def acoustic(row, experiment):
    _, _, _, _, _, _, date, _, bpm, onset, loudness, seconds, aggressive, relaxed, happy, sad, unplugged, electronic, party, voice = row
    if not (60 <= seconds <= 900 and 0 <= loudness <= 1 and 0.2 < onset < 12):
        return None
    # Stable central pulses only. High BPM can be a slow ballad counted twice.
    pace = round((bpm - 55) * 0.94) if 70 <= bpm <= 132 else ""
    energy = 0.48 + 0.11 * (onset - 3.3) + 0.65 * (loudness - 0.82)
    sounds, feels = [], []
    if not (relaxed == 0.809 and electronic == 0.979):
        energy += 0.24 * aggressive + 0.13 * party - 0.16 * unplugged
        if aggressive > 0.88:
            feels.append("tense")
        elif relaxed > 0.9 and energy < 0.42:
            feels.append("calm")
        elif happy > 0.9 and sad < 0.3:
            feels.append("bright")
        elif sad > 0.85 and happy < 0.3:
            feels.append("wistful")
        if voice > 0.85:
            sounds.append("vocals")
        if unplugged > 0.94 and electronic < 0.2:
            sounds.append("acoustic")
    if (bpm < 90 and energy > 0.55) or (bpm > 120 and energy < 0.43):
        pace = ""
    # The audit found the energy and mood predictions unreliable. Keep them reproducible
    # for the comparison, never present them to listeners in the bundled table.
    if experiment:
        return pace, max(5, min(95, round(energy * 100))), feels, sounds, year(date)
    return pace, "", [], sounds, year(date)


def normalize(pairs, binary):
    pairs = sorted(set(pairs))
    text = "".join(f"{a}\t{t}\n" for a, t in pairs)
    keys = subprocess.check_output([binary], input=text.encode()).decode().split("\n")[:-1]
    return dict(zip(pairs, keys, strict=True))


def main(args):
    groups = list(wiki())
    chart = list(read("recordings.jsonl.gz"))
    def pair(artist, title):
        return (re.split(r" (?i:feat\.?|featuring|ft\.?) ", artist)[0], title)
    edits = []
    if not args.automatic:
        with (HERE / "selections.psv").open(encoding="utf-8") as f:
            edits = list(csv.reader(f, delimiter="|"))
        if not args.before_review:
            with (HERE / "reviewed.psv").open(encoding="utf-8") as f:
                edits.extend(csv.reader(f, delimiter="|"))
    extended = not (args.baseline or args.before_review or args.automatic or args.experiment)
    entries = list(annotations.annotations()) if extended else []
    pairs = [(r[0], r[1]) for r in groups + edits]
    extra = list(annotations.danish()) if extended else []
    pairs.extend(p for p, _, _ in entries)
    pairs.extend(p for p, _ in extra)
    pairs.extend(pair(r[i], r[i + 1]) for r in chart for i in [2, 4])
    def valid(p):
        return all(s.strip() and len(s) <= 150 and not re.search(r"[\x00-\x1f]", s) for s in p)
    with tempfile.TemporaryDirectory() as temp:
        binary = Path(temp) / "normalize"
        # What follows is about the app's Track, which isn't here.
        normalizer = Path(temp) / "SongTitle.swift"
        normalizer.write_text(args.normalizer.read_text(encoding="utf-8").split("\nextension Track {")[0], encoding="utf-8")
        subprocess.run(["swiftc", "-j", "1", "-O", "-swift-version", "6", normalizer,
                        HERE / "main.swift", "-o", binary], check=True)
        keys = normalize(filter(valid, pairs), binary)
    candidates = collections.defaultdict(list)
    for artist, title, item in groups:
        if key := keys.get((artist, title)):
            candidates[key].append(item)
    rows = {}
    for key, items in candidates.items():
        dates = [i[0] for i in items]
        if max(dates) - min(dates) > 1:
            continue
        labels = sorted(set(g for i in items for g in i[2]))[:4]
        rows[key] = [min(dates), unique(i[1] for i in items), labels, "", "", [], [],
                     unique(i[3] for i in items), "c"]
    used = set()
    for r in sorted(chart, key=lambda x: -x[1]):
        key = keys.get(pair(r[2], r[3]))
        if not key or key != keys.get(pair(r[4], r[5])) or key in used:
            continue
        levels = acoustic(r, args.experiment)
        if not levels:
            continue
        pace, energy, feels, sounds, date = levels
        if not (pace or energy or feels or sounds):
            continue
        row = rows.setdefault(key, [date, "", [], "", "", [], [], "", "m"])
        if date and row[0] and abs(date - row[0]) > 1:
            continue
        row[3:7], row[8] = [pace, energy, feels, sounds], "m"
        used.add(key)
    curated = set()
    for artist, title, date, lang, styles, pace, energy, feels, sounds in edits:
        key = keys[artist, title]
        assert key and key not in curated and year(date) and 0 <= int(pace) <= 100 and 0 <= int(energy) <= 100
        curated.add(key)
        work = rows[key][7] if key in rows else ""
        rows[key] = [date, lang, styles, pace, energy, feels, sounds, work, "c"]

    if extended:
        annotations.apply(rows, keys, curated, entries)

    for pair, row in extra:
        if not keys[pair]:
            raise ValueError(f"Cannot identify {pair}")
        rows.setdefault(keys[pair], row)
    write_table(args.output, rows)
    print(len(rows), "songs,", args.output.stat().st_size, "bytes,", len(used), "acoustic matches,",
          len(curated), "selections,", len(entries), "new assessments")
    for n, label in enumerate(["year", "language", "genres", "pace", "energy", "feels", "sounds", "work"]):
        print(label, sum(bool(row[n]) for row in rows.values()))


def write_table(output, rows):
    def field(value):
        return ",".join(value) if isinstance(value, list) else str(value)
    records = sorted(("\t".join(map(field, [key] + row))).encode() for key, row in rows.items())
    offsets = [12 + 4 * len(rows)]
    for record in records:
        offsets.append(offsets[-1] + len(record))
    assert 0 < len(records) and offsets[-1] <= 2_499_999
    header = struct.pack(f"<4sI{len(offsets)}I", b"SNG1", len(records), *offsets)
    output.write_bytes(header + b"".join(records))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--normalizer", type=Path, default=ROOT / "Mai/Core/Songs/SongTitle.swift")
    parser.add_argument("--baseline", action="store_true", help="rebuild the 182-selection library")
    parser.add_argument("--before-review", action="store_true", help="omit post-audit corrections")
    parser.add_argument("--experiment", action="store_true", help="reproduce rejected energy and mood estimates")
    parser.add_argument("--automatic", action="store_true", help="omit editorial selections for evaluation")
    main(parser.parse_args())
