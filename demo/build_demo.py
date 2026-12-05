"""Build the Payday demo video (1920x1080, <3 min) — per-frame PIL animation.
Slides carry the real, verified on-chain proof (addresses, 9 Paid txs,
ticksSeen 9, recipient 900 PAYD). Narration (Cipoz's cloned voice, F5-TTS)
is read from demo/audio/s01..s06.wav; if a clip is missing, the segment
falls back to an estimated duration and the audio track uses silence, so the
video can still be built with on-slide captions.

Run: python3 demo/build_demo.py   (from the repo root)
Output: demo/payday-demo.mp4
"""
import math
import os
import subprocess
import sys
import wave
from functools import lru_cache

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEMO = os.path.join(ROOT, "demo")
AUDIO = os.path.join(DEMO, "audio")
SEGDIR = os.path.join(DEMO, "seg")
OUT = os.path.join(DEMO, "payday-demo.mp4")
W, H = 1920, 1080
FPS = 30

# ---------- verified on-chain facts (5 Dec 2026, read live) ----------
REACTIVE = "0xe34077dEf6BF9D789a270387595BC2a68c69Ef73"
VAULT = "0xbFB5efe6102aAF2CF65b3075c62EA73eCd9e65b4"
TOKEN = "0x97bC9a19153a87F62c06Ab1c5c3e32dF75150953"
RECIPIENT = "0x2F5b5D6Ce7d5EA9d919D68d3804E8E140A5f6A39"
PAID_FIRST = "0x9198af8fef29b53ea3090166460fac1652ba9d44a04d2826b8b08f80ae1c6059"
PAID_LAST = "0xa419235aa154e70089917ca28f87d56ae418dbc233ad94efe083ddcf5b2eb90b"
PAID_FIRST_BLOCK = 12273496
PAID_LAST_BLOCK = 12273564
TICKS = 9
RECIPIENT_PAYD = 900
VAULT_PAYD = 9100
REPO = "github.com/taufik52/reactive-omni-payday"

# ---------- style ----------
BG = (11, 18, 32)
PANEL = (19, 28, 46)
PANEL_LINE = (48, 70, 110)
TEXT = (229, 231, 235)
MUTED = (148, 163, 184)
ACCENT = (34, 211, 238)      # cyan
AMBER = (245, 158, 11)
GREEN = (52, 211, 153)
RED = (248, 113, 113)
DARK_TEXT = (11, 18, 32)

F_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
F_REG = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
F_MONO = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"
F_MONO_B = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf"


@lru_cache(maxsize=None)
def font(path, size):
    return ImageFont.truetype(path, size)


def wrap(draw, text, fnt, max_w):
    words = text.split()
    lines, cur = [], ""
    for w in words:
        t = (cur + " " + w).strip()
        if draw.textlength(t, font=fnt) <= max_w:
            cur = t
        else:
            if cur:
                lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    return lines


def center_text(draw, y, text, fnt, fill=TEXT):
    w = draw.textlength(text, font=fnt)
    draw.text(((W - w) / 2, y), text, font=fnt, fill=fill)
    return y + fnt.size * 1.25


def kicker(draw, text):
    f = font(F_BOLD, 30)
    draw.text((90, 56), text, font=f, fill=ACCENT)


def subtitle(draw, text, y=972):
    """Narration sentence as a bottom caption (two lines max)."""
    f = font(F_REG, 34)
    lines = wrap(draw, text, f, W - 240)
    total = len(lines) * 44
    yy = y - total + 44
    for ln in lines:
        center_text(draw, yy, ln, f, fill=MUTED)
        yy += 44


def fade_in(p, start=0.0, span=0.12):
    """0..1 progress of a fade-in that starts at `start` and lasts `span`."""
    if p <= start:
        return 0.0
    return min(1.0, (p - start) / span)


def ease(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


# ---------- narration ----------
SENTENCES = [
    "Paying someone every month on-chain still needs a bot, a keeper, or a cron job.",
    "Payday removes all three. Fund once, and Reactive Network pays on schedule, forever.",
    "A reactive contract on Lasna listens to the network's own Cron ticks. When a payment is due, it asks for a callback to a vault on Sepolia, which pays out. No off-chain code anywhere.",
    "Schedule zero: one hundred PAYD tokens to the recipient, every tick. The vault holds ten thousand PAYD.",
    "Nine ticks, nine payments, nine hundred PAYD, and no one sent a single transaction. The loop ran by itself.",
    "Payday. Set it and forget it. Built on Reactive Network.",
]
# rough 0.6 s/word fallback when a voice clip is missing
FALLBACK_DUR = [max(3.0, len(s.split()) * 0.6) for s in SENTENCES]
PAD = 0.35  # silence before/after each sentence


def wav_duration(path):
    with wave.open(path, "rb") as w:
        return w.getnframes() / w.getframerate()


def segment_durations():
    durs = []
    for i in range(6):
        p = os.path.join(AUDIO, f"s{i+1:02d}.wav")
        if os.path.exists(p):
            d = wav_duration(p)
        else:
            d = FALLBACK_DUR[i]
            print(f"note: {p} missing, using estimated {d:.1f}s", flush=True)
        durs.append(d + 2 * PAD)
    return durs


# ---------- segments: base (static) + per-frame overlay ----------
def base_canvas():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    # subtle top accent line
    d.rectangle([0, 0, W, 6], fill=ACCENT)
    return img, d


def seg_title(p, t, dur):
    img, d = base_canvas()
    kicker(d, "REACTIVE OMNI BUILDATHON  ·  SET IT AND FORGET IT")
    a = ease(fade_in(p, 0.0, 0.15))
    # big title slides up slightly while fading in
    y0 = 400 - int(30 * (1 - a))
    f = font(F_BOLD, 190)
    d.text((90, y0), "PAYDAY", font=f, fill=TEXT if a > 0 else BG)
    # accent underline grows
    wline = int(560 * ease(fade_in(p, 0.15, 0.2)))
    d.rectangle([92, 610, 92 + wline, 622], fill=ACCENT)
    a2 = ease(fade_in(p, 0.35, 0.15))
    if a2 > 0:
        f2 = font(F_REG, 52)
        d.text((92, 660), "Recurring payments that run themselves", font=f2, fill=TEXT)
        d.text((92, 730), "on Reactive Network.", font=f2, fill=TEXT)
    a3 = ease(fade_in(p, 0.6, 0.15))
    if a3 > 0:
        # pulsing dot + "no bot, no keeper, no cron job"
        r = 10 + int(3 * math.sin(t * 4))
        d.ellipse([92 - r, 850 - r, 92 + r, 850 + r], fill=GREEN)
        f3 = font(F_BOLD, 40)
        d.text((120, 828), "No bot.  No keeper.  No cron job.", font=f3, fill=GREEN)
    return img


def _chips(d, struck):
    """Three chips (BOT / KEEPER / CRON JOB); `struck` = how many are struck through."""
    labels = ["BOT", "KEEPER", "CRON JOB"]
    x = 90
    f = font(F_BOLD, 54)
    for i, lab in enumerate(labels):
        w = int(d.textlength(lab, font=f)) + 70
        y = 430
        d.rounded_rectangle([x, y, x + w, y + 110], radius=18, fill=PANEL,
                            outline=PANEL_LINE, width=3)
        d.text((x + 35, y + 28), lab, font=f, fill=TEXT)
        if i < struck:
            # red strike line across the chip
            d.line([x + 18, y + 55, x + w - 18, y + 55], fill=RED, width=9)
        x += w + 40
    return x


def seg_problem(p, t, dur):
    img, d = base_canvas()
    kicker(d, "THE PROBLEM")
    f = font(F_BOLD, 64)
    lines = wrap(d, "Paying someone every month on-chain still needs:", f, W - 180)
    y = 190
    for ln in lines:
        d.text((90, y), ln, font=f, fill=TEXT)
        y += 82
    # chips appear one by one in the first half
    n = 0
    for i, th in enumerate([0.15, 0.30, 0.45]):
        if p > th:
            n = i + 1
    # draw only the appeared chips (redraw base chips each frame: cheap enough)
    labels = ["BOT", "KEEPER", "CRON JOB"]
    x = 90
    for i, lab in enumerate(labels):
        if i >= n:
            break
        w = int(d.textlength(lab, font=f)) + 70
        y = 430
        d.rounded_rectangle([x, y, x + w, y + 110], radius=18, fill=PANEL,
                            outline=PANEL_LINE, width=3)
        d.text((x + 35, y + 28), lab, font=font(F_BOLD, 54), fill=TEXT)
        x += w + 40
    subtitle(d, SENTENCES[0])
    return img


def seg_payoff(p, t, dur):
    img, d = base_canvas()
    kicker(d, "THE FIX")
    # chips, struck through one by one
    struck = 0
    for i, th in enumerate([0.08, 0.20, 0.32]):
        if p > th:
            struck = i + 1
    _chips(d, struck)
    a = ease(fade_in(p, 0.45, 0.15))
    if a > 0:
        f = font(F_BOLD, 92)
        d.text((90, 620), "Payday removes all three.", font=f, fill=TEXT)
    a2 = ease(fade_in(p, 0.62, 0.15))
    if a2 > 0:
        f2 = font(F_REG, 48)
        d.text((92, 760), "Fund once — and Reactive Network pays", font=f2, fill=MUTED)
        d.text((92, 822), "on schedule, forever.", font=f2, fill=MUTED)
    subtitle(d, SENTENCES[1])
    return img


def seg_arch(p, t, dur):
    img, d = base_canvas()
    kicker(d, "HOW IT WORKS  —  NO OFF-CHAIN CODE ANYWHERE")
    boxes = [
        ("Cron100 tick", "Lasna"),
        ("react()", "counts time"),
        ("callback", "Lasna → Sepolia"),
        ("Vault.pay()", "Sepolia"),
        ("100 PAYD", "→ recipient"),
    ]
    bw, bh = 300, 190
    gap = 58
    x0 = 90
    y = 380
    # travel path: centres of the boxes
    centres = []
    for i in range(5):
        x = x0 + i * (bw + gap)
        centres.append((x + bw / 2, y + bh / 2))
    # dot position: travels across the 5 centres over the segment
    total = 4  # gaps between 5 centres
    pos = p * total
    seg_i = min(int(pos), total - 1)
    frac = pos - seg_i
    if p >= 0.999:
        dot = centres[-1]
    else:
        (x1, y1), (x2, y2) = centres[seg_i], centres[seg_i + 1]
        dot = (x1 + (x2 - x1) * frac, y1 + (y2 - y1) * frac)
    lit = seg_i + (1 if frac > 0.5 else 0)
    if p >= 0.999:
        lit = 4
    for i, (title, sub) in enumerate(boxes):
        x = x0 + i * (bw + gap)
        hot = i <= lit
        d.rounded_rectangle([x, y, x + bw, y + bh], radius=20,
                            fill=(16, 42, 58) if hot else PANEL,
                            outline=ACCENT if hot else PANEL_LINE, width=4 if hot else 3)
        f1 = font(F_BOLD, 40)
        f2 = font(F_REG, 30)
        # wrap title into the box
        lines = wrap(d, title, f1, bw - 30)
        yy = y + 42
        for ln in lines:
            d.text((x + 18, yy), ln, font=f1, fill=TEXT)
            yy += 48
        d.text((x + 18, y + bh - 52), sub, font=f2, fill=ACCENT if hot else MUTED)
        if i < 4:
            ax = x + bw + 8
            ay = y + bh / 2
            d.line([ax, ay, ax + gap - 16, ay], fill=ACCENT, width=5)
            d.polygon([(ax + gap - 16, ay - 12), (ax + gap - 16, ay + 12),
                       (ax + gap - 2, ay)], fill=ACCENT)
    # travelling dot (pulsing)
    r = 14 + int(4 * math.sin(t * 5))
    d.ellipse([dot[0] - r, dot[1] - r, dot[0] + r, dot[1] + r], fill=AMBER,
              outline=(255, 255, 255), width=3)
    f = font(F_REG, 40)
    d.text((90, 660), "The network itself fires the event. The contract only reacts.",
           font=f, fill=MUTED)
    d.text((90, 720), "The payout is a real cross-chain callback, authenticated twice.",
           font=f, fill=MUTED)
    subtitle(d, SENTENCES[2])
    return img


def seg_setup(p, t, dur):
    img, d = base_canvas()
    kicker(d, "THE SETUP  —  ON-CHAIN, TESTNET")
    f = font(F_BOLD, 58)
    d.text((90, 150), "Schedule #0", font=f, fill=TEXT)
    rows = [
        ("Recipient", RECIPIENT, F_MONO, 30),
        ("Amount", "100 PAYD  ·  every Cron100 tick (~2 min)", F_BOLD, 40),
        ("Vault funded", "10,000 PAYD  +  0.001 ETH", F_BOLD, 40),
        ("PaydayReactive  ·  Lasna", REACTIVE, F_MONO, 30),
        ("PaydayVault  ·  Sepolia", VAULT, F_MONO, 30),
        ("PaydayToken (PAYD)  ·  Sepolia", TOKEN, F_MONO, 30),
    ]
    y = 250
    for i, (label, val, fnt, size) in enumerate(rows):
        if p < 0.08 + i * 0.12:
            break
        a = ease(fade_in(p, 0.08 + i * 0.12, 0.08))
        if a <= 0:
            continue
        d.text((90, y), label, font=font(F_BOLD, 34), fill=ACCENT)
        d.text((90, y + 40), val, font=font(fnt, size), fill=TEXT)
        y += 108 if size <= 30 else 100
    subtitle(d, SENTENCES[3])
    return img


def seg_proof(p, t, dur):
    img, d = base_canvas()
    kicker(d, "THE PROOF  —  LIVE ON-CHAIN, 5 DEC 2026")
    # counters animate 0 -> target across the first 55% of the segment
    q = min(1.0, p / 0.55)
    e = ease(q)
    ticks = int(round(TICKS * e))
    recip = int(round(RECIPIENT_PAYD * e))
    vault = int(round(VAULT_PAYD * e))
    stats = [
        ("ticksSeen", f"{ticks}", "Cron100 ticks counted"),
        ("recipient balance", f"{recip} PAYD", "0 → 900 PAYD"),
        ("vault balance", f"{vault:,} PAYD", "10,000 → 9,100 PAYD"),
        ("Paid events", f"{ticks}", "one per tick"),
    ]
    x = 90
    bw = 400
    for label, val, sub in stats:
        d.rounded_rectangle([x, 200, x + bw, 200 + 250], radius=20, fill=PANEL,
                            outline=PANEL_LINE, width=3)
        d.text((x + 28, 228), label, font=font(F_BOLD, 30), fill=MUTED)
        d.text((x + 28, 290), val, font=font(F_BOLD, 52), fill=GREEN)
        d.text((x + 28, 380), sub, font=font(F_REG, 28), fill=MUTED)
        x += bw + 30
    # 9 dots fill in as payments land
    filled = min(9, int(p / 0.55 * 9) if p < 0.55 else 9)
    f = font(F_BOLD, 34)
    d.text((90, 510), "Payments landed:", font=f, fill=TEXT)
    for i in range(9):
        cx = 480 + i * 70
        cy = 528
        if i < filled:
            d.ellipse([cx - 20, cy - 20, cx + 20, cy + 20], fill=GREEN)
            d.text((cx - 8, cy - 14), "✓", font=font(F_BOLD, 28), fill=DARK_TEXT)
        else:
            d.ellipse([cx - 20, cy - 20, cx + 20, cy + 20], outline=MUTED, width=3)
    # tx hashes (full, mono) appear in the second half
    if p > 0.6:
        f2 = font(F_BOLD, 30)
        d.text((90, 600), "First Paid  ·  Sepolia block 12,273,496", font=f2, fill=ACCENT)
        d.text((90, 640), PAID_FIRST, font=font(F_MONO, 27), fill=TEXT)
    if p > 0.78:
        f2 = font(F_BOLD, 30)
        d.text((90, 720), "Latest Paid  ·  Sepolia block 12,273,564", font=f2, fill=ACCENT)
        d.text((90, 760), PAID_LAST, font=font(F_MONO, 27), fill=TEXT)
    subtitle(d, SENTENCES[4])
    return img


def seg_close(p, t, dur):
    img, d = base_canvas()
    kicker(d, "PAYDAY")
    a = ease(fade_in(p, 0.0, 0.2))
    if a > 0:
        f = font(F_BOLD, 96)
        d.text((90, 330), "Set it and forget it.", font=f, fill=TEXT)
    a2 = ease(fade_in(p, 0.35, 0.2))
    if a2 > 0:
        f2 = font(F_REG, 46)
        d.text((92, 480), "Nine payments. Zero human transactions.", font=f2, fill=GREEN)
    a3 = ease(fade_in(p, 0.6, 0.2))
    if a3 > 0:
        f3 = font(F_MONO, 34)
        d.text((92, 620), REPO, font=f3, fill=ACCENT)
        d.text((92, 680), "Built on Reactive Network  ·  Lasna + Sepolia testnet",
               font=font(F_REG, 36), fill=MUTED)
    subtitle(d, SENTENCES[5])
    return img


SEGMENTS = [seg_title, seg_problem, seg_payoff, seg_arch, seg_setup, seg_proof, seg_close]
SEG_NAMES = ["title", "problem", "payoff", "arch", "setup", "proof", "close"]


def render_segment(idx, fn, dur, out_path):
    n = max(1, int(round(dur * FPS)))
    cmd = ["ffmpeg", "-y", "-v", "error",
           "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS),
           "-i", "-",
           "-c:v", "libx264", "-preset", "medium", "-crf", "18",
           "-pix_fmt", "yuv420p", "-r", str(FPS), out_path]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    try:
        for f in range(n):
            p = f / max(1, n - 1)
            t = f / FPS
            img = fn(p, t, dur)
            proc.stdin.write(img.tobytes())
    finally:
        proc.stdin.close()
    proc.wait()
    if proc.returncode != 0:
        raise RuntimeError(f"ffmpeg failed for segment {idx}")
    return n / FPS


def build_narration_track(durs):
    """Concatenate sentence wavs with PAD silence; missing clips -> silence."""
    import struct
    sr_out = 24000
    chunks = []
    total_frames = 0
    for i, d in enumerate(durs):
        # leading PAD silence is already inside the segment timing; the audio
        # track mirrors it: PAD silence, sentence, PAD silence
        pad_frames = int(PAD * sr_out)
        chunks.append(b"\x00\x00" * pad_frames)
        total_frames += pad_frames
        p = os.path.join(AUDIO, f"s{i+1:02d}.wav")
        if os.path.exists(p):
            with wave.open(p, "rb") as w:
                sr = w.getframerate()
                n = w.getnframes()
                raw = w.readframes(n)
                # F5-TTS writes 16-bit mono; resample naively if needed
                if sr != sr_out:
                    raise RuntimeError(f"{p}: unexpected sample rate {sr}")
                chunks.append(raw)
                total_frames += n
        else:
            sil = int((d - 2 * PAD) * sr_out)
            chunks.append(b"\x00\x00" * sil)
            total_frames += sil
        chunks.append(b"\x00\x00" * pad_frames)
        total_frames += pad_frames
    out = os.path.join(AUDIO, "narration.wav")
    with wave.open(out, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr_out)
        for c in chunks:
            w.writeframes(c)
    return out, total_frames / sr_out


def main():
    os.makedirs(SEGDIR, exist_ok=True)
    durs = segment_durations()
    # segment 0 (title) is a 2.5s silent lead-in; segments 1..6 carry s01..s06
    seg_durs = [2.5] + durs
    seg_fns = [seg_title, seg_problem, seg_payoff, seg_arch, seg_setup, seg_proof, seg_close]
    # note: seg_title shows while silent; its subtitle is the s01 sentence
    seg_files = []
    total = 0.0
    for i, (fn, dur) in enumerate(zip(seg_fns, seg_durs)):
        out = os.path.join(SEGDIR, f"seg_{i:02d}_{SEG_NAMES[i]}.mp4")
        got = render_segment(i, fn, dur, out)
        seg_files.append(out)
        total += got
        print(f"segment {i} {SEG_NAMES[i]}: {got:.2f}s -> {out}", flush=True)
    # narration track: lead-in silence 2.5s + sentences with PAD
    narr, narr_dur = build_narration_track(durs)
    print(f"narration: {narr_dur:.2f}s (video {total:.2f}s)", flush=True)
    # prepend 2.5s silence to the narration so it aligns after the title card
    narr2 = os.path.join(AUDIO, "narration_aligned.wav")
    with wave.open(narr, "rb") as w:
        params = w.getparams()
        raw = w.readframes(w.getnframes())
    with wave.open(narr2, "wb") as w:
        w.setparams(params)
        w.writeframes(b"\x00\x00" * int(2.5 * params.framerate))
        w.writeframes(raw)
    with open(os.path.join(SEGDIR, "list.txt"), "w") as f:
        for s in seg_files:
            f.write(f"file '{s}'\n")
    fc = (f"[0:v]fade=t=in:st=0:d=0.5,fade=t=out:st={total - 0.7:.2f}:d=0.7[vout]")
    cmd = ["ffmpeg", "-y", "-v", "error",
           "-f", "concat", "-safe", "0", "-i", os.path.join(SEGDIR, "list.txt"),
           "-i", narr2,
           "-filter_complex", fc,
           "-map", "[vout]", "-map", "1:a",
           "-c:v", "libx264", "-preset", "medium", "-crf", "20",
           "-c:a", "aac", "-b:a", "128k",
           "-shortest", "-movflags", "+faststart", OUT]
    subprocess.run(cmd, check=True)
    print(f"DONE {OUT}  total={total:.2f}s", flush=True)


if __name__ == "__main__":
    main()
