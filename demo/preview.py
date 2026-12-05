"""Render one mid-point frame per segment to demo/preview/ for visual check."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_demo as B

OUT = os.path.join(B.DEMO, "preview")
os.makedirs(OUT, exist_ok=True)
fns = [B.seg_title, B.seg_problem, B.seg_payoff, B.seg_arch, B.seg_setup, B.seg_proof, B.seg_close]
for i, fn in enumerate(fns):
    # mid-segment and late-segment frames to check animations
    for tag, p in (("mid", 0.5), ("late", 0.95)):
        img = fn(p, 5.0, 10.0)
        path = os.path.join(OUT, f"seg_{i:02d}_{B.SEG_NAMES[i]}_{tag}.png")
        img.save(path)
        print("saved", path, flush=True)
print("DONE preview", flush=True)
