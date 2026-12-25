"""Explicit Mac-only download for a consenting reproduction. Verify Git blobs and LFS SHA-256."""
import concurrent.futures, hashlib, json, subprocess
from pathlib import Path
models = Path("work/r2/models")
specs = {
 "FluidInference/parakeet-tdt-0.6b-v3-coreml": ("7dd20fe6b1797d35f5e3307e8b1732d9a178edfe", "tdt", {"Preprocessor.mlmodelc","Encoder_v2.mlmodelc","Decoder.mlmodelc","JointDecisionv3.mlmodelc","parakeet_vocab.json"}),
 "FluidInference/parakeet-ctc-110m-coreml": ("accdafd8cf8a2ff1cabe3c11e54416b405d409aa", "ctc", {"AudioEncoder.mlmodelc","MelSpectrogram.mlmodelc","vocab.json","tokenizer.json","config.json"}),
 "mlx-community/whisper-large-v3-turbo-4bit": ("0f058d38170d183f9fdee07908f5b515d91793a8","whisper",{"model.safetensors","config.json","multilingual.tiktoken"}),
 "mlx-community/Qwen3-ASR-0.6B-4bit": ("313d850181767edf09f00a9c289becca70e58cd0","qwen3-asr",None)
}
curl = ["curl","--fail","--silent","--show-error","--retry","3","--location"]
def fetch(args):
    url, file, meta = args
    file.parent.mkdir(parents=True, exist_ok=True)
    if not file.exists() or file.stat().st_size != meta["size"]:
        subprocess.run(curl+[url,"-o",str(file)], check=True)
    assert file.stat().st_size == meta["size"],file
    if "lfs" in meta:
        with file.open("rb") as f: assert hashlib.file_digest(f,"sha256").hexdigest()==meta["lfs"]["sha256"]
    else:
        assert hashlib.sha1(f'blob {meta["size"]}\0'.encode()+file.read_bytes()).hexdigest()==meta["blobId"]
jobs=[]
for repo,(rev,label,allowed) in specs.items():
    data=json.loads(subprocess.check_output(curl+[f"https://huggingface.co/api/models/{repo}/revision/{rev}?blobs=true"]))
    assert data["sha"]==rev and data["cardData"]["license"] in ("cc-by-4.0","apache-2.0")
    selected=[]
    for item in data["siblings"]:
        path=item["rfilename"]
        if allowed and path.split("/")[0] not in allowed: continue
        if not allowed and not path.endswith((".txt",".json",".safetensors")): continue
        assert ".." not in path and not path.startswith("/")
        selected.append((f"https://huggingface.co/{repo}/resolve/{rev}/{path}", models/label/path,item))
    print(label,len(selected),sum(x[2]["size"] for x in selected),flush=True)
    jobs.extend(selected)
assert sum(x[2]["size"] for x in jobs)<3000000000
with concurrent.futures.ThreadPoolExecutor(4) as pool:list(pool.map(fetch,jobs))
print("Verified",len(jobs))
