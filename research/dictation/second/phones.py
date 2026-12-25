"""Surface reading from the same eSpeak NG phonemizer, never audio output."""
import ctypes as c,json,espeakng_loader,subprocess
from pathlib import Path
assert subprocess.check_output(["osascript","-e","output muted of (get volume settings)"]).strip()==b"true"
es=espeakng_loader.load_library()
assert es.espeak_Initialize(2,0,str(Path(espeakng_loader.get_data_path()).parent).encode(),0)==22050
es.espeak_TextToPhonemes.restype=c.c_char_p
for row in json.load(open("work/r2/audit.json")):
    if not row['voice'].startswith('es-'):continue
    assert es.espeak_SetVoiceByName(row['voice'][3:].encode())==0
    data=c.c_char_p(row["text"].encode())
    bits=[]
    while data.value:bits.append(es.espeak_TextToPhonemes(c.byref(data),1,2).decode())
    print(row["id"],' '.join(bits),sep='\t')
