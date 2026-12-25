"""One local Apple generation at a time. Exit if another judge build has priority."""
from pathlib import Path
import subprocess as sp,sys,time
def occupied():
    # Report only a busy flag, never another worker's arguments.
    return sp.run(['pgrep','-if','[x]codebuild.*[j]udge|[j]udge.*[x]codebuild'],stdout=sp.DEVNULL).returncode==0
dest=Path("apple-out")
done=set(x.split('|')[0] for x in (dest.read_text().splitlines() if dest.exists() else []))
for item in Path("sample.txt").read_text().splitlines():
    key=item.split('|')[0]
    if key in done: continue
    if occupied():
        print('Deferring to the judge');break
    begin=time.monotonic()
    try:
        p=sp.run(['./apple'],capture_output=True,text=True,input=item+'\n',timeout=40)
    except sp.TimeoutExpired:
        print("Model timeout",key,flush=True)
        with open("timeouts","a") as f: print(key,file=f)
        break
    assert p.returncode==0 and p.stdout.strip().startswith(key+'|')
    with dest.open('a') as f: f.write(p.stdout)
    print(key,len(done)+1,round(time.monotonic()-begin,1),flush=True)
    done.add(key)
    if '|error|' in p.stdout or time.monotonic()-begin>15:break
