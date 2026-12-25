from pathlib import Path
from scipy.signal import resample_poly
import wave,sys,numpy as np
for file in sys.argv[1:]:
    with wave.open(file) as w:
        assert w.getnchannels()==1 and w.getframerate()==22050 and w.getsampwidth()==2
        x=np.frombuffer(w.readframes(w.getnframes()),dtype="<i2").astype(np.float32)/32768
    resample_poly(x,320,441).astype("<f4").tofile(f"work/r2/{Path(file).stem}.f32")
