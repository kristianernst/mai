"""Generate each anonymous sheet afresh from the frozen outputs. No arm in display."""
import csv, json, random, re, sys
from pathlib import Path
here = Path(__file__).resolve().parent
cases = list(csv.DictReader((here / "requests.tsv").open(), delimiter="\t"))
arms = ["old","plain","new"]

packed = here / "answers.jsonl"
entries = {(d["arm"], d["id"]):d for d in map(json.loads, packed.open())} if packed.exists() else {}

def answer(arm, row):
    if entries:
        return entries[arm,row["id"]]
    return json.loads((here / arm / (row["id"]+".json")).read_text())

def songs(answer):
    if answer["now"] in ("","(same)"):
        return []
    return ([answer["now"]] + answer["queue"])[:8]

def order(n):
    cards = [(a, row) for row in cases for a in arms]
    random.Random([7423291,9270413][n-1]).shuffle(cards)
    return cards

def show(track):
    title, _, artist = track.rpartition(" — ")
    title = re.sub(r"(?i)\s*\((?:feat\.|official|remaster|\d+ remaster).*?\)", "", title)
    return artist.split(", ")[0]+"/"+title

if __name__=="__main__":
    n, start, end = map(int,sys.argv[1:])
    for i, (arm, row) in enumerate(order(n)[start-1:end],start):
        queue = songs(answer(arm, row))
        print(i, row["current"].split(" / ")[0],row["request"]," | ".join(map(show,queue)) or "–")
