"""One greedy short-utterance decode per model. Never pass gold languages to the recognizers."""
from pathlib import Path
import numpy as np
import sys,os,time,subprocess
os.environ.update(HF_HUB_OFFLINE="1",TRANSFORMERS_OFFLINE="1",HF_HUB_DISABLE_TELEMETRY="1")
def idle():
    if subprocess.run(["pgrep","-x","LeagueofLegends"],stdout=subprocess.DEVNULL).returncode!=1: sys.exit(2)
idle()
import mlx.core as mx
mx.set_cache_limit(160*1024*1024)
w=Path('work/r2')
which=sys.argv[1]
hints=(w/sys.argv[2]).read_text().splitlines()[1:35] if sys.argv[2]!='none' else []
t=time.monotonic()
if which=="qwenauto": hints=[]
if which.startswith("qwen"):
    from mlx_audio.stt import load
    model=load(str(w/'models/qwen3-asr'))
    def transcribe(x):
        return model.generate(audio=x,max_tokens=36,temperature=0,hotwords=hints or None).text
else:
    from mlx_whisper.load_models import load_model
    from mlx_whisper.audio import log_mel_spectrogram,pad_or_trim
    from mlx_whisper.decoding import decode, DecodingOptions
    root=w/'models/whisper'
    if not (root/'weights.safetensors').exists(): (root/'weights.safetensors').symlink_to('model.safetensors')
    model=load_model(str(root),mx.float16)
    opts=DecodingOptions(prompt=', '.join(hints) or None,sample_len=36,without_timestamps=True)
    def transcribe(x):
        mel=log_mel_spectrogram(pad_or_trim(mx.array(x)),n_mels=128)
        return decode(model,mel,opts).text
print('Load',time.monotonic()-t,file=sys.stderr)
for i in sys.argv[3:]:
    idle()
    x=np.fromfile(w/(i+'.f32'),dtype='<f4')
    t=time.monotonic()
    text=transcribe(x)
    print(i,round(time.monotonic()-t,5),mx.get_peak_memory(),' '.join(text.split()),sep='\t',flush=True)
