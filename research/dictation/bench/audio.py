"""Generate disposable synthetic mono WAVs. No audio device is opened."""
import ctypes as c
import json
from pathlib import Path
import subprocess
import sys
import wave

import espeakng_loader
import numpy as np

assert subprocess.check_output(["osascript", "-e", "output muted of (get volume settings)"]).strip() == b"true"
rate = 22050
es = espeakng_loader.load_library()
assert es.espeak_Initialize(2, 0, str(Path(espeakng_loader.get_data_path()).parent).encode(), 0) == rate
parts = []

@c.CFUNCTYPE(c.c_int, c.c_void_p, c.c_int, c.c_void_p)
def grab(data, n, events):
    if data:
        parts.append(c.string_at(data, 2*n))
    return 0

es.espeak_SetSynthCallback(grab)

def speak(voice, speed, text, key=None):
    if voice.startswith("es-"):
        assert es.espeak_SetVoiceByName(voice[3:].encode()) == 0
        assert es.espeak_SetParameter(1, speed, 0) == 0
        parts.clear()
        buf = text.encode()
        assert es.espeak_Synth(buf, len(buf)+1, 0, 1, 0, 1, None, None) == 0
        data = b"".join(parts)
    else:
        file = Path("work/" + key + ".raw")
        hz = np.fromfile(file, count=1, dtype="<f8")[0]
        samples = np.fromfile(file, offset=8, dtype="<f4")
        x = np.interp(np.arange(0, len(samples), hz/rate), np.arange(len(samples)), samples)
    if voice.startswith("es-"):
        x = np.frombuffer(data, dtype="<i2").astype(float)
    active = np.where(abs(x) > np.max(abs(x)) * 0.008)[0]
    return x[active[0]:active[-1]+1]

def unit(x):
    return x / np.sqrt(np.mean(x*x))

def song(n):
    t = np.arange(n) / rate
    beat = t % .5
    root = np.take([110, 82.4, 87.3, 98], (t // 1).astype(int)%4)
    kick = 1.5*np.sin(360*beat)*np.exp(-beat*18)
    return kick + sum(np.sin(2*np.pi*root*f*beat) * np.exp(-beat*4) for f in [1,2,3,5,6])

babble = sum(np.resize(unit(speak(v, 176, s)), 8*rate) for v,s in [
    ("es-en", "I'm just going over there for a couple of minutes"),
    ("es-en-us", "Do you have enough chairs for everyone at the table"),
    ("es-da", "Vi ses igen i morgen når vi alle er kommet hjem")])

def render(i, row):
    x = unit(speak(row["voice"], row["rate"], row["text"], row["id"]))
    x = np.pad(x, (int(.08*rate), int(.18*rate)))
    if row["mix"] != "clean":
        original = x.copy()
        for ms, strength in [(19,.36), (34,.25), (49,-.19), (83,.13), (122,.08), (160,-.05)]:
            k = int(ms*rate/1000)
            x[k:] += original[:-k]*strength
    if row["mix"] in ("music","chatter"):
        other = song(len(x)) if row["mix"] == "music" else np.resize(np.roll(babble,i*741), len(x))
        x = unit(x) + unit(other)*10**(-[8,12,16][i%3]/20)
    with wave.open("work/"+row["id"]+".wav", "wb") as f:
        f.setparams((1,2,rate,0,"NONE",""))
        f.writeframes((x*28500/np.max(abs(x))).astype("<i2").tobytes())

for arg in sys.argv[1:]:
    for i, row in enumerate(json.loads(Path("work/"+arg+".json").read_text())):
        render(i, row)
    print("Rendered", arg, flush=True)
