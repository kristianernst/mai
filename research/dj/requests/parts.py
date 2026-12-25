"""parts.py split cases.txt | parts.py join cases.txt result.json | parts.py show result.json [ids...]"""
import json
import os
import sys

C = "/tmp/mai-probe/cases/part-%d"


def rows(path):
    return [line for line in open(path).read().split("\n") if line.strip()]


if sys.argv[1] == "split":
    all_rows = rows(sys.argv[2])
    for i in range(3):
        open(C % i + ".txt", "w").write("\n".join(all_rows[i::3]))
elif sys.argv[1] == "join":
    found = {}
    for i in range(3):
        for path in (C % i + ".json", C % i + ".json.partial"):
            if os.path.exists(path):
                found.update({c["id"]: c for c in json.load(open(path))})
                break
    order = [row.split("|")[0] for row in rows(sys.argv[2])]
    json.dump([found[i] for i in order if i in found], open(sys.argv[3], "w"))
    print(len(found), "of", len(order))
else:
    for c in json.load(open(sys.argv[2])):
        if len(sys.argv) > 3 and c["id"] not in sys.argv[3:]:
            continue
        songs = ([c["now"]] if c["now"] else []) + c["queue"]
        print("%s %s  [%s] %.1fs %d “%s”\n     %s" % (c["id"], c["said"][:60], c["wanted"][:30], c["seconds"], len(songs), " / ".join(c["reply"])[:170], " | ".join(s[:40] for s in songs[:8])))
