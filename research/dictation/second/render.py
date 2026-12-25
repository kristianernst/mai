"""Combine clean multilingual takes, then run all rows through the original room simulator."""
import sys,json
from pathlib import Path
import numpy as np
split=sys.argv.pop()
sys.path.insert(0,"research/dictation/bench")
import audio
speak=audio.speak
rows=json.loads(Path(f'work/{split}.json').read_text())
native={r["id"]:r for r in rows if r["native"]}
def stitch(voice,rate,text,key):
    if key not in native:return speak(voice,rate,text,key)
    r=native[key]
    start=audio.unit(speak(voice,rate,r["prefix"],key))
    end=audio.unit(speak(r["origin"],rate,r["reading"],key+"n"))
    return np.concatenate([start,np.zeros(round(.065*audio.rate)),end])
audio.speak=stitch
for i,r in enumerate(rows):audio.render(i,r)
