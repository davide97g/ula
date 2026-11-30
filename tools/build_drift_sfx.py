"""Drift scoring UI sounds (original, synthesized): link tick, bank chime, fail buzz.
build/audio-venv/bin/python tools/build_drift_sfx.py
"""
import os, struct
import numpy as np

SR = 48000
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "audio", "ui")


def write_wav(name, x):
    pcm = np.clip(np.round(x * 32767.0), -32767, 32767).astype("<i2")
    data = pcm.tobytes()
    with open(os.path.join(OUT, name + ".wav"), "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 36 + len(data)) + b"WAVE")
        f.write(b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, SR, SR * 2, 2, 16))
        f.write(b"data" + struct.pack("<I", len(data)) + data)
    print(name, len(x) / SR)


def t(d):
    return np.arange(int(d * SR)) / SR


def env(n, a, d):
    x = np.arange(n) / SR
    return np.minimum(x / a, 1.0) * np.exp(-x / d)


def tone(f, d, a=0.002, dec=0.12, kind="sine"):
    x = t(d)
    ph = 2 * np.pi * f * x
    s = np.sin(ph) if kind == "sine" else np.sign(np.sin(ph)) * 0.5 + np.sin(ph) * 0.5
    return s * env(len(x), a, dec)


def mix_at(buf, sig, at):
    i = int(at * SR)
    buf[i:i + len(sig)] += sig[: len(buf) - i]


# link: short bright two-note blip (pitched by multiplier in game)
link = np.zeros(int(0.22 * SR))
mix_at(link, tone(1318.5, 0.12, dec=0.04) * 0.5, 0.0)
mix_at(link, tone(1975.5, 0.16, dec=0.06) * 0.45, 0.045)
write_wav("drift_link", link * 0.8)

# bank: rising arpeggio + shimmer, cash-register-free
bank = np.zeros(int(0.9 * SR))
for k, f in enumerate([659.3, 830.6, 987.8, 1318.5]):
    mix_at(bank, tone(f, 0.6, dec=0.22) * 0.32 + tone(f * 2.0, 0.6, dec=0.1) * 0.08, k * 0.06)
sh = np.random.default_rng(3).standard_normal(len(bank)) * 0.04 * env(len(bank), 0.2, 0.25)
write_wav("drift_bank", (bank + sh) * 0.85)

# fail: descending detuned buzz
d = 0.55
x = t(d)
f = 220 * np.exp(-x * 1.6)
ph = 2 * np.pi * np.cumsum(f) / SR
fail = (np.sign(np.sin(ph)) * 0.25 + np.sign(np.sin(ph * 1.012)) * 0.25) * env(len(x), 0.004, 0.25)
write_wav("drift_fail", fail * 0.6)
