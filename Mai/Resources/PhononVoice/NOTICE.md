# Mai's voice

- **Model:** [Phonon 31m](https://huggingface.co/gradium/phonon-31m-en) and its voices by Gradium, built on Kyutai's Pocket TTS and Mimi. Apache-2.0.
- **Core ML conversion:** [FluidInference/pocket-tts-coreml](https://huggingface.co/FluidInference/pocket-tts-coreml) by Fluid Inference, folder `phonon/phonon-31m-en`, revision `c2e998e269e4d4b51f74061faddb8450cd8f9a9a`. Apache-2.0. The files are unmodified. Only six of the voices are included.
- **Swift host:** `Mai/Services/Voice/Neural/PhononEngine.swift` and `SentencePieceTokenizer.swift` are adapted from [FluidAudio](https://github.com/FluidInference/FluidAudio) v0.18.6 by Fluid Inference. Apache-2.0. They were rewritten for this one model, with a shared state per app, a single speaking queue and a smaller tokenizer.

The Apache-2.0 license text is in `LICENSE`, which `scripts/fetch-voice.sh` downloads with the model.

Speech from this model is synthetic. Mai says so in Settings. Don't use it to imitate a real person.
