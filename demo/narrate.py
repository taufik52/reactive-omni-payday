"""Generate Payday demo narration with Cipoz's cloned voice (F5-TTS v1 Base, CPU).
One model load, six sentence clips -> demo/audio/s01.wav .. s06.wav.
Mirrors the proven driver in ~/workspace/f5-tts-cipoz/clone_cipoz.py.
Run: ~/workspace/.venv-f5tts/bin/python demo/narrate.py
"""
import os

# NOTE: do NOT force HF_HUB_OFFLINE — the F5TTS model file in the local cache
# is an interrupted partial download (~1.14 GB of ~1.26 GB) and must resume
# from Hugging Face through the egress proxy. Run with no_proxy/NO_PROXY
# unset (their bracketed IPv6 entries break httpx proxy parsing).

import torch
import torchaudio
import soundfile as sf

def _load(path, **kw):
    data, sr = sf.read(path, dtype="float32", always_2d=True)
    return torch.from_numpy(data.T.copy()), sr

torchaudio.load = _load

from f5_tts.api import F5TTS

REF = "/home/hatch/workspace/f5-tts-cipoz/ref.wav"
REF_TEXT = "Tes satu dua tiga empat lima enam, tes tes."
OUT = "/home/hatch/workspace/reactive-omni-buildathon/demo/audio"
os.makedirs(OUT, exist_ok=True)

SENTENCES = {
    "s01": "Paying someone every month on-chain still needs a bot, a keeper, or a cron job.",
    "s02": "Payday removes all three. Fund once, and Reactive Network pays on schedule, forever.",
    "s03": "A reactive contract on Lasna listens to the network's own Cron ticks. When a payment is due, it asks for a callback to a vault on Sepolia, which pays out. No off-chain code anywhere.",
    "s04": "Schedule zero: one hundred PAYD tokens to the recipient, every tick. The vault holds ten thousand PAYD.",
    "s05": "Nine ticks, nine payments, nine hundred PAYD, and no one sent a single transaction. The loop ran by itself.",
    "s06": "Payday. Set it and forget it. Built on Reactive Network.",
}

if __name__ == "__main__":
    tts = F5TTS(model="F5TTS_v1_Base", device="cpu")
    print("model loaded", flush=True)
    for key, text in SENTENCES.items():
        out = f"{OUT}/{key}.wav"
        if os.path.exists(out):
            print(f"skip {key} (exists)", flush=True)
            continue
        wav, sr, spec = tts.infer(
            ref_file=REF, ref_text=REF_TEXT, gen_text=text, file_wave=out
        )
        print(f"OK {key}: {tuple(wav.shape)} sr={sr} -> {out}", flush=True)
    print("DONE narration", flush=True)
