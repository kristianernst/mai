"""Score production Swift lookups against the frozen references, including missing rows."""
import collections
import csv
import hashlib
import json
from pathlib import Path
import re
import sys

from annotations import FEELS, PASSES, annotations
from genre import HERE, read_table

METHODS = ["Before", "Genre", "After"]


def fixture(name):
    with (HERE / name).open(encoding="utf-8") as file:
        return list(csv.DictReader(file, delimiter="\t" if name.endswith(".tsv") else "|"))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def fraction(num, den):
    return f"{num}/{den} ({num/den:.0%})" if den else "—"


def level(result, key):
    if key not in result:
        return None
    v = result[key]["value"]
    return 1 if v <= .35 else 3 if v >= .65 else 2


def prediction(item):
    facts = item.get("facts") or {}
    return (level(facts, "pace"), level(facts, "energy"), [s["name"] for s in facts["feels"]] if facts else [])


def references():
    for name,expected in {
        "frozen.tsv": "57a5287336f53eec9dc4301eb4c02dad0205a468b2ac6dd3923bd53acb11a703",
        "tempo.tsv": "fd575c8aac8aad76352dc08dc1a37c63110b5bfe1c669a4d723602901948777c",
        "judgments.txt": "34e0d7aac0ae50bc28596aad89f205ba6729bddc34f8027cd45679f2e1c20e07",
        "requests.psv": "7224d418cad63308141ae67a0096a23c08b751de9510b385e23e6e19b670bf81",
    }.items():
        assert digest(HERE/name) == expected, name
    data = fixture("frozen.tsv")
    prior = {(r["artist"], r["title"]): r for f in ["sample.psv", "holdout.psv"] for r in fixture(f)}
    answers = (HERE / "judgments.txt").read_text().splitlines()
    for i, (row, line) in enumerate(zip(data, answers, strict=True), 1):
        number, code = line.split()
        assert int(number) == i and re.fullmatch(r"[123][123][bpwstdc]{1,3}|-", code)
        if code != "-":
            row["blind"] = (int(code[0]), int(code[1]), [FEELS[c] for c in code[2:]])
        legacy = prior.get((row["artist"], row["title"]))
        if legacy:
            row["prior"] = (["", "slow", "mid", "fast"].index(legacy["pace"]),
                            ["", "low", "mid", "high"].index(legacy["energy"]), legacy["feel"].split(","))
    assert len({r["key"] for r in data}) == len(data) >= 200
    assert sum(r["language"] == "da" for r in data) >= 30
    assert sum("prior" in r for r in data) == len(prior)
    return data


def groups(rows):
    yield "All", rows
    for axis in ["year", "language", "reach"]:
        bucket = collections.defaultdict(list)
        for row in rows:
            name = row[axis] or "unknown"
            if axis == "year" and row[axis]:
                name = row[axis][:3]+"0s"
            bucket[name].append(row)
        for key in sorted(bucket):
            yield f"{axis} {key}", bucket[key]


def metrics(rows, ref, method):
    pairs = [(r[ref], prediction(r[method])) for r in rows if ref in r]
    result = [str(len(rows)), str(len(pairs)), str(sum(bool(p and e and f) for _, (p,e,f) in pairs))]
    for axis in [0, 1]:
        gaps = [abs(a[axis] - b[axis]) for a,b in pairs if b[axis]]
        result.extend([fraction(gaps.count(0),len(gaps)), fraction(sum(g<=1 for g in gaps),len(gaps))])
    precision = [f in a[2] for a,b in pairs for f in b[2]]
    result.append(fraction(sum(precision),len(precision)))
    return result


def line(*fields):
    print("| " + " | ".join(str(v).replace("|", "∣") for v in fields) + " |")


def header(*fields):
    print()
    line(*fields)
    line(*(len(fields)*["---"]))


def scores(title, rows, ref="blind", split=False):
    print(f"\n## {title}")
    header("Group","Table","N","Rated","All 3","Pace","±1","Energy","±1","Feel precision")
    for group,part in groups(rows) if split else [("All",rows)]:
        for method in METHODS:
            line(group,method,*metrics(part,ref,method))


def tempo_report(rows, misses):
    def band(bpm):
        return 1 if bpm<=85 else 3 if bpm>=125 else 2
    print("\n## CC0 tempo check")
    print("""
These are algorithmic pulses. Strict uses the reported BPM. Fold once below 65 or above 170.
The permissive column accepts any of half, original or double between 55 and 200.
It is an upper bound and can credit competing interpretations of the same pulse.
Earlier measured pace derives from this source. Only an independently annotated pace is a separate judgment.""")
    header("Group","Table","N","Strict","Folded","Folded ±1","Compatible")
    overlap = [r for r in rows if prediction(r["Before"])[0] and prediction(r["After"])[0]]
    for group,part in [*groups(rows), ("Both before and after answer", overlap)]:
        for method in METHODS:
            tested = []
            for r in part:
                got = prediction(r[method])[0]
                if not got:
                    continue
                bpm = float(r["bpm"])
                folded = band(bpm/2 if bpm>170 else 2*bpm if bpm<65 else bpm)
                compatible = {band(v) for v in (bpm/2,bpm,bpm*2) if 55<=v<=200}
                tested.append((got==band(bpm),got==folded,abs(got-folded)<=1,got in compatible))
                if group == "All" and got != folded:
                    misses.writerow(["tempo",method,r["artist"],r["title"],"pace",f"{folded} ({bpm} BPM)",got])
            line(group,method,len(part),*(fraction(sum(t[i] for t in tested),len(tested)) for i in range(4)))


def log_errors(rows, writer):
    for r in rows:
        for ref in ["blind","prior"]:
            if ref not in r:
                continue
            p,e,feels = r[ref]
            for method in METHODS:
                a,b,labels = prediction(r[method])
                for name,want,got in [("pace",p,a), ("energy",e,b), ("feel",",".join(feels),",".join(labels))]:
                    if not got or (name == "feel" and all(f in feels for f in labels)) or got == want:
                        continue
                    writer.writerow([ref,method,r["artist"],r["title"],name,want,got])


def satisfies(row, clues):
    p,e,feels = row["blind"]
    labels = set(feels) | set(row["genres"].lower().split(","))
    labels.add(["", "slow", "mid", "fast"][p])
    if e == 1:
        labels.add("calm")
    elif e == 3:
        labels.add("upbeat")
    return clues <= labels


def requests(rows, out):
    print("""
## Request test

The 55 utterances have explicit clue sets. The real Swift RecallQuery.affinity scores each song.
This isolates the effect of replacing the table. Parsing, DJ sequencing, listener history and candidate
retrieval are outside the test. The answer key requires *all* clues from the blind judgment, with
gentle energy also acceptable for calm. Genres come from the frozen metadata or earlier references,
so genre correctness is not independently established. Only songs with a blind judgment enter a pool.
Per request take up to two matches and fill to 20 with nonmatches, ordered by SHA-256 of request and key.
All methods get identical inputs. Ties follow that same order, including all-zero ties. Rows without
any suitable song are reported separately. Pools and winners are in [pools.tsv](pools.tsv).""")
    header("Request","Before","Genre","After")
    totals = collections.Counter()
    returned = collections.Counter()
    correct = collections.Counter()
    wins = losses = attempted = 0
    with (out/"pools.tsv").open("w",encoding="utf-8") as file:
        writer=csv.writer(file, delimiter="\t",lineterminator="\n")
        writer.writerow(["request","id","artist","title","fits",*METHODS,"winner"])
        for index,q in enumerate(fixture("requests.psv")):
            text = q["request"]
            clues = {v.replace("_"," ") for v in q["clues"].split()}
            def order(row):
                return hashlib.sha256((text+"\t"+row["key"]).encode()).digest()
            candidates = sorted([r for r in rows if "blind" in r],key=order)
            positive = [r for r in candidates if satisfies(r,clues)][:2]
            if not positive:
                line(text,"No target","—","—")
                continue
            attempted += 1
            rest = [r for r in candidates if not satisfies(r,clues)]
            pool = sorted(positive + rest[:20-len(positive)],key=order)
            winners = {m:max(pool,key=lambda r:r[m]["scores"][index]) for m in METHODS}
            hit = {m:satisfies(r,clues) for m,r in winners.items()}
            totals.update(hit)
            for m, r in winners.items():
                if r[m]["scores"][index] > 0:
                    returned[m] += 1
                    correct[m] += hit[m]
            wins += hit["After"] and not hit["Before"]
            losses += hit["Before"] and not hit["After"]
            line(text,*(("✓ " if hit[m] else "✗ ")+winners[m]["title"] for m in METHODS))
            for r in pool:
                writer.writerow([text,r["id"],r["artist"],r["title"],int(satisfies(r,clues)),
                                 *(r[m]["scores"][index] for m in METHODS),
                                 ",".join(m for m in METHODS if winners[m] is r)])
    line("Correct first",*(fraction(totals[m],attempted) for m in METHODS))
    line("Nonzero winner",*(fraction(returned[m],attempted) for m in METHODS))
    line("Correct first with nonzero evidence",*(fraction(correct[m],attempted) for m in METHODS))
    print(f"\n{wins} gains, {losses} losses and {attempted-wins-losses} unchanged outcomes versus before.")
    assert attempted >= 40


def cross_check(rows):
    codes = {key:code for _,key,code in annotations()}
    frozen = {r["key"] for r in rows}
    answers = []
    skipped = overlap = 0
    with (PASSES/"check.tsv").open(encoding="utf-8") as file:
        for _, _, key, vote in csv.reader(file, delimiter="\t"):
            code = codes[key]
            if code.endswith("c"):
                continue  # selection depended on this second vote
            if vote == "-":
                skipped += 1
                continue
            overlap += key in frozen
            answers.append([code[0] == vote[0], code[1] == vote[1],
                            code[2] == vote[2], code[2] in vote[2:]])
    print("\n## Additional checks outside the calm selection rule")
    print(f"\n{len(answers)} rated, {skipped} abstentions. {overlap} rated songs also occur in the frozen set.")
    print("Different production contexts judged these controls without seeing the original codes. "
          "This post-freeze spot check did not change control labels. Do not pool it with the main results.")
    header("Exact pace", "Exact energy", "First feel", "Any accepted feel")
    line(*(fraction(sum(column), len(answers)) for column in zip(*answers)))


def run(out):
    old = read_table(out/"Before.bin")
    new = read_table(out/"After.bin")
    assert digest(out/"Before.bin") == "a4fa64d75a89105dee742b974e55f8542f841a1a69aee43c52a8f688ebd2af8e"
    assert set(old) <= set(new)
    assert sum(all(new[k][3:6]) for k in old) >= 10_000
    assert (out/"After.bin").stat().st_size < 2_500_000
    for k in old:
        row = new[k]
        assert old[k][:3]==row[:3] and old[k][6:8]==row[6:8]
        if old[k][4]:
            assert old[k]==row
    print("# Song audit\n")
    print(f"Before `{digest(out/'Before.bin')}`  ")
    print(f"After `{digest(out/'After.bin')}`  ")
    print(f"Frozen `{digest(HERE/'frozen.tsv')}`  ")
    print(f"Blind ratings `{digest(HERE/'judgments.txt')}`\n")
    print("All existing keys, years, genres, languages, sounds, dated work IDs and 182 original selections were checked for equality.")
    header("Field","Before","After")
    line("Bytes",*((out/(m+".bin")).stat().st_size for m in ["Before","After"]))
    line("Keys",len(old),len(new))
    for i,name in enumerate(["Year","Language","Genre","Pace","Energy","Feel","Sound","Work"]):
        line(name,*(sum(bool(r[i]) for r in rows.values()) for rows in [old,new]))
    line("All three",*(sum(all(r[3:6]) for r in rows.values()) for rows in [old,new]))
    chart = {r["key"] for r in fixture("tempo.tsv")}
    line("All three on matched chart keys",*(fraction(sum(all(rows[k][3:6]) for k in chart),len(chart))
                                             for rows in [old,new]))
    line("All three on Danish-language keys",*(fraction(sum(all(r[3:6]) for r in rows.values() if r[1]=="da"),
                                                       sum(r[1]=="da" for r in rows.values())) for rows in [old,new]))
    print("\n## Original catalogue coverage")
    print(f"\n{len(new)-len(old)} additional Danish keys are excluded from the following coverage split.")
    header("Group","Songs","All three before","All three after")
    for group,part in groups([dict(key=k,year=r[0],language=r[1],reach="catalogue") for k,r in old.items()]):
        if not group.startswith("reach"):
            line(group,len(part),*(fraction(sum(all(rows[r["key"]][3:6]) for r in part),len(part)) for rows in [old,new]))
    rows=references()
    tempo=fixture("tempo.tsv")
    for t in tempo:
        key=t["key"]
        t.update(year=old[key][0],language=old[key][1],reach="chart")
    for name,part in [("frozen",rows),("tempo",tempo)]:
        for method in METHODS:
            with (out/f"{method}-{name}.jsonl").open(encoding="utf-8") as file:
                for i,(r,item) in enumerate(zip(part,file,strict=True),1):
                    r[method]=json.loads(item)
                    r["id"]=i
    print("""
## How to read the results

See [the handover](HANDOVER.md) for cohort selection, rights, limitations and the reproducible command.
N includes unanswered items. Rated excludes missing references. All 3 counts rated songs with all axes returned.
Each ratio gives matches over attempts for one axis. A dash means no attempts.
Pace and energy have three bins. Within one step only detects swaps of extremes.
Feel counts individual predictions accepted by the reference, including extra labels in the denominator.
[Disagreements](misses.tsv) lists every attempted miss. Zero label coverage does not count as success.
The old references have one named feel. Blind ratings may accept up to three.
Genre predicts each axis from the most common judgments outside the entire frozen and tempo sets,
averaging per-genre class proportions and skipping genres with fewer than five training songs.""")
    scores("Blind agreement on the entire frozen set",rows,split=True)
    fresh = [r for r in rows if "prior" not in r]
    scores("Blind agreement without either earlier sample",fresh,split=True)
    scores("Blind agreement where both old and new table give pace, excluding earlier samples",
           [r for r in fresh if prediction(r["Before"])[0] and prediction(r["After"])[0]])
    scores("Blind agreement where both genre and new table answer",
           [r for r in fresh if all(all(prediction(r[m])) for m in ["Genre","After"])])
    print("\n## How often the first blind feel agrees, excluding both earlier samples")
    header("Predicted feel","Table","First listed","Any accepted")
    for feel in ["All",*sorted(FEELS.values())]:
        for m in METHODS:
            pairs=[(got,r["blind"][2]) for r in fresh if "blind" in r for got in prediction(r[m])[2]
                   if feel in ["All",got]]
            line(feel,m,fraction(sum(g==a[0] for g,a in pairs),len(pairs)),
                 fraction(sum(g in a for g,a in pairs),len(pairs)))
    for name in ["sample","holdout"]:
        scores(name+" against original references",[r for r in rows if r["set"]==name],"prior",True)
    with (out/"misses.tsv").open("w",encoding="utf-8") as file:
        writer=csv.writer(file, delimiter="\t",lineterminator="\n")
        writer.writerow(["reference","method","artist","title","axis","reference value","prediction"])
        log_errors(rows,writer)
        tempo_report(tempo,writer)
    cross_check(rows)
    requests(rows,out)


if __name__ == "__main__":
    run(Path(sys.argv[1]))
