"""One paired evaluation. Word boundaries and accents count, capitalization and punctuation do not."""
import csv
import json
from pathlib import Path
import re
import statistics
import subprocess
import sys
import unicodedata

def fold(s):
    return " ".join(re.findall(r"[^\W_]+", unicodedata.normalize("NFC",s).casefold().replace("&", " and ")))

def named(row, text):
    return (" "+fold(row["name"])+" ") in (" "+fold(text)+" ")

def evaluate(split, files):
    gold = {r["id"]:r for r in json.loads(Path("work/"+split+".json").read_text())}
    groups = []
    for src in files:
        with open(src) as f:
            groups.append({x[0]:x[1:] for x in csv.reader(f, delimiter="\t", quoting=csv.QUOTE_NONE)})
    ids = sorted(set(gold).intersection(*groups))
    if split == "hidden":
        assert len(ids)==408 and all(len(g)==408 for g in groups)
    names = [i for i in ids if gold[i]["name"]]
    controls = [i for i in ids if i not in names]
    frames = r"^(?:play something by|play the song|spil noget med|spil sangen|noget med|something like|more by|no i said|nej jeg sagde|who sings|hvem synger|put on|queue|play|spil) "
    print("counts", len(ids), "names", len(names), "controls", len(controls))
    for file,group in zip(files, groups):
        queries = [re.sub(frames,"",fold(group[i][-1])) for i in names]
        hits = subprocess.check_output(["work/find"],input="\n".join(queries)+"\n",text=True).splitlines()
        assert len(hits) == len(names)
        found = [i for i,result in zip(names,hits) if fold(gold[i]["name"]) == fold(result.split("\t")[gold[i]["kind"]=="song"])]
        print(file,"found",len(found))
        for key in ["all","clean","room","music","chatter","en","da","artist","song"]:
            subset = [i for i in names if key=="all" or key in (gold[i]["mix"],gold[i]["lang"],gold[i]["kind"])]
            print(key, str(sum(named(gold[i],group[i][-1]) for i in subset))+"/"+str(len(subset)),end="  ")
        def exact(g,i):
            return fold(g[i][-1])==fold(gold[i]["text"])
        damaged = [i for i in controls if exact(groups[0],i) and not exact(group,i)]
        print("\ncontrols exact",sum(exact(group,i) for i in controls),"lost", damaged)
        if split=="hidden":
            for col in [1,2,4]:
                values = [float(group[i][col]) for i in ids[:24] if float(group[i][col])>=0]
                print(["","setup","first","","final"][col],len(values),statistics.median(values),sorted(values)[int(.9*len(values))])
            print("introduced target on control", [i for i in controls if any(named(gold[j],group[i][-1]) and not named(gold[j], groups[0][i][-1]) for j in names)])
    if split=="hidden":
        for i in ids:
            row = gold[i]
            print(i, row["name"] or "-", row["text"], *[g[i][-1] for g in groups], sep="\t")

if __name__=="__main__":
    evaluate(sys.argv[1], sys.argv[2:])
