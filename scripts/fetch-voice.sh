#!/usr/bin/env bash
# Downloads Mai's voice from a pinned revision and checks every file.
# Without it Mai still builds and speaks with the iPhone's standard voice.
set -euo pipefail
cd "$(dirname "$0")/.."
DEST="Mai/Resources/PhononVoice"
BASE="https://huggingface.co/FluidInference/pocket-tts-coreml/resolve/c2e998e269e4d4b51f74061faddb8450cd8f9a9a/phonon/phonon-31m-en"
SUMS="$(mktemp)"
trap 'rm -f "$SUMS"' EXIT
cat > "$SUMS" <<'SHA'
c71d239df91726fc519c6eb72d318ec65820627232b2f796219e87dcf35d0ab4  LICENSE
15f402005db3f2cf2274cfa6173c3661ee906111b2a7722d967af30e188e32d8  arch.json
1010476e005ac8b08a2fb3d73d853327148d818ec09e4df99611840233081fac  constants_bin/bos_emb.bin
4a41cf481b98ddad78ec6f50dda7eca2a5033ea75cd1fa54d7381231d65818e7  constants_bin/text_embed_table.bin
82e4572006d64d483317074c22c368e87779640b6f3a9dcd07b7caae32b030ce  constants_bin/tokenizer.model
12f9e3aea28056a789b9a35c7ffcb6eeb53a607d8358998c1d25a41fdc49ee17  mimi_decoder.mlmodelc/analytics/coremldata.bin
89525846d461c4dbc7a593c9719bfee18a7284b8d11f464d8860f37199dc875a  mimi_decoder.mlmodelc/coremldata.bin
f6ca7ee07fe0cacb6fea7558a1f5c8b10ed80e8e94f965585946326f731db830  mimi_decoder.mlmodelc/model.mil
fc998dd13becc51a05e74b2f7efd4bc0f05defafdc6baefe0a424ee6f7427e5a  mimi_decoder.mlmodelc/weights/weight.bin
9675b15fd9d221ea935df8f9ed60698735e14a5855693c65de2a125efab3b62c  pocket_state.json
931c1ec027815fbcfd55c4757a3d21c3c46ad12586a366ec24b16ed64e8439ef  pocket_state.mlmodelc/analytics/coremldata.bin
10091f1e21e7be6ad7be9f7509697b8ff075cdce3806f2eef3f582f5d45556c2  pocket_state.mlmodelc/coremldata.bin
70df3c50476ba5c9526bfc3e5a9f8a2d2912652bb8d4a41f91904f45a1d23070  pocket_state.mlmodelc/model.mil
cbe7fe8d1843021a9ad2995fda682ef85f949290ef65a58b8976b2c2e2a64502  pocket_state.mlmodelc/weights/weight.bin
7ce9388b0e5122009280be57d0ce0a46151e92e1a1ec927f88e386b9e6d402a0  voices/en_gb_Hugh.safetensors
be1231af76129234ff1aa8b7d03531e2c1410d6599eb085c0e9bc7335bd79eb4  voices/en_gb_Maeve.safetensors
3fb875c9b120b314d7dac804812aeaf50f5d0c6e3a8be798951b792483078cd1  voices/en_us_Easton.safetensors
c79e69a6f8228c6e31dd5ae9e573a79ab23abfc0d9140f62e57e123f10a41822  voices/en_us_Juniper.safetensors
b32ba16219f3908461dcdeddd2aa9bf4e85a46fa165065b30a6e022476231684  voices/en_us_Micah.safetensors
d867f9f751360f32540c0cfb32055f95b607e51f1b023b429edd739de2ad04ef  voices/en_us_Zoey.safetensors
SHA
mkdir -p "$DEST"
cd "$DEST"
if shasum -a 256 --status -c "$SUMS" 2>/dev/null; then echo "Mai's voice is already here."; exit 0; fi
awk '{print $2}' "$SUMS" | xargs -P 6 -I{} sh -c 'mkdir -p "$(dirname "$1")" && curl -fsSL --retry 3 -o "$1" "$0/$1"' "$BASE" {}
shasum -a 256 --quiet -c "$SUMS"
echo "Mai's voice is ready."
