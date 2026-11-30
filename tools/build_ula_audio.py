#!/usr/bin/env python3
"""Builds every ULA - Underground Le Alte sound into assets/audio/ula/<group>/.

Everything is synthesized here from scratch (numpy + scipy): no samples, no recordings,
no borrowed melodies. See assets/audio/ula/CREDITS.md (rewritten by every full build).

Groups:
  music/  four radio stations, stereo Ogg Vorbis 44.1 kHz, seamless loops WITHOUT a tail
          (Godot loops OGG natively: `stream.loop = true`):
            radio_alte_drill  "Radio Alte"     UK/Italian drill, 142 BPM half-time, F# harmonic minor
            radio_bazar       "Radio Bazar"    trap + darbuka + oud, 95 BPM, D Hijaz (Phrygian dominant)
            radio_afro        "Afro Ceccato"   afrobeats/amapiano, 110 BPM, Bb major
            radio_dembow      "Dembow 246"     reggaeton dembow, 96 BPM, B minor
  sfx/    mono 16-bit 48 kHz one-shots (+ spray_loop / siren_loop loops)
  amb/    street_day / street_night ambience loops

Loop format for the WAV loops (same as tools/build_audio.py, scripts/audio/loop_player.gd and
sound_lib.gd rely on it): a loop WAV is L + TAIL seconds long and its last TAIL seconds are an exact
copy of its first TAIL seconds. Loops are rendered *exactly periodic* over L (integer cycles of every
partial, noise shaped with circular FFT filters, events wrapped around the loop end).
The music is rendered the same circular way (every echo, reverb and release wraps into the start),
so the OGG loops seamlessly as written.

Usage:  python3 -I tools/build_ula_audio.py [--only NAME ...] [--check]
  Needs numpy + scipy + soundfile. If they are missing the script creates a private venv in
  build/audio-venv (or $ULA_AUDIO_VENV) and re-runs itself there.
  --only music/radio_bazar sfx/step ...   build just those (prefix match on "group/name")
  --check                                 duration / peak / RMS / seam / tempo report of every file
  ULA_AUDIO_DEBUG=1                       also print per-bus levels and limiter activity while mixing
Music mastering: every bus is levelled to a loudness (like faders), clipped, summed with reverb /
delay sends, glued, brought to MUSIC_LOUD and limited; write_station() then encodes, decodes and
re-limits with a lower ceiling until the decoded OGG peaks at -1 dBFS (Vorbis overshoots 1-2 dB).
Run Godot's import afterwards (open the editor or `godot --headless --import`).
"""

import functools
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _bootstrap():
    try:
        import numpy  # noqa: F401
        import scipy  # noqa: F401
        import soundfile  # noqa: F401
        return
    except ImportError:
        pass
    if os.environ.get("ULA_AUDIO_BOOTSTRAPPED"):
        sys.exit("numpy/scipy/soundfile still missing inside the venv; aborting")
    venv = os.environ.get("ULA_AUDIO_VENV") or os.path.join(ROOT, "build", "audio-venv")
    py = os.path.join(venv, "bin", "python3")
    if not os.path.exists(py):
        print("creating audio venv in %s (numpy, scipy, soundfile)" % venv)
        subprocess.run([sys.executable, "-m", "venv", venv], check=True)
        subprocess.run([py, "-m", "pip", "install", "-q", "numpy", "scipy", "soundfile"], check=True)
    env = dict(os.environ, ULA_AUDIO_BOOTSTRAPPED="1")
    os.execve(py, [py, "-I", os.path.abspath(__file__)] + sys.argv[1:], env)


_bootstrap()
print = functools.partial(print, flush=True)  # noqa: A001

import argparse  # noqa: E402
import struct  # noqa: E402
from functools import lru_cache  # noqa: E402

import numpy as np  # noqa: E402
from scipy import signal  # noqa: E402
from scipy.ndimage import uniform_filter1d  # noqa: E402

OUT = os.path.join(ROOT, "assets", "audio", "ula")
TAIL = 0.25          # s duplicated at the end of every WAV loop (keep in sync with sound_lib.gd)
SR = 48000           # sfx / ambience (project mix rate)
SRM = 44100          # music
TAU = 2.0 * np.pi
SQ2 = np.sqrt(2.0)
OGG_QUALITY = 0.5
CEILING = 0.75       # first-guess music limiter ceiling; write_station lowers it until the decoded OGG peaks at -1 dBFS
MUSIC_LOUD = -14.5   # target loudness of every station (loud() scale below)

STATIONS = {
    "music/radio_alte_drill": ("Radio Alte", "UK/Italian drill", 142, "F# minor (harmonic)"),
    "music/radio_bazar": ("Radio Bazar", "trap + darbuka + oud", 95, "D Hijaz (Phrygian dominant)"),
    "music/radio_afro": ("Afro Ceccato", "afrobeats / amapiano", 110, "Bb major"),
    "music/radio_dembow": ("Dembow 246", "reggaeton dembow", 96, "B minor"),
}


# ======================================================================== helpers

def write_wav(rel, x, sr=SR):
    path = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    pcm = np.clip(np.round(np.asarray(x, dtype=np.float64) * 32767.0), -32767, 32767).astype("<i2")
    data = pcm.tobytes()
    ch = 1 if pcm.ndim == 1 else pcm.shape[1]
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 36 + len(data)) + b"WAVE")
        f.write(b"fmt " + struct.pack("<IHHIIHH", 16, 1, ch, sr, sr * 2 * ch, 2 * ch, 16))
        f.write(b"data" + struct.pack("<I", len(data)) + data)
    print("  %-30s %6.2f s  %5d KB" % (rel, len(pcm) / sr, os.path.getsize(path) // 1024))


def write_station(rel, pm, peak_db=-1.0):
    """Master a Premaster, encode it, decode it back and re-master with a lower limiter ceiling
    until the DECODED peak is at most peak_db (Vorbis overshoots the PCM peak by 1-2 dB)."""
    import soundfile as sf
    path = os.path.join(OUT, rel)
    ceiling = CEILING
    for _ in range(4):
        write_ogg(rel, pm.master(ceiling), pm.sr)
        y, _sr = sf.read(path)
        pk = 20 * np.log10(np.max(np.abs(y)))
        print("    decoded peak %.2f dBFS" % pk)
        if pk <= peak_db + 0.1:
            return
        ceiling *= 10 ** ((peak_db - 0.1 - pk) / 20.0)


def write_ogg(rel, x, sr=SRM):
    """x: (2, n) float. Stereo Ogg Vorbis via libsndfile (compression_level = 1 - quality)."""
    import soundfile as sf
    path = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if os.path.exists(path):
        os.remove(path)
    data = np.ascontiguousarray(x.T, dtype=np.float32)
    # libsndfile's Vorbis encoder segfaults on very large single writes: feed it in blocks
    with sf.SoundFile(path, "w", sr, 2, format="OGG", subtype="VORBIS",
                      compression_level=1.0 - OGG_QUALITY) as f:
        for s in range(0, len(data), 4096):
            f.write(data[s:s + 4096])
    print("  %-30s %6.2f s  %5d KB" % (rel, x.shape[1] / sr, os.path.getsize(path) // 1024))


def with_tail(x, sr=SR):
    """x exactly periodic (len = L): append a copy of its first TAIL seconds."""
    return np.concatenate([x, x[: int(TAIL * sr)]])


def freqs(n, sr=SR):
    return np.fft.rfftfreq(n, 1.0 / sr)


def fftfilt(x, resp, sr=SR, pad=0.0):
    """Filter by a complex frequency response resp(f). pad = 0: circular (keeps a loop exactly
    periodic). pad > 0: x is zero-padded by pad seconds first (one-shots ring out)."""
    if pad > 0:
        x = np.concatenate([x, np.zeros(int(pad * sr))])
    n = len(x)
    return np.fft.irfft(np.fft.rfft(x) * resp(freqs(n, sr)), n)


def _s(f, f0):
    return 1j * np.maximum(f, 1e-3) / f0


def bp(f0, q, gain=1.0):
    return lambda f: gain * (_s(f, f0) / q) / (_s(f, f0) ** 2 + _s(f, f0) / q + 1.0)


def lp(fc, order=2):
    def r(f):
        s = _s(f, fc)
        h = 1.0 / (s * s + 1.41421356 * s + 1.0)
        return h ** (order // 2) * (1.0 / (1.0 + s) if order % 2 else 1.0)
    return r


def hp(fc, order=2):
    def r(f):
        s = _s(f, fc)
        h = s * s / (s * s + 1.41421356 * s + 1.0)
        return h ** (order // 2) * (s / (1.0 + s) if order % 2 else 1.0)
    return r


def chain(*rs):
    def r(f):
        h = np.ones_like(f, dtype=complex)
        for q in rs:
            h = h * q(f)
        return h
    return r


def summ(*rs):
    def r(f):
        h = np.zeros_like(f, dtype=complex)
        for q in rs:
            h = h + q(f)
        return h
    return r


def flat(g=1.0):
    return lambda f: np.full_like(f, g, dtype=complex)


def rms(x):
    return float(np.sqrt(np.mean(np.square(x)) + 1e-20))


def loud(x, sr=SR):
    """Rough perceived loudness (dB): RMS after a K-weighting-like curve (low cut ~100 Hz,
    +4 dB presence shelf). Stereo input (2, n) is measured on its mid channel."""
    if x.ndim == 2:
        x = x.mean(axis=0)
    f = freqs(len(x), sr)
    w = (f * f / (f * f + 100.0 ** 2)) * (1.0 + 0.6 * f * f / (f * f + 1800.0 ** 2))
    w *= 1.0 / (1.0 + (f / 12000.0) ** 4)
    y = np.fft.irfft(np.fft.rfft(x) * w, len(x))
    return 20 * np.log10(rms(y))


def limit_peak(x, peak):
    pk = float(np.max(np.abs(x)))
    if pk > peak:
        knee = 0.7 * peak
        a = np.abs(x)
        over = a > knee
        y = x.copy()
        y[over] = np.sign(x[over]) * (knee + (peak - knee) * np.tanh((a[over] - knee) / (peak - knee)))
        return y
    return x


def set_loud(x, db, peak=0.95, sr=SR):
    x = x * 10 ** ((db - loud(x, sr)) / 20.0)
    return limit_peak(x, peak)


def set_rms(x, db, peak=0.95):
    x = x * (10 ** (db / 20.0) / rms(x))
    return limit_peak(x, peak)


def norm(x, peak=1.0):
    return x * (peak / (np.max(np.abs(x)) + 1e-12))


def fade(x, sr=SR, fin=0.002, fout=0.02):
    x = x.copy()
    a, b = int(fin * sr), int(fout * sr)
    if a > 0:
        x[:a] *= np.linspace(0, 1, a) ** 2
    if b > 0:
        x[-b:] *= np.linspace(1, 0, b) ** 2
    return x


def tn(n, sr=SR):
    return np.arange(n) / sr


def ns(dur, sr=SR):
    return max(1, int(round(dur * sr)))


def qf(f, L):
    """Quantize a frequency to a whole number of cycles over a loop of L seconds."""
    return max(1, round(f * L)) / L


def lfo(n, rate, rng, sr=SR, smooth_order=2):
    """Periodic smooth random modulation in [-1, 1]: noise low-passed circularly at `rate` Hz."""
    x = fftfilt(rng.standard_normal(n), lp(rate, smooth_order), sr)
    return x / (np.max(np.abs(x)) + 1e-12)


def add_wrap(buf, start, sig):
    """Add sig into buf at start, wrapping around the end (circular / loop-safe)."""
    n = len(buf)
    start = int(start) % n
    m = min(len(sig), n)
    end = start + m
    if end <= n:
        buf[start:end] += sig[:m]
    else:
        k = n - start
        buf[start:] += sig[:k]
        buf[: m - k] += sig[k:m]


def add_at(buf, start, sig):
    """Add sig into buf at start, truncated (one-shots)."""
    start = int(start)
    if start >= len(buf):
        return
    m = min(len(sig), len(buf) - start)
    buf[start:start + m] += sig[:m]


def polyblep(t, dt):
    y = np.zeros_like(t)
    a = t < dt
    u = t[a] / dt[a] if np.ndim(dt) else t[a] / dt
    y[a] = u + u - u * u - 1.0
    b = t > 1.0 - dt
    u = (t[b] - 1.0) / (dt[b] if np.ndim(dt) else dt)
    y[b] = u * u + u + u + 1.0
    return y


def osc(freq, n, kind="sine", sr=SR, phase0=0.0, pw=0.5):
    """Band-limited oscillator; freq scalar or per-sample array (sweeps)."""
    f = np.broadcast_to(np.asarray(freq, dtype=np.float64), (n,))
    ph = (phase0 + np.cumsum(f) / sr - f[0] / sr) % 1.0
    dt = np.clip(f / sr, 1e-6, 0.5)
    if kind == "sine":
        return np.sin(TAU * ph)
    if kind == "tri":
        return 2.0 * np.abs(2.0 * ph - 1.0) - 1.0
    if kind == "saw":
        return 2.0 * ph - 1.0 - polyblep(ph, dt)
    if kind == "square":
        s = np.where(ph < pw, 1.0, -1.0)
        s += polyblep(ph, dt)
        s -= polyblep((ph + 1.0 - pw) % 1.0, dt)
        return s
    raise ValueError(kind)


def butter(x, kind, fc, sr=SR, order=2):
    sos = signal.butter(order, fc, kind, fs=sr, output="sos")
    return signal.sosfilt(sos, x)


def sweep_lp(x, fc, sr=SR, block=64, q=0.707):
    """Time-varying 2-pole low-pass (fc per sample), block-wise with carried state."""
    y = np.zeros_like(x)
    zi = np.zeros((1, 2))
    fc = np.broadcast_to(np.asarray(fc, dtype=np.float64), x.shape)
    for s in range(0, len(x), block):
        f = float(np.clip(fc[s], 20.0, sr * 0.45))
        w0 = TAU * f / sr
        al = np.sin(w0) / (2 * q)
        c = np.cos(w0)
        b = np.array([(1 - c) / 2, 1 - c, (1 - c) / 2]) / (1 + al)
        a = np.array([1.0, -2 * c / (1 + al), (1 - al) / (1 + al)])
        sos = np.concatenate([b, a])[None, :]
        y[s:s + block], zi = signal.sosfilt(sos, x[s:s + block], zi=zi)
    return y


def midi_hz(m):
    return 440.0 * 2 ** ((m - 69) / 12.0)


def env_ar(n, sr, att, dec):
    t = tn(n, sr)
    return np.clip(t / max(att, 1e-5), 0, 1) * np.exp(-np.maximum(t - att, 0) / dec)


def gate(n, sr, dur, att=0.005, rel=0.1):
    """Attack / hold / linear release envelope of total length n."""
    t = tn(n, sr)
    e = np.clip(t / max(att, 1e-5), 0, 1)
    return e * np.clip(1.0 - (t - dur) / max(rel, 1e-5), 0, 1)


def modes(n, sr, fs, amps, decs, rng=None, att=0.0005):
    """Sum of exponentially decaying sines (struck bars, shells, metal)."""
    t = tn(n, sr)
    x = np.zeros(n)
    for f, a, d in zip(fs, amps, decs):
        if f >= sr * 0.45:
            continue
        ph = rng.uniform(0, TAU) if rng is not None else 0.0
        x += a * np.sin(TAU * f * t + ph) * np.exp(-t / d)
    return x * np.clip(t / att, 0, 1)


def noise(n, rng):
    return rng.standard_normal(n)


def reverb_oneshot(x, sr, rt60=1.2, wet=0.25, damp=5000.0, seed=7):
    """Linear (non-circular) mono reverb for one-shots: returns x padded by the tail."""
    ir = make_ir(sr, rt60, seed=seed, damp=damp)[0]
    y = signal.fftconvolve(x, ir)
    out = np.zeros(len(y))
    out[: len(x)] += x
    return out + wet * y


# ======================================================================== music: theory

HMIN = [0, 2, 3, 5, 7, 8, 11]       # harmonic minor
PHRDOM = [0, 1, 4, 5, 7, 8, 10]     # Phrygian dominant (Hijaz)
MAJ = [0, 2, 4, 5, 7, 9, 11]
NMIN = [0, 2, 3, 5, 7, 8, 10]       # natural minor


def deg_midi(tonic, scale, d):
    o, k = divmod(int(d), len(scale))
    return tonic + 12 * o + scale[k]


def in_range(m, lo):
    """Same pitch class as m, moved into [lo, lo + 12)."""
    return lo + ((m - lo) % 12)


def chord(tonic, scale, root, size=3, lo=55):
    """Diatonic chord on scale degree `root` (stacked thirds), each tone folded into [lo, lo+12):
    close voicings with automatic inversions = smooth voice leading."""
    return sorted(in_range(deg_midi(tonic, scale, root + 2 * k), lo) for k in range(size))


# ======================================================================== music: drums

@lru_cache(maxsize=None)
def kick(sr, f0=52.0, f1=170.0, sweep=0.035, decay=0.28, click=0.35, drive=1.6):
    n = ns(decay * 4 + 0.02, sr)
    t = tn(n, sr)
    f = f0 + (f1 - f0) * np.exp(-t / sweep)
    body = np.sin(TAU * np.cumsum(f) / sr) * np.exp(-t / decay) * np.clip(t / 0.001, 0, 1)
    rng = np.random.default_rng(int(f0 * 10))
    cl = butter(noise(n, rng), "highpass", 1500, sr) * np.exp(-t / 0.004) * click * 0.5
    x = np.tanh(drive * (body + cl)) / np.tanh(drive)
    return fade(x, sr, 0, 0.01)


@lru_cache(maxsize=None)
def snare(sr, tone=200.0, tdec=0.07, ndec=0.14, nlo=1500.0, nhi=9000.0, crack=0.5, var=0):
    n = ns(max(tdec, ndec) * 5 + 0.02, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(var * 31 + int(tone))
    f = tone * (1 + 0.45 * np.exp(-t / 0.008))
    ph = np.cumsum(f) / sr
    body = (np.sin(TAU * ph) + 0.45 * np.sin(TAU * 1.62 * ph + 1.0)) * np.exp(-t / tdec)
    nz = butter(noise(n, rng), "bandpass", [nlo, nhi], sr)
    nz = nz / rms(nz[: ns(0.05, sr)]) * 0.35 * np.exp(-t / ndec)
    cr = butter(noise(n, rng), "highpass", 3000, sr) * np.exp(-t / 0.003) * crack
    x = np.tanh(1.5 * (0.7 * body + nz + cr))
    return norm(fade(x, sr, 0.0003, 0.01))


@lru_cache(maxsize=None)
def clap(sr, var=0, dec=0.16, lo=900.0, hi=5200.0):
    n = ns(dec * 5 + 0.05, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(500 + var)
    nz = butter(noise(n, rng), "bandpass", [lo, hi], sr)
    env = np.zeros(n)
    for k, d in enumerate([0.0, 0.0095, 0.0185, 0.027]):
        d += rng.uniform(-0.0015, 0.0015) if k else 0.0
        env += (t >= d) * np.exp(-np.maximum(t - d, 0) / 0.0055) * (0.8 + 0.2 * k / 3)
    env += (t >= 0.027) * np.exp(-np.maximum(t - 0.027, 0) / dec) * 0.75
    return norm(fade(nz * env, sr, 0, 0.01))


@lru_cache(maxsize=None)
def hat(sr, dec=0.045, pitch=1.0, var=0, lo=7000.0):
    n = ns(dec * 6 + 0.01, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(900 + var)
    fs = np.array([205.3, 304.4, 369.6, 522.7, 540.0, 800.0]) * pitch * (1 + 0.01 * var)
    x = sum(osc(f, n, "square", sr, phase0=rng.uniform()) for f in fs)
    x = butter(x, "bandpass", [lo * pitch ** 0.5, min(17000.0, sr * 0.45)], sr, 2)
    nz = butter(noise(n, rng), "highpass", lo, sr)
    x = (x / rms(x) + 0.7 * nz / rms(nz)) * np.clip(t / 0.0004, 0, 1) * np.exp(-t / dec)
    return norm(fade(x, sr, 0, 0.004))


@lru_cache(maxsize=None)
def crash(sr, dec=1.3, var=0):
    n = ns(dec * 3.5, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(700 + var)
    fs = rng.uniform(320, 9000, 24)
    x = sum(osc(f, n, "square", sr, phase0=rng.uniform()) for f in fs)
    x = butter(x, "highpass", 3200, sr, 2)
    nz = butter(noise(n, rng), "bandpass", [3000, 16000], sr)
    env = np.exp(-t / dec) * (0.6 + 0.4 * np.exp(-t / 0.08))
    y = (x / rms(x) * 0.6 + nz / rms(nz)) * env * np.clip(t / 0.001, 0, 1)
    return norm(fade(y, sr, 0, 0.05))


@lru_cache(maxsize=None)
def rim(sr, f=1700.0, var=0):
    n = ns(0.08, sr)
    rng = np.random.default_rng(1100 + var)
    x = modes(n, sr, [f, f * 1.48, f * 2.6], [1.0, 0.5, 0.25], [0.018, 0.01, 0.006], rng)
    t = tn(n, sr)
    x += butter(noise(n, rng), "bandpass", [2000, 7000], sr) * np.exp(-t / 0.003) * 0.6
    x += np.sin(TAU * f * 0.3 * t) * np.exp(-t / 0.012) * 0.4
    return norm(fade(x, sr, 0, 0.005))


@lru_cache(maxsize=None)
def shaker(sr, var=0, dec=0.035, att=0.007):
    n = ns(att + dec * 6, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(1300 + var)
    x = butter(noise(n, rng), "bandpass", [4200, 12000], sr, 2)
    env = np.clip(t / att, 0, 1) ** 2 * np.exp(-np.maximum(t - att, 0) / dec)
    return norm(fade(x * env, sr, 0, 0.004))


@lru_cache(maxsize=None)
def conga(sr, f=210.0, dec=0.16, slap=0.5, var=0):
    n = ns(dec * 5, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(1500 + var + int(f))
    fr = f * (1 + 0.12 * np.exp(-t / 0.012))
    ph = np.cumsum(fr) / sr
    x = (np.sin(TAU * ph) * np.exp(-t / dec) + 0.35 * np.sin(TAU * 1.59 * ph) * np.exp(-t / (dec * 0.4))
         + 0.15 * np.sin(TAU * 2.14 * ph) * np.exp(-t / (dec * 0.25)))
    x += butter(noise(n, rng), "bandpass", [1200, 5000], sr) * np.exp(-t / 0.006) * slap
    return norm(fade(np.tanh(1.3 * x), sr, 0.0003, 0.01))


@lru_cache(maxsize=None)
def doum(sr, f=92.0, var=0):
    """Darbuka 'doum': low open stroke, pitch drop, long-ish body."""
    n = ns(0.6, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(1700 + var)
    fr = f * (1 + 0.4 * np.exp(-t / 0.02))
    ph = np.cumsum(fr) / sr
    x = np.sin(TAU * ph) * np.exp(-t / 0.22) + 0.3 * np.sin(TAU * 2.3 * ph) * np.exp(-t / 0.05)
    x += butter(noise(n, rng), "lowpass", 900, sr) * np.exp(-t / 0.01) * 0.6
    return norm(fade(np.tanh(1.4 * x), sr, 0.0005, 0.02))


@lru_cache(maxsize=None)
def tek(sr, soft=False, var=0):
    """Darbuka 'tek' (rim stroke, bright ring) or 'ka' (softer other-hand tek)."""
    n = ns(0.18, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(1900 + var + 50 * soft)
    k = 1.0 + 0.03 * var
    x = modes(n, sr, [690 * k, 1460 * k, 2650 * k, 4100 * k], [0.6, 1.0, 0.7, 0.4],
              [0.05, 0.035, 0.02, 0.01], rng)
    x += butter(noise(n, rng), "bandpass", [2000, 9000], sr) * np.exp(-t / (0.004 if soft else 0.006)) * 1.2
    if soft:
        x = butter(x, "highpass", 1200, sr) * 0.7
    return norm(fade(x, sr, 0.0002, 0.01))


@lru_cache(maxsize=None)
def timbal(sr, f=560.0, var=0):
    n = ns(0.5, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(2100 + var + int(f))
    fr = f * (1 + 0.04 * np.exp(-t / 0.01))
    ph = np.cumsum(fr) / sr
    x = (np.sin(TAU * ph) * np.exp(-t / 0.16) + 0.5 * np.sin(TAU * 2.31 * ph) * np.exp(-t / 0.09)
         + 0.35 * np.sin(TAU * 3.93 * ph) * np.exp(-t / 0.05) + 0.25 * np.sin(TAU * 5.4 * ph) * np.exp(-t / 0.03))
    x += butter(noise(n, rng), "bandpass", [2500, 9000], sr) * np.exp(-t / 0.004) * 0.8
    return norm(fade(np.tanh(1.2 * x), sr, 0.0002, 0.02))


@lru_cache(maxsize=None)
def tom(sr, f=110.0, var=0):
    n = ns(0.6, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(2300 + var + int(f))
    fr = f * (1 + 0.5 * np.exp(-t / 0.03))
    ph = np.cumsum(fr) / sr
    x = np.sin(TAU * ph) * np.exp(-t / 0.2) + 0.25 * np.sin(TAU * 1.5 * ph) * np.exp(-t / 0.08)
    x += butter(noise(n, rng), "bandpass", [800, 5000], sr) * np.exp(-t / 0.008) * 0.5
    return norm(fade(np.tanh(1.6 * x), sr, 0.0003, 0.02))


@lru_cache(maxsize=None)
def riser(sr, dur, var=0):
    """Noise riser: band sweeps up, swells, ends at full level (place it to end on a downbeat)."""
    n = ns(dur, sr)
    t = tn(n, sr) / dur
    rng = np.random.default_rng(2500 + var)
    x = noise(n, rng)
    fc = 300.0 * (40.0 ** t)
    x = sweep_lp(x, fc, sr, q=2.5) - 0.6 * sweep_lp(x, fc * 0.35, sr)
    x *= t ** 2.2
    return norm(fade(x, sr, 0.01, 0.004))


@lru_cache(maxsize=None)
def rev_crash(sr, dur, var=0):
    c = crash(sr, 1.2, var + 5)
    m = min(len(c), ns(dur, sr))
    return norm(c[:m][::-1] * np.linspace(0.2, 1, m) ** 2)


@lru_cache(maxsize=None)
def impact(sr, var=0):
    """Downbeat sub-drop boom."""
    n = ns(1.6, sr)
    t = tn(n, sr)
    f = 38 + 70 * np.exp(-t / 0.08)
    x = np.sin(TAU * np.cumsum(f) / sr) * np.exp(-t / 0.5)
    rng = np.random.default_rng(2700 + var)
    x += butter(noise(n, rng), "lowpass", 1500, sr) * np.exp(-t / 0.12) * 0.25
    return norm(fade(np.tanh(1.5 * x), sr, 0.001, 0.1))


# ======================================================================== music: tonal instruments

@lru_cache(maxsize=None)
def piano_note(sr, midi, dur, vel=0.8, dark=1.0):
    """Additive piano: inharmonic partials, faster decay up high, hammer noise, damper release."""
    f0 = midi_hz(midi)
    tot = dur + 0.35
    n = ns(tot, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(midi * 7 + int(vel * 10))
    B = 0.0004
    x = np.zeros(n)
    base_dec = 2.6 * (261.6 / f0) ** 0.45
    for k in range(1, 16):
        fk = k * f0 * np.sqrt(1 + B * k * k)
        if fk > 7000 * dark:
            break
        a = (1.0 / k ** 1.25) * (0.35 + 0.65 * vel) ** (0.4 * (k - 1)) * np.exp(-(k - 1) * 0.12 / dark)
        d = base_dec / (1 + 0.45 * (k - 1))
        e = 0.65 * np.exp(-t / (d * 0.35)) + 0.35 * np.exp(-t / d)
        beat = 1 + 0.15 * np.cos(TAU * (0.35 + 0.1 * k) * t + rng.uniform(0, TAU))
        x += a * np.sin(TAU * fk * t + rng.uniform(0, TAU)) * e * beat
    x += butter(noise(n, rng), "lowpass", 2500, sr) * np.exp(-t / 0.004) * 0.08 * vel
    x *= np.clip(t / 0.002, 0, 1) * np.clip(1.0 - (t - dur) / 0.3, 0, 1)
    return fade(x / 1.6 * vel, sr, 0, 0.01)


@lru_cache(maxsize=None)
def bell_note(sr, midi, dur=0.8, ratio=3.5, index=2.2):
    f = midi_hz(midi)
    n = ns(dur + 1.2, sr)
    t = tn(n, sr)
    mod = np.sin(TAU * f * ratio * t) * index * np.exp(-t / 0.35)
    x = np.sin(TAU * f * t + mod) * np.exp(-t / 0.9) + 0.25 * np.sin(TAU * 2 * f * t) * np.exp(-t / 0.3)
    x *= np.clip(t / 0.002, 0, 1)
    return fade(x * 0.6, sr, 0, 0.05)


@lru_cache(maxsize=None)
def epiano_note(sr, midi, dur, vel=0.7):
    """2-op FM electric piano with a tine transient."""
    f = midi_hz(midi)
    n = ns(dur + 0.4, sr)
    t = tn(n, sr)
    idx = (0.4 + 1.6 * vel) * np.exp(-t / 0.4) + 0.25
    x = np.sin(TAU * f * t + idx * np.sin(TAU * f * t))
    x += 0.08 * vel * np.sin(TAU * f * 14.0 * t) * np.exp(-t / 0.02)
    x *= np.exp(-t / 2.2) * np.clip(t / 0.003, 0, 1) * np.clip(1.0 - (t - dur) / 0.3, 0, 1)
    x *= 1 + 0.12 * np.sin(TAU * 4.5 * t)
    return fade(x * vel * 0.5, sr, 0, 0.02)


@lru_cache(maxsize=None)
def marimba_note(sr, midi, vel=0.8):
    f = midi_hz(midi)
    n = ns(1.2, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(midi + 3000)
    d = 0.55 * (440.0 / f) ** 0.3
    x = modes(n, sr, [f, 3.93 * f, 9.2 * f], [1.0, 0.3 * vel, 0.08 * vel], [d, d * 0.18, d * 0.06], rng, 0.0015)
    x += butter(noise(n, rng), "bandpass", [800, 4000], sr) * np.exp(-t / 0.003) * 0.15 * vel
    return fade(x * vel * 0.6, sr, 0, 0.05)


@lru_cache(maxsize=None)
def kalimba_note(sr, midi, vel=0.8):
    f = midi_hz(midi)
    n = ns(1.6, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(midi + 3300)
    x = modes(n, sr, [f, 2.0 * f, 5.4 * f, 10.3 * f], [1.0, 0.06, 0.28 * vel, 0.08 * vel],
              [0.9, 0.4, 0.09, 0.03], rng, 0.001)
    x *= 1 + 0.08 * np.sin(TAU * 7.0 * t) * np.exp(-t / 0.3)          # tine buzz
    x += butter(noise(n, rng), "bandpass", [1500, 6000], sr) * np.exp(-t / 0.002) * 0.12
    return fade(x * vel * 0.6, sr, 0, 0.05)


@lru_cache(maxsize=None)
def saw_pad_note(sr, midi, dur, cutoff=1800.0, att=0.3, rel=0.7, voices=5, seed=0):
    """Detuned saw stack (strings / pad / drone), stereo (2, n)."""
    f = midi_hz(midi)
    n = ns(dur + rel, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(seed * 101 + midi)
    out = np.zeros((2, n))
    for v in range(voices):
        cents = (v - (voices - 1) / 2) * 9.0 + rng.uniform(-2, 2)
        vib = 1 + 0.0025 * np.sin(TAU * (4.8 + 0.3 * v) * t + rng.uniform(0, TAU)) * np.clip(t / 0.8, 0, 1)
        s = osc(f * 2 ** (cents / 1200) * vib, n, "saw", sr, phase0=rng.uniform())
        p = (v / max(voices - 1, 1)) * 2 - 1
        a = (p * 0.7 + 1) * np.pi / 4
        out[0] += s * np.cos(a)
        out[1] += s * np.sin(a)
    out = butter(out, "lowpass", cutoff, sr, 2)
    env = np.clip(t / att, 0, 1) ** 1.5 * np.clip(1.0 - (t - dur) / rel, 0, 1)
    return out * env / voices


@lru_cache(maxsize=None)
def brass_chord(sr, midis, dur, vel=0.9, bright=1.0):
    """Synth brass stab: detuned saws, pitch scoop, filter envelope, formant bump. midis: tuple."""
    n = ns(dur + 0.18, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(sum(midis) + int(dur * 100))
    x = np.zeros(n)
    for m in midis:
        f = midi_hz(m)
        scoop = 2 ** (-0.4 / 12 * np.exp(-t / 0.03))
        for c in (-7.0, 0.0, 6.0):
            x += osc(f * 2 ** (c / 1200) * scoop, n, "saw", sr, phase0=rng.uniform())
    x /= len(midis) * 3
    fc = 350 + (3800 * bright * vel) * np.exp(-t / 0.11) + 900 * vel
    y = sweep_lp(x, fc, sr, q=0.9)
    y += 0.5 * butter(y, "bandpass", [900, 1800], sr)
    env = np.clip(t / 0.008, 0, 1) * (0.75 + 0.25 * np.exp(-t / 0.06)) * np.clip(1.0 - (t - dur) / 0.15, 0, 1)
    return fade(np.tanh(1.8 * y * env) * vel, sr, 0, 0.01)


@lru_cache(maxsize=None)
def pluck_note(sr, midi, dur=0.35, vel=0.8):
    f = midi_hz(midi)
    n = ns(dur + 0.3, sr)
    t = tn(n, sr)
    x = 0.6 * osc(f, n, "saw", sr) + 0.5 * osc(f * 1.003, n, "square", sr, pw=0.35)
    fc = 500 + 5200 * vel * np.exp(-t / 0.07)
    y = sweep_lp(x, fc, sr, q=1.2)
    y *= np.clip(t / 0.002, 0, 1) * np.exp(-t / 0.35) * np.clip(1.0 - (t - dur) / 0.2, 0, 1)
    return fade(y * vel * 0.7, sr, 0, 0.01)


@lru_cache(maxsize=None)
def oud_note(sr, midi, var=0, dur=1.4):
    """Karplus-Strong plucked string with fractional tuning (rendered at a rate where the loop is an
    integer + 0.5 samples, then resampled), pluck-position comb, risha attack and body resonances."""
    f = midi_hz(midi)
    N = int(np.ceil(sr / f - 0.5))
    srp = (N + 0.5) * f
    m = int(dur * srp) + N + 2
    rng = np.random.default_rng(midi * 13 + var)
    exc = rng.uniform(-1, 1, N)
    exc = exc - np.roll(exc, max(1, int(N * 0.17)))              # pluck near the bridge
    exc = np.convolve(exc, [0.2, 0.6, 0.2], "same")
    t60 = 1.1 * (196.0 / f) ** 0.35
    g = 0.001 ** (1.0 / (f * t60))
    c = 0.5 * g
    z = np.zeros(m + 1)                                          # z[1 + i] = y[i]
    z[1:N + 1] = exc
    for s in range(N, m, N):
        e = min(s + N, m)
        z[1 + s:1 + e] = c * (z[1 + s - N:1 + e - N] + z[s - N:e - N])
    y = z[1:]
    ti = np.arange(int(dur * sr)) / sr * srp
    y = np.interp(ti, np.arange(m), y)
    n = len(y)
    t = tn(n, sr)
    body = (butter(y, "bandpass", [240, 330], sr) * 1.4 + butter(y, "bandpass", [800, 1150], sr) * 0.6
            + butter(y, "bandpass", [2300, 3200], sr) * 0.35)
    y = 0.6 * y + body
    y += butter(noise(n, rng), "bandpass", [1500, 6000], sr) * np.exp(-t / 0.002) * 0.25
    return fade(norm(y) * 0.8, sr, 0.0005, 0.04)


@lru_cache(maxsize=None)
def ney_note(sr, midi, dur, from_midi=0):
    """Breathy end-blown flute: harmonic-poor tone, delayed vibrato, chiff + breath noise,
    optional portamento from the previous note."""
    f = midi_hz(midi)
    n = ns(dur + 0.25, sr)
    t = tn(n, sr)
    rng = np.random.default_rng(midi * 3 + from_midi)
    fr = np.full(n, f)
    if from_midi:
        f0 = midi_hz(from_midi)
        fr = np.exp(np.log(f) + (np.log(f0) - np.log(f)) * np.exp(-t / 0.035))
    vib = 1 + 0.006 * np.sin(TAU * 5.3 * t) * np.clip((t - 0.25) / 0.4, 0, 1)
    ph = np.cumsum(fr * vib) / sr
    x = np.sin(TAU * ph) + 0.22 * np.sin(2 * TAU * ph) + 0.1 * np.sin(3 * TAU * ph)
    br = noise(n, rng)
    breath = butter(br, "bandpass", [f * 0.8, f * 1.35], sr) * 2.5 + butter(br, "highpass", 3000, sr) * 0.12
    env = np.clip(t / 0.08, 0, 1) * np.clip(1.0 - (t - dur) / 0.2, 0, 1)
    env *= 1 + 0.08 * np.sin(TAU * 1.3 * t)
    chiff = butter(br, "bandpass", [1500, 5000], sr) * np.exp(-t / 0.03) * 0.3
    y = (x + 0.35 * breath / max(rms(breath), 1e-9) * 0.3) * env + chiff * np.clip(t / 0.005, 0, 1)
    return fade(y * 0.5, sr, 0, 0.02)


@lru_cache(maxsize=None)
def log_drum(sr, midi, dur=0.4, from_midi=0):
    """Amapiano log drum: woody pitched hit with a fast downward blip and a hollow 2nd partial."""
    f = midi_hz(midi)
    n = ns(dur + 0.08, sr)
    t = tn(n, sr)
    base = midi_hz(from_midi) if from_midi else f
    fr = np.exp(np.log(f) + (np.log(base) - np.log(f)) * np.exp(-t / 0.05)) * (1 + 0.9 * np.exp(-t / 0.008))
    ph = np.cumsum(fr) / sr
    x = np.sin(TAU * ph) + 0.45 * np.sin(2 * TAU * ph + 0.5) + 0.2 * np.sin(3 * TAU * ph)
    x = butter(x, "lowpass", 1400, sr) + 0.35 * butter(x, "bandpass", [2 * f * 0.8, 2 * f * 1.3], sr)
    env = np.clip(t / 0.002, 0, 1) * np.exp(-t / 0.22) * np.clip(1.0 - (t - dur) / 0.06, 0, 1)
    return fade(np.tanh(2.2 * x * env), sr, 0, 0.01)


# ======================================================================== music: engine
#
# Time is in ticks: 96 per 4/4 bar (24 per beat): 16ths = 6, 16th triplets = 4, 32nds = 3.
# Every hit is added circularly (add_wrap), so tails at the end of the loop ring into bar 0.

TPB = 96


def make_ir(sr, rt60=1.8, seed=0, damp=4500.0, pre=0.015):
    """Stereo synthetic reverb impulse response, energy-normalized (2, m)."""
    m = ns(rt60 * 1.1, sr)
    t = tn(m, sr)
    rng = np.random.default_rng(4000 + seed)
    out = []
    for _ in range(2):
        nz = noise(m, rng)
        hi = nz * 10 ** (-3 * t / (rt60 * 0.4))
        lo_ = butter(nz, "lowpass", damp, sr) * 10 ** (-3 * t / rt60)
        ir = (0.35 * hi + lo_) * (1 - np.exp(-t / 0.008))
        out.append(np.concatenate([np.zeros(ns(pre, sr)), ir]))
    ir = np.array(out)
    return ir / np.sqrt(np.sum(ir ** 2) / 2)


def circ_conv(x, ir):
    n = x.shape[1]
    return np.array([np.fft.irfft(np.fft.rfft(x[c]) * np.fft.rfft(ir[c], n), n) for c in range(2)])


def circ_filter(x, resp, sr):
    return np.array([fftfilt(x[c], resp, sr) for c in range(x.shape[0])])


def limiter(x, ceiling, sr, rel=0.06, block=32):
    """Peak limiter on (2, n), loop-safe: block peak (+1 block look-around), instant attack,
    exponential release run twice around the loop, linear interpolation between block centres
    (every sample's gain <= ceiling / |sample|). Returns (y, mean gain reduction dB, max GR dB)."""
    a = np.max(np.abs(x), axis=0)
    n = len(a)
    nb = -(-n // block)
    padded = np.concatenate([a, np.zeros(nb * block - n)])
    bm = padded.reshape(nb, block).max(axis=1)
    g_in = np.minimum(1.0, ceiling / np.maximum(bm, 1e-9))
    g_in = np.minimum(g_in, np.minimum(np.roll(g_in, 1), np.roll(g_in, -1)))
    k = 1.0 - np.exp(-block / (rel * sr))
    gl = g_in.tolist()
    g = [1.0] * nb
    cur = 1.0
    for _ in range(2):
        for i in range(nb):
            cur = cur + (1.0 - cur) * k
            if gl[i] < cur:
                cur = gl[i]
            g[i] = cur
    g = np.array(g)
    centres = np.arange(nb) * block + block / 2.0
    P = nb * block
    gs = np.interp(np.arange(n), np.concatenate([centres - P, centres, centres + P]), np.tile(g, 3))
    gs = np.minimum(gs, 1.0)
    y = x * gs
    y = np.clip(y, -ceiling, ceiling)
    gr = -20 * np.log10(gs)
    if os.environ.get("ULA_AUDIO_DEBUG"):
        print("      limiter: max GR at %.2f s, %.1f%% of the time > 3 dB" % (
            np.argmax(gr) / sr, 100.0 * np.mean(gr > 3.0)))
    return y, float(np.mean(gr)), float(np.max(gr))


DEFAULT_HP = {"kick": 35.0, "snare": 90.0, "hats": 400.0, "shaker": 400.0, "fx": 30.0}
DEFAULT_CLIP = {"kick": 3.0, "snare": 7.0, "perc": 8.0, "hats": 4.0, "fx": 6.0, "keys": 3.0, "shaker": 4.0}


class Track:
    """A circular multitrack: named stereo buses of exactly one loop length."""

    def __init__(self, bpm, bars, seed, swing=0.0, sr=SRM):
        self.sr, self.bpm, self.bars, self.swing = sr, bpm, bars, swing
        self.tick = sr * 60.0 / bpm / 24.0               # samples per tick (float)
        self.n = int(round(bars * TPB * self.tick))
        self.rng = np.random.default_rng(seed)
        self.bus = {}
        self.kicks = []

    def ticks(self, k):
        return int(round(k * self.tick))

    def pos(self, bar, tick, human=0.0, swing=None):
        sw = self.swing if swing is None else swing
        tt = bar * TPB + tick
        if sw and abs((tick % 12) - 6) < 1e-6:
            tt += sw * 6
        p = tt * self.tick
        if human:
            p += self.rng.normal() * human * 1e-3 * self.sr
        return int(round(p)) % self.n

    def add(self, bus, p, sig, pan=0.0, gain=1.0):
        b = self.bus.setdefault(bus, np.zeros((2, self.n)))
        if sig.ndim == 1:
            a = (pan + 1) * np.pi / 4
            add_wrap(b[0], p, sig * (gain * np.cos(a) * SQ2))
            add_wrap(b[1], p, sig * (gain * np.sin(a) * SQ2))
        else:
            add_wrap(b[0], p, sig[0] * gain)
            add_wrap(b[1], p, sig[1] * gain)

    def hit(self, bus, bar, tick, sig, pan=0.0, gain=1.0, human=2.5, vary=0.08):
        g = gain * (1.0 + vary * self.rng.uniform(-1, 1))
        p = self.pos(bar, tick, human)
        if bus == "kick":
            self.kicks.append(p)
        self.add(bus, p, sig, pan, g)

    def mono_line(self, bus, notes, glide=0.07, decay=1.6, rel=0.03, drive=2.2, harm=0.18, wave="sine",
                  cutoff=0.0):
        """Monophonic legato synth line over the whole loop (808 / sub bass).
        notes: (start_sample, dur_samples, midi, slide, vel). A slide glides pitch from the previous
        note without retriggering; everything is phase-continuous and silent at the loop seam."""
        sr, n = self.sr, self.n
        notes = sorted(notes)
        f = np.full(n, np.nan)
        env = np.zeros(n)
        r = ns(rel, sr)
        pf = None
        for i, (s, d, m, slide, v) in enumerate(notes):
            nxt = notes[i + 1][0] if i + 1 < len(notes) else n
            e = min(s + d, n - r, nxt)
            if e <= s:
                continue
            stop = min(e + r, nxt, n)
            L = stop - s
            t = np.arange(L) / sr
            ft = midi_hz(m)
            if slide and pf is not None:
                f[s:stop] = np.exp(np.log(ft) + (np.log(pf) - np.log(ft)) * np.exp(-t / (glide / 3)))
            else:
                f[s:stop] = ft
            l0 = env[s - 1] if s > 0 else 0.0
            a = l0 + (v - l0) * np.clip(t / (0.02 if slide else 0.004), 0, 1)
            a = a * np.exp(-t / decay)
            if stop > e:
                a[e - s:] *= np.linspace(1, 0, stop - e)
            env[s:stop] = a
            pf = ft
        ok = ~np.isnan(f)
        idx = np.where(ok, np.arange(n), 0)
        np.maximum.accumulate(idx, out=idx)
        first = np.argmax(ok)
        f = np.where(np.arange(n) < first, f[first], f[idx])
        ph = np.cumsum(f) / sr
        if wave == "sine":
            x = np.sin(TAU * ph) + harm * np.sin(2 * TAU * ph)
        else:
            x = osc(f, n, wave, sr)
            if cutoff:
                x = fftfilt(x, lp(cutoff, 2), sr)
        y = np.tanh(drive * x * env) / np.tanh(drive)
        b = self.bus.setdefault(bus, np.zeros((2, n)))
        b[0] += y
        b[1] += y

    def duck_env(self, depth=0.35, tau=0.09):
        n, sr = self.n, self.sr
        imp = np.zeros(n)
        for p in self.kicks:
            imp[p % n] += 1.0
        m = ns(tau * 6, sr)
        t = tn(m, sr)
        k = np.exp(-t / tau) * np.clip(t / 0.004, 0, 1)
        kern = np.zeros(n)
        kern[:m] = k
        amt = np.fft.irfft(np.fft.rfft(imp) * np.fft.rfft(kern), n)
        return 1.0 - depth * np.clip(amt, 0, 1)

    def finish(self, levels, sends=None, wet=0.35, rt60=1.8, duck=None, hp_bus=None, delay=None,
               target=MUSIC_LOUD, ceiling=CEILING, label="", clip=None):
        """Level every bus to its loudness (like setting faders), side-chain, reverb + delay sends,
        glue saturation, loudness target, loop-safe limiter. Returns (2, n)."""
        sr = self.sr
        buses = {}
        for name, x in self.bus.items():
            if not np.any(x):
                continue
            hpf = (hp_bus or {}).get(name, DEFAULT_HP.get(name, 0.0))
            if hpf:
                x = circ_filter(x, hp(hpf, 2), sr)
            shave = (clip or {}).get(name, DEFAULT_CLIP.get(name, 0.0))
            if shave > 0:                                        # bus clipper: shave the top dB of transients
                c = np.max(np.abs(x)) * 10 ** (-shave / 20.0)
                x = c * np.tanh(x / c)
            x = x * 10 ** ((levels.get(name, -24.0) - loud(x, sr)) / 20.0)
            if duck and name in duck:
                x = x * self.duck_env(duck[name])
            buses[name] = x
            if os.environ.get("ULA_AUDIO_DEBUG"):
                print("      bus %-7s peak %6.1f dB  rms %6.1f dB  loud %6.1f" % (
                    name, 20 * np.log10(np.max(np.abs(x))), 20 * np.log10(rms(x)), loud(x, sr)))
        mix = sum(buses.values())
        if sends:
            send = sum(buses[k] * a for k, a in sends.items() if k in buses)
            mix = mix + wet * circ_conv(send, make_ir(sr, rt60, seed=int(self.bpm)))
        if delay:
            name, beats, fb, amt = delay
            if name in buses:
                d = self.ticks(beats * 24)
                src = buses[name].mean(axis=0)
                echo = np.zeros((2, self.n))
                for k in range(1, 6):
                    echo[k % 2] += fb ** (k - 1) * np.roll(src, k * d)
                mix = mix + amt * circ_filter(echo, chain(lp(3500, 2), hp(300, 2)), sr)
        mix = circ_filter(mix, chain(hp(28.0, 2), lp(16500.0, 2)), sr)
        mix = mix / np.max(np.abs(mix))
        mix = np.tanh(1.5 * mix) / np.tanh(1.5)
        return Premaster(mix, sr, target, label)


class Premaster:
    """A summed, glued mix waiting for its final loudness + limiter stage (so the OGG writer can
    redo the limiting with a lower ceiling when the Vorbis encoder overshoots)."""

    def __init__(self, x, sr, target, label):
        self.x, self.sr, self.target, self.label = x, sr, target, label

    def master(self, ceiling):
        sr = self.sr
        gain_db = self.target - loud(self.x, sr)
        for _ in range(5):                                       # hit the loudness AFTER limiting
            mix, gr_mean, gr_max = limiter(self.x * 10 ** (gain_db / 20.0), ceiling, sr)
            err = self.target - loud(mix, sr)
            if abs(err) < 0.04:
                break
            gain_db += err * 1.2
        print("    %s: %.1f s, ceiling %.2f dBFS, limiter GR mean %.2f dB max %.2f dB, loud %.2f" % (
            self.label, mix.shape[1] / sr, 20 * np.log10(ceiling), gr_mean, gr_max, loud(mix, sr)))
        return mix


def motif_notes(motif, root, base, tonic, scale):
    """motif: (tick, len_ticks, degree [, vel]) relative to the chord root degree."""
    out = []
    for e in motif:
        tk, ln, d = e[:3]
        v = e[3] if len(e) > 3 else 0.8
        out.append((tk, ln, deg_midi(tonic, scale, base + root + d), v))
    return out


# ======================================================================== station 1: Radio Alte (drill)
# 142 BPM, half-time (snare on beat 3), F# harmonic minor. 64 bars = 108.2 s.
# Blocks of 8 bars: A A' B B' C(breakdown/build) A'' B' A'. Progression A: F#m F#m D D Bm Bm C# C#,
# B: D D Bm Bm F#m F#m C# C#. Dark piano lead (a 2-bar motif sequenced over the chords), strings,
# FM bell counter-line, sliding 808, skippy hats with triplet / 32nd rolls, fill every 8 bars.

DRILL_HATS = [
    [0, 12, 18, 24, 32, 40, 48, 60, 66, 72, 78, 84, 88, 92],
    [0, 6, 12, 24, 36, 42, 48, 56, 64, 72, 84, 87, 90, 93],
    [0, 12, 24, 36, 48, 60, 72, 84],
]
DRILL_808 = [   # (tick, len, semitones or "n" = next chord root, slide)
    [(0, 54, 0, 0), (60, 12, 0, 0), (72, 24, 12, 1)],
    [(0, 36, 0, 0), (36, 30, 0, 0), (66, 18, 12, 0), (84, 12, "n", 1)],
    [(0, 18, 0, 0), (18, 30, 12, 1), (48, 24, 0, 1), (78, 18, 0, 0)],
    [(0, 60, 0, 0), (66, 12, 0, 0), (78, 18, "n", 1)],
]
DRILL_MEL = {
    "A1": [(0, 18, 4), (18, 18, 2), (36, 12, 0), (48, 24, 1), (72, 24, 2),
           (96, 18, 1), (114, 18, -1), (132, 60, 0)],
    "A2": [(0, 18, 4), (18, 18, 2), (36, 12, 0), (48, 12, 2), (60, 12, 4), (72, 24, 7),
           (96, 18, 6), (114, 18, 4), (132, 24, 2), (156, 36, 1)],
    "AE": [(0, 18, 4), (18, 18, 2), (36, 12, 0), (48, 24, 1), (72, 24, 2),
           (96, 24, 4), (120, 24, 3), (144, 48, 2)],
    "B1": [(0, 16, 7), (16, 16, 6), (32, 16, 4), (48, 24, 5), (72, 8, 4), (80, 8, 5), (88, 8, 4),
           (96, 32, 2), (128, 16, 4), (144, 48, 0)],
    "B2": [(0, 16, 7), (16, 16, 9), (32, 16, 7), (48, 24, 6), (72, 24, 4),
           (96, 16, 5), (112, 16, 4), (128, 16, 2), (144, 48, 1)],
}


def station_drill():
    T = Track(142.0, 64, seed=1420)
    sr = T.sr
    TON, SC = 54, HMIN                       # F#3
    PLAN = [("A", 0), ("A", 1), ("B", 0), ("B", 1), ("C", 0), ("A", 2), ("B", 1), ("A", 1)]
    PROG = {"A": [0, 0, 5, 5, 3, 3, 4, 4], "B": [5, 5, 3, 3, 0, 0, 4, 4], "C": [0, 0, 5, 5, 3, 3, 4, 4]}
    chords = [PROG[s][b] for s, _ in PLAN for b in range(8)]
    K = kick(sr, 55.0, 210.0, 0.022, 0.12, 0.6, 1.9)
    SN = snare(sr, 235.0, 0.05, 0.12, 1800.0, 11000.0, 0.9, 0)
    SN2 = snare(sr, 250.0, 0.04, 0.09, 2000.0, 11000.0, 0.7, 1)
    CL = clap(sr, 0, 0.12, 1100.0, 6000.0)
    bass = []
    for si, (sec, var) in enumerate(PLAN):
        mel = {"A": ["A1", "A2", "A1", "AE"], "B": ["B1", "B2", "B1", "AE"], "C": ["A1", "A2", None, None]}[sec]
        for b in range(8):
            bar = si * 8 + b
            ch, nch = chords[bar], chords[(bar + 1) % T.bars]
            root = in_range(deg_midi(TON, SC, ch), 29)
            nroot = in_range(deg_midi(TON, SC, nch), 29)
            brk = sec == "C" and b < 4
            fill = b == 7
            # ---- kick + 808 (the kick doubles every non-slide 808 attack)
            if not brk:
                if fill:
                    pat = [(0, 42, 0, 0), (42, 28, 0, 0)]
                elif sec == "C":
                    pat = [(0, 66, 0, 0), (72, 18, 0, 0)]
                else:
                    pat = DRILL_808[(bar + 2 * (sec == "B")) % 4]
                for tk, ln, off, sl in pat:
                    if off == "n":
                        off = nroot - root
                    bass.append((T.pos(bar, tk), T.ticks(ln), root + off, sl, 1.0))
                    if not sl:
                        T.hit("kick", bar, tk, K, gain=1.0 if tk == 0 else 0.85, human=0)
            # ---- snare / clap on 3, ghost snares, fills
            if not (brk and b < 2):
                T.hit("snare", bar, 48, SN, human=1)
                T.hit("snare", bar, 48, CL, gain=0.55, pan=0.1, human=1)
            if not brk and not fill:
                for tk, g in {1: [(84, 0.55)], 3: [(66, 0.45), (90, 0.6)]}.get(bar % 4, []):
                    T.hit("snare", bar, tk, SN2, gain=g)
            if fill and sec != "C":
                for i, tk in enumerate(range(72, 96, 4)):
                    T.hit("snare", bar, tk, SN2, gain=0.35 + 0.1 * i, pan=-0.2 + 0.08 * i)
            if sec == "C" and b == 7:
                for i, tk in enumerate(list(range(0, 72, 6)) + list(range(72, 96, 3))):
                    T.hit("snare", bar, tk, SN2, gain=0.2 + 0.8 * (i / 20.0) ** 1.5, human=1)
            # ---- hats
            if brk:
                if b >= 1:
                    for tk in DRILL_HATS[2]:
                        T.hit("hats", bar, tk, hat(sr, 0.03, 1.0, tk % 3), pan=0.25, gain=0.45)
            elif not (sec == "C" and b == 7):
                pat = DRILL_HATS[(bar // 2) % 2] if sec != "C" else DRILL_HATS[2]
                ticks = [tk for tk in pat if not (fill and tk >= 72)]
                if bar % 4 == 3 and not fill and sec != "C":
                    rt = [3, 4, 2][(bar // 4) % 3]
                    ticks = [tk for tk in ticks if tk < 72] + list(range(72, 96, rt))
                for tk in ticks:
                    roll = tk >= 72 and bar % 4 == 3
                    pitch = 1.0 + (0.3 * (tk - 72) / 24.0 if roll else 0.0)
                    g = 0.95 if tk % 24 == 0 else (0.55 if roll else 0.7)
                    T.hit("hats", bar, tk, hat(sr, 0.028, round(pitch, 2), tk % 4), pan=0.2, gain=g)
                if bar % 2 == 1 and 36 not in ticks:
                    T.hit("hats", bar, 36, hat(sr, 0.22, 0.95, 7), pan=0.25, gain=0.5)
            # ---- percs (rim clicks) in the second half of each block
            if var >= 1 and not brk and b >= 4:
                for tk in (30, 78):
                    T.hit("perc", bar, tk, rim(sr, 2100.0, bar % 3), pan=-0.45, gain=0.6)
            # ---- strings: one chord per 2 bars, swelling into the build
            if b % 2 == 0:
                dur = 2 * TPB * T.tick / sr
                g = 0.6 if sec == "A" and var == 0 else 0.8
                if sec == "C":
                    g = 0.7 + 0.25 * b / 6
                for m in chord(TON, SC, ch, 3, 54) + [in_range(deg_midi(TON, SC, ch), 42)]:
                    T.add("pad", T.pos(bar, 0), saw_pad_note(sr, m, dur, 1600.0, 0.35, 0.6, 5, m), gain=g)
            # ---- piano left hand (root + fifth, low) every 2 bars
            if b % 2 == 0 and not (sec == "C" and b >= 4):
                lo = in_range(deg_midi(TON, SC, ch), 42)
                fifth = in_range(deg_midi(TON, SC, ch + 4), lo + 1)
                for m in (lo, fifth):
                    T.add("keys", T.pos(bar, 0), piano_note(sr, m, 1.5, 0.5, 0.8), pan=-0.15, gain=0.6)
            # ---- bell counter-line
            if (var >= 1 or (sec == "C" and b >= 4)) and not fill:
                for tk, d, ln in ((24, 4, 0.4), (60, 2, 0.4), (84, 1, 0.25)):
                    m = deg_midi(TON, SC, 14 + ch + d)
                    T.add("lead", T.pos(bar, tk, 2), bell_note(sr, m, ln), pan=0.35, gain=0.55)
        # ---- piano melody: 2-bar motifs sequenced over the chords
        for p, name in enumerate(mel):
            if name is None:
                continue
            bar0 = si * 8 + 2 * p
            base = 14 if (sec == "A" and var == 2 and p < 2) else 7
            vel = 0.6 if sec == "C" else 0.85
            for tk, ln, m, v in motif_notes(DRILL_MEL[name], chords[bar0], base, TON, SC):
                dur = ln * T.tick / sr
                T.add("keys", T.pos(bar0 + tk // TPB, tk % TPB, 3),
                      piano_note(sr, m, round(dur, 3), round(vel * (0.9 if tk % 24 else 1.0), 2)), pan=-0.05)
        # ---- section FX: crash on the downbeat, reverse crash + riser into it
        start = si * 8
        if sec != "C":
            T.add("fx", T.pos(start, 0), crash(sr, 1.3, si % 2), pan=0.3, gain=0.55)
        rc = rev_crash(sr, 24 * T.tick / sr * 2, si % 3)
        T.add("fx", T.pos(start, 0) - len(rc), rc, pan=-0.3, gain=0.4)
        if sec in ("B",) and var == 0 or (si > 0 and PLAN[si - 1][0] == "C"):
            rs = riser(sr, 2 * TPB * T.tick / sr, si)
            T.add("fx", T.pos(start, 0) - len(rs), rs, gain=0.5)
            T.add("fx", T.pos(start, 0), impact(sr, si), gain=0.45)
    T.mono_line("bass", bass, glide=0.06, decay=1.4, drive=2.4, harm=0.2)
    levels = {"kick": -19.0, "snare": -16.0, "hats": -24.0, "perc": -27.0, "bass": -18.5,
              "keys": -16.5, "pad": -23.5, "lead": -23.0, "fx": -26.0}
    sends = {"snare": 0.12, "keys": 0.3, "pad": 0.35, "lead": 0.45, "perc": 0.2, "fx": 0.2}
    return T.finish(levels, sends, wet=0.45, rt60=2.2, duck={"pad": 0.25},
                    hp_bus={"pad": 150.0, "keys": 70.0, "lead": 300.0}, delay=("lead", 0.75, 0.45, 0.35),
                    label="radio_alte_drill")


# ======================================================================== station 2: Radio Bazar
# 95 BPM trap (snare/clap on 2 & 4, 16th hats with 32nd / triplet rolls, 808) under a darbuka
# maqsum / baladi layer, a Karplus-Strong oud lead (tremolo on long notes, mordents) and a ney in
# the B sections, D Hijaz (D Eb F# G A Bb C), over a D-A drone. 48 bars = 121.3 s.
# Blocks: A A' B C(darbuka break + taqsim) A' B'.

BAZ_OUD = [   # absolute degrees above D4 (base 7), 2 bars each
    [(0, 12, 4), (12, 12, 3), (24, 12, 2), (36, 12, 1), (48, 24, 2), (72, 12, 1), (84, 12, 0),
     (96, 36, 0), (132, 12, 1), (144, 24, 2), (168, 24, 4)],
    [(0, 12, 5), (12, 12, 3), (24, 12, 1), (36, 12, 3), (48, 24, 5), (72, 24, 6),
     (96, 12, 5), (108, 12, 4), (120, 24, 3), (144, 48, 1)],
    [(0, 18, 7), (18, 6, 6), (24, 24, 5), (48, 12, 3), (60, 12, 4), (72, 24, 5),
     (96, 12, 4), (108, 12, 3), (120, 12, 2), (132, 12, 1), (144, 48, 2)],
    [(0, 12, 1), (12, 12, 2), (24, 24, 1), (48, 48, 0),
     (96, 12, -1), (108, 12, 0), (120, 12, 1), (132, 12, 2), (144, 24, 4), (168, 24, 3)],
]
BAZ_NEY = [
    [(0, 48, 8), (48, 24, 7), (72, 24, 6), (96, 72, 7), (168, 24, 8)],
    [(0, 36, 10), (36, 12, 9), (48, 48, 8), (96, 24, 7), (120, 24, 8), (144, 48, 9)],
    [(0, 72, 7), (72, 24, 8), (96, 24, 9), (120, 24, 8), (144, 48, 7)],
    [(0, 24, 8), (24, 24, 7), (48, 24, 6), (72, 24, 5), (96, 96, 4)],
]
BAZ_TAQSIM = [(0, 48, 7), (48, 12, 8), (60, 12, 7), (72, 24, 6), (96, 12, 5), (108, 12, 4), (120, 48, 5),
              (168, 24, 4), (192, 12, 3), (204, 12, 2), (216, 24, 1), (240, 48, 2), (288, 12, 1),
              (300, 12, 0), (312, 72, 0)]
MAQSUM = [(0, "D", 1.0), (12, "T", 0.8), (36, "T", 0.8), (48, "D", 0.9), (72, "T", 0.85)]
BALADI = [(0, "D", 1.0), (12, "D", 0.8), (36, "T", 0.8), (48, "D", 0.9), (72, "T", 0.85)]
KA = [(18, 0.35), (30, 0.3), (60, 0.35), (84, 0.4), (90, 0.3)]


def _oud_phrase(T, bar0, motif, tonic, scale, gain=1.0, pan=-0.2, base=7, mordent=True):
    sr = T.sr
    for i, (tk, ln, d) in enumerate(motif):
        m = deg_midi(tonic, scale, base + d)
        bar, t0 = bar0 + tk // TPB, tk % TPB
        if ln >= 24:
            # long note: optional mordent (note, upper neighbour, note), then risha tremolo
            seq = []
            if mordent and i % 2 == 0:
                up = deg_midi(tonic, scale, base + d + 1)
                seq = [(0, m), (1.5, up), (3, m)]
                start = 6
            else:
                start = 0
            for k in range(start, ln, 3):
                seq.append((k, m))
            for j, (o, mm) in enumerate(seq):
                g = (0.85 if j % 2 == 0 else 0.6) * gain
                sig = oud_note(sr, mm, j % 4)
                cut = ns(4 * T.tick / sr, sr)
                sig = sig[:cut] * np.concatenate([np.ones(cut - ns(0.02, sr)), np.linspace(1, 0, ns(0.02, sr))])
                T.add("keys", T.pos(bar, t0 + o, 1.5, swing=0), sig, pan=pan, gain=g)
            last = oud_note(sr, m, 5)
            T.add("keys", T.pos(bar, t0 + ln - 3, 1, swing=0), last[: ns(0.6, sr)] * np.linspace(1, 0, ns(0.6, sr)),
                  pan=pan, gain=0.5 * gain)
        else:
            T.add("keys", T.pos(bar, t0, 3), oud_note(sr, m, i % 3), pan=pan, gain=0.95 * gain)


def station_bazar():
    T = Track(95.0, 48, seed=950, swing=0.08)
    sr = T.sr
    TON, SC = 50, PHRDOM                      # D3
    PLAN = [("A", 0), ("A", 1), ("B", 0), ("C", 0), ("A", 1), ("B", 1)]
    PROG = {"A": [0, 0, 1, 1, 3, 3, 0, 0], "B": [6, 6, 1, 1, 0, 0, 1, 0], "C": [0, 0, 0, 0, 1, 1, 0, 0]}
    chords = [PROG[s][b] for s, _ in PLAN for b in range(8)]
    K = kick(sr, 52.0, 175.0, 0.026, 0.15, 0.45, 1.8)
    SN = snare(sr, 190.0, 0.06, 0.15, 1400.0, 9000.0, 0.6, 2)
    CL = clap(sr, 1, 0.18)
    bass = []
    for si, (sec, var) in enumerate(PLAN):
        for b in range(8):
            bar = si * 8 + b
            ch = chords[bar]
            root = in_range(deg_midi(TON, SC, ch), 31)
            brk = sec == "C" and b < 4
            build = sec == "C" and b >= 4
            fill = b == 7
            # ---- kick + 808
            if not brk:
                if build:
                    kp = [(0, 48, 0, 0), (48, 42, 0, 0)]
                elif fill:
                    kp = [(0, 42, 0, 0), (42, 18, 0, 0), (60, 12, 0, 0)]
                elif bar % 2 == 0:
                    kp = [(0, 42, 0, 0), (42, 18, 0, 0), (60, 30, 0, 0)]
                else:
                    kp = [(0, 30, 0, 0), (30, 30, 0, 0), (60, 6, 0, 0), (66, 18, 7, 1), (84, 12, 12, 1)]
                for tk, ln, off, sl in kp:
                    bass.append((T.pos(bar, tk, swing=0), T.ticks(ln), root + off, sl, 1.0))
                    if not sl:
                        T.hit("kick", bar, tk, K, gain=1.0 if tk == 0 else 0.85, human=0)
            # ---- snare + clap on 2 & 4
            if not brk:
                for tk in (24, 72):
                    if build and tk == 24:
                        continue
                    T.hit("snare", bar, tk, SN, human=1)
                    T.hit("snare", bar, tk, CL, gain=0.7, pan=-0.1, human=1)
                if bar % 2 == 1 and not fill and not build:
                    T.hit("snare", bar, 90, SN, gain=0.4)
            # ---- hats
            if not brk:
                step = 12 if build else 6
                for tk in range(0, 96, step):
                    if fill and tk >= 72:
                        break
                    if bar % 2 == 1 and tk >= 72 and not build:
                        continue
                    acc = [0.9, 0.5, 0.7, 0.5][(tk // 6) % 4]
                    T.hit("hats", bar, tk, hat(sr, 0.03, 1.08, tk % 4), pan=0.25, gain=acc)
                if bar % 2 == 1 and not fill and not build:
                    rt = 3 if (bar // 2) % 2 == 0 else 4
                    for i, tk in enumerate(range(72, 96, rt)):
                        T.hit("hats", bar, tk, hat(sr, 0.025, round(1.0 + 0.04 * i, 2), i % 4), pan=0.25,
                              gain=0.45 + 0.04 * i)
                if bar % 4 == 2:
                    T.hit("hats", bar, 84, hat(sr, 0.25, 1.0, 9), pan=0.3, gain=0.5)
            # ---- darbuka (left), always on; fills with tek/ka rolls
            dpat = BALADI if (sec == "B" and b % 2 == 1) else MAQSUM
            for tk, st, v in dpat:
                if fill and tk >= 48:
                    continue
                sig = doum(sr, 92.0, tk % 3) if st == "D" else tek(sr, False, tk % 4)
                T.hit("perc", bar, tk, sig, pan=-0.3, gain=v)
            for tk, v in KA:
                if fill and tk >= 48:
                    continue
                if (bar + tk) % 3 != 0 or brk:
                    T.hit("perc", bar, tk, tek(sr, True, tk % 3), pan=-0.4, gain=v * 1.4)
            if fill:
                for i, tk in enumerate(range(48, 96, 4)):
                    sig = tek(sr, i % 2 == 1, i % 4)
                    T.hit("perc", bar, tk, sig, pan=-0.35 + 0.06 * i, gain=0.45 + 0.05 * i)
                T.hit("perc", bar, 90, doum(sr, 84.0, 4), pan=-0.2, gain=0.8)
            # ---- drone (pedal D-A), one per 8 bars, overlapping crossfades
            if b == 0:
                dur = 8 * TPB * T.tick / sr
                for m in (38, 45, 50):
                    T.add("pad", T.pos(bar, 0), saw_pad_note(sr, m, dur, 900.0, 1.2, 1.6, 4, 3), gain=0.8)
            # ---- oud strums in B (tremolo on root+fifth)
            if sec == "B" and not fill:
                r = deg_midi(TON, SC, 7 + ch)
                for k in range(0, 24, 3):
                    for mm in (r, r + 7 if SC[(ch + 4) % 7] - SC[ch % 7] in (7, -5) else r + 6):
                        T.add("keys", T.pos(bar, k, 1, swing=0), oud_note(sr, mm - 12, k % 4)[: ns(0.12, sr)]
                              * np.linspace(1, 0, ns(0.12, sr)), pan=0.35, gain=0.35)
                for k in (36, 48, 72):
                    T.add("keys", T.pos(bar, k, 2), oud_note(sr, r - 12, 6), pan=0.35, gain=0.45)
        # ---- melodies per block
        bar0 = si * 8
        if sec == "A":
            for p in range(4):
                _oud_phrase(T, bar0 + 2 * p, BAZ_OUD[p], TON, SC, mordent=(var == 1 or p % 2 == 0))
            if var == 1:
                for p, (tk, d) in enumerate([(0, 4), (96, 7), (0, 5), (96, 4)]):
                    m = deg_midi(TON, SC, 14 + d)
                    T.add("lead", T.pos(bar0 + 2 * p + tk // TPB, 48), ney_note(sr, m, 2.2), pan=0.3, gain=0.6)
        elif sec == "B":
            prev = 0
            for p in range(4):
                for tk, ln, d in BAZ_NEY[p]:
                    m = deg_midi(TON, SC, 7 + d)
                    dur = round(ln * T.tick / sr, 3)
                    T.add("lead", T.pos(bar0 + 2 * p + tk // TPB, tk % TPB, 2),
                          ney_note(sr, m, dur, prev if prev and abs(prev - m) <= 4 else 0), pan=0.15)
                    prev = m
            if var == 1:
                for p in (1, 3):
                    _oud_phrase(T, bar0 + 2 * p, BAZ_OUD[p][:4], TON, SC, gain=0.8, pan=-0.35)
        else:  # C: taqsim over the drone, ney long notes in the build
            _oud_phrase(T, bar0, BAZ_TAQSIM, TON, SC, gain=1.0, pan=-0.1)
            for k, (tk, d) in enumerate([(0, 7), (192, 8), (288, 9)]):
                m = deg_midi(TON, SC, 7 + d)
                T.add("lead", T.pos(bar0 + 4 + tk // TPB, tk % TPB), ney_note(sr, m, 1.9 if k < 2 else 1.0),
                      pan=0.2, gain=0.8)
        # ---- section FX
        if sec != "C":
            T.add("fx", T.pos(bar0, 0), crash(sr, 1.6, si % 2 + 2), pan=-0.3, gain=0.5)
        if si > 0 and PLAN[si - 1][0] == "C" or sec == "B":
            rs = riser(sr, 2 * TPB * T.tick / sr, si + 10)
            T.add("fx", T.pos(bar0, 0) - len(rs), rs, gain=0.5)
            T.add("fx", T.pos(bar0, 0), impact(sr, si), gain=0.4)
    T.mono_line("bass", bass, glide=0.08, decay=0.9, drive=2.0, harm=0.22)
    levels = {"kick": -19.5, "snare": -17.0, "hats": -25.5, "perc": -21.0, "bass": -19.5,
              "keys": -16.5, "lead": -18.5, "pad": -26.5, "fx": -26.0}
    sends = {"snare": 0.15, "keys": 0.3, "lead": 0.5, "perc": 0.18, "pad": 0.3, "fx": 0.2}
    return T.finish(levels, sends, wet=0.4, rt60=1.9, duck={"pad": 0.2, "keys": 0.1},
                    hp_bus={"keys": 120.0, "lead": 200.0, "perc": 70.0, "pad": 60.0}, delay=("lead", 0.5, 0.35, 0.25),
                    label="radio_bazar")


# ======================================================================== station 3: Afro Ceccato
# 110 BPM, swung 16ths. Amapiano-style log drum bass, four-on-the-floor soft kick, 3-3-4-3-3 rim
# clave, shakers, congas, marimba comping, FM e-piano pads, kalimba hook. Bb major.
# Progression A: Ebmaj7 Dm7 Gm7 F7 (x2), B: Gm7 Ebmaj7 Cm7 F7 (x2). 48 bars = 104.7 s.
# Blocks: A A' B C(break) B' A''.

AFRO_LOG = [   # (tick, semitones, slide)
    [(0, 0, 0), (18, 0, 0), (36, 12, 0), (54, 0, 1), (66, 7, 0), (84, 0, 1)],
    [(6, 0, 0), (24, 0, 0), (42, 12, 1), (60, 0, 0), (78, 10, 0), (90, 12, 1)],
    [(0, 0, 0), (36, 0, 0), (66, 12, 1)],
]
AFRO_KAL = [
    [(0, 12, 4), (18, 6, 2), (24, 12, 4), (42, 6, 6), (48, 12, 7), (66, 6, 6), (72, 24, 4)],
    [(6, 6, 7), (12, 12, 6), (36, 12, 4), (48, 6, 2), (54, 6, 4), (60, 12, 2), (72, 12, 0), (84, 12, 1)],
]
AFRO_CONGA = [(12, 1), (42, 0), (60, 1), (66, 1), (84, 0), (90, 1)]


def station_afro():
    T = Track(110.0, 48, seed=1100, swing=0.22)
    sr = T.sr
    TON, SC = 46, MAJ                         # Bb2
    PLAN = [("A", 0), ("A", 1), ("B", 0), ("C", 0), ("B", 1), ("A", 2)]
    PROG = {"A": [3, 2, 5, 4, 3, 2, 5, 4], "B": [5, 3, 1, 4, 5, 3, 1, 4], "C": [3, 2, 5, 4, 3, 2, 5, 4]}
    chords = [PROG[s][b] for s, _ in PLAN for b in range(8)]
    K = kick(sr, 50.0, 120.0, 0.04, 0.3, 0.15, 1.4)
    CL = clap(sr, 2, 0.22, 800.0, 4800.0)
    SN = snare(sr, 260.0, 0.04, 0.08, 2500.0, 9000.0, 0.4, 3)
    prev_ld = 0
    for si, (sec, var) in enumerate(PLAN):
        for b in range(8):
            bar = si * 8 + b
            ch = chords[bar]
            brk = sec == "C" and b < 4
            build = sec == "C" and b >= 4
            fill = b == 7
            root = in_range(deg_midi(TON, SC, ch), 34)
            # ---- kick 4/4
            if not brk:
                for i, tk in enumerate((0, 24, 48, 72)):
                    if fill and tk == 72 and sec != "C":
                        continue
                    T.hit("kick", bar, tk, K, gain=[1.0, 0.8, 0.9, 0.8][i], human=0)
            # ---- clap + snare on 2 & 4
            if not brk:
                for tk in (24, 72):
                    T.hit("snare", bar, tk, CL, human=2)
                    T.hit("snare", bar, tk, SN, gain=0.35, human=2)
            # ---- rim clave 3-3-4-3-3
            if not (brk and b < 2):
                for i, tk in enumerate((0, 18, 36, 60, 78)):
                    T.hit("perc", bar, tk, rim(sr, 1900.0, i % 3), pan=0.35, gain=0.55 if i else 0.7)
            # ---- shakers (all 16ths, accent on the off-8ths)
            for tk in range(0, 96, 6):
                acc = 0.9 if tk % 24 == 12 else (0.55 if tk % 12 == 6 else 0.4)
                T.hit("shaker", bar, tk, shaker(sr, tk % 5), pan=0.45, gain=acc, human=3)
            # ---- open hats on the off-beats
            if (var >= 1 or sec == "B") and not brk:
                for tk in (12, 36, 60, 84):
                    T.hit("hats", bar, tk, hat(sr, 0.12, 0.9, tk % 3), pan=-0.2, gain=0.5)
            # ---- congas
            if not brk or b >= 2:
                for tk, hi in AFRO_CONGA:
                    if fill and tk >= 72:
                        continue
                    T.hit("perc", bar, tk, conga(sr, 300.0 if hi else 205.0, 0.15, 0.6, tk % 2), pan=-0.4,
                          gain=0.75 if hi else 0.9)
            if fill:
                for i, tk in enumerate(range(72, 96, 4 if sec == "C" else 6)):
                    f = [330.0, 300.0, 250.0, 205.0, 180.0, 150.0][i % 6]
                    T.hit("perc", bar, tk, conga(sr, f, 0.15, 0.6, 1), pan=-0.4 + 0.15 * i, gain=0.8 + 0.04 * i)
            # ---- log drum bass
            if not (brk and b < 2):
                pat = AFRO_LOG[2] if (brk or (sec == "A" and var == 0 and b < 4)) else AFRO_LOG[(bar // 2) % 2]
                for i, (tk, off, sl) in enumerate(pat):
                    if fill and tk >= 72:
                        continue
                    m = root + off
                    nxt = pat[i + 1][0] if i + 1 < len(pat) else 96
                    dur = round(min(nxt - tk, 18) * T.tick / sr, 3)
                    T.add("bass", T.pos(bar, tk, 1), log_drum(sr, m, dur, prev_ld if sl else 0))
                    prev_ld = m
            # ---- marimba comping (A) / arpeggio (B)
            voic = chord(TON, SC, ch, 4, 62)
            if sec == "A" or (build and b >= 6):
                ticks = (18, 36, 60, 78) if bar % 2 == 0 else (12, 30, 48, 66, 84)
                for j, tk in enumerate(ticks):
                    for k, m in enumerate(voic):
                        T.add("keys", T.pos(bar, tk, 2) + ns(0.006 * k, sr), marimba_note(sr, m, 0.8 - 0.1 * (j % 2)),
                              pan=0.2 - 0.1 * k, gain=0.55)
            elif sec == "B":
                arp = voic + [voic[0] + 12, voic[1] + 12]
                for j, tk in enumerate((0, 12, 18, 30, 36, 48, 60, 66, 78, 84)):
                    T.add("keys", T.pos(bar, tk, 2), marimba_note(sr, arp[(j * 2) % len(arp)], 0.75),
                          pan=-0.25 + 0.05 * (j % 6), gain=0.7)
            # ---- e-piano pads
            if sec in ("B", "C") or (sec == "A" and var == 2):
                dur = round(TPB * T.tick / sr * 0.95, 3)
                for m in chord(TON, SC, ch, 4, 55):
                    T.add("pad", T.pos(bar, 0, 3), epiano_note(sr, m, dur, 0.6), pan=0.0, gain=0.8)
            # ---- kalimba hook
            if var >= 1 or sec == "C":
                if not (sec == "C" and b in (3, 7)):
                    for tk, ln, m, v in motif_notes(AFRO_KAL[bar % 2], ch, 14, TON, SC):
                        T.add("lead", T.pos(bar, tk, 2), kalimba_note(sr, m, 0.85 if tk % 24 == 0 else 0.7),
                              pan=0.1, gain=0.9)
        bar0 = si * 8
        if sec != "C":
            T.add("fx", T.pos(bar0, 0), crash(sr, 1.4, si % 2 + 4), pan=0.25, gain=0.4)
        if si > 0 and PLAN[si - 1][0] == "C" or sec == "B":
            rs = riser(sr, 2 * TPB * T.tick / sr, si + 20)
            T.add("fx", T.pos(bar0, 0) - len(rs), rs, gain=0.45)
    levels = {"kick": -18.5, "snare": -19.5, "hats": -28.0, "shaker": -25.0, "perc": -20.5, "bass": -16.5,
              "keys": -18.0, "pad": -21.5, "lead": -18.5, "fx": -27.0}
    sends = {"snare": 0.25, "keys": 0.25, "pad": 0.3, "lead": 0.35, "perc": 0.15, "fx": 0.2}
    return T.finish(levels, sends, wet=0.4, rt60=1.6, duck={"pad": 0.3, "keys": 0.2, "lead": 0.15},
                    hp_bus={"keys": 200.0, "pad": 120.0, "lead": 250.0}, delay=("lead", 0.75, 0.4, 0.3),
                    label="radio_afro")


# ======================================================================== station 4: Dembow 246
# 96 BPM reggaeton: kick on every beat, dembow snare (3, 6, 11, 14 in 16ths), 8th hats, timbales
# fills, perreo sub bass + gritty mid bass, synth brass stabs, square/saw pluck hook with ping-pong
# delay. B minor. A: Bm G D A, B: G A Bm Bm Em A Bm F#m. 48 bars = 120 s. Blocks: A A' B C A' B'.

DEMB_BASS = [
    [(0, 16, 0, 0), (18, 14, 0, 0), (36, 10, 12, 0), (48, 16, 0, 0), (66, 14, 0, 0), (84, 10, 7, 0)],
    [(0, 30, 0, 0), (36, 10, 12, 0), (48, 30, 0, 0), (84, 10, 12, 1)],
]
DEMB_LEAD = [
    [(0, 6, 4), (12, 6, 2), (18, 12, 4), (36, 6, 7), (48, 12, 6), (66, 6, 4), (72, 18, 2)],
    [(0, 12, 7), (18, 6, 6), (24, 12, 4), (42, 6, 2), (48, 12, 4), (66, 12, 2), (84, 12, 0)],
]


def station_dembow():
    T = Track(96.0, 48, seed=960, swing=0.05)
    sr = T.sr
    TON, SC = 47, NMIN                        # B2
    PLAN = [("A", 0), ("A", 1), ("B", 0), ("C", 0), ("A", 1), ("B", 1)]
    PROG = {"A": [0, 5, 2, 6, 0, 5, 2, 6], "B": [5, 6, 0, 0, 3, 6, 0, 4], "C": [0, 5, 2, 6, 0, 5, 2, 6]}
    chords = [PROG[s][b] for s, _ in PLAN for b in range(8)]
    K = kick(sr, 54.0, 185.0, 0.03, 0.22, 0.55, 1.9)
    SN = snare(sr, 205.0, 0.06, 0.11, 1300.0, 8000.0, 0.7, 4)
    CL = clap(sr, 3, 0.1, 1000.0, 5500.0)
    bass = []
    for si, (sec, var) in enumerate(PLAN):
        for b in range(8):
            bar = si * 8 + b
            ch = chords[bar]
            root = in_range(deg_midi(TON, SC, ch), 35)
            brk = sec == "C" and b < 4
            build = sec == "C" and b >= 4
            fill = b == 7
            # ---- kick on every beat
            if not brk:
                for tk in (0, 24, 48, 72):
                    T.hit("kick", bar, tk, K, gain=1.0 if tk == 0 else 0.92, human=0)
            # ---- dembow snare
            if not (brk and b < 2):
                for i, tk in enumerate((18, 36, 66, 84)):
                    if fill and tk == 84 and sec != "C":
                        continue
                    g = [0.9, 0.85, 0.9, 0.95][i] * (0.6 if brk else 1.0)
                    T.hit("snare", bar, tk, SN, gain=g, human=1.5)
                    T.hit("snare", bar, tk, CL, gain=0.4 * g, pan=0.15, human=1.5)
            # ---- hats: 8ths, open on the offbeats in A'/B
            if not brk or b >= 2:
                for tk in range(0, 96, 12):
                    op = (var >= 1 or sec == "B") and tk in (12, 60) and not brk
                    sig = hat(sr, 0.16 if op else 0.03, 1.02, tk % 3)
                    T.hit("hats", bar, tk, sig, pan=0.2, gain=0.55 if op else (0.75 if tk % 24 else 0.5))
                if bar % 2 == 1 and not fill:
                    T.hit("hats", bar, 90, hat(sr, 0.025, 1.1, 5), pan=0.2, gain=0.5)
            # ---- shaker 16ths + rim
            if not brk:
                for tk in range(0, 96, 6):
                    T.hit("perc", bar, tk, shaker(sr, (tk + 2) % 5, 0.03), pan=-0.4, gain=0.5 if tk % 12 else 0.3)
                for tk in (42, 90):
                    if not fill:
                        T.hit("perc", bar, tk, rim(sr, 1500.0, 3), pan=0.4, gain=0.45)
            # ---- timbales fills
            if fill or (bar % 4 == 3 and var >= 1):
                start = 48 if fill else 72
                for i, tk in enumerate(range(start, 96, 3 if fill else 6)):
                    f = 720.0 if (i // 2) % 2 == 0 else 520.0
                    T.hit("perc", bar, tk, timbal(sr, f, i % 3), pan=-0.3 + 0.6 * (f > 600), gain=0.5 + 0.03 * i)
            # ---- perreo bass: sub line + mid bass
            if not brk:
                pat = DEMB_BASS[1] if (sec == "B" or build) and bar % 2 else DEMB_BASS[0]
                for tk, ln, off, sl in pat:
                    if fill and tk >= 72 and sec != "C":
                        continue
                    bass.append((T.pos(bar, tk, swing=0), T.ticks(ln), root + off, sl, 1.0))
            # ---- brass stabs
            voic = tuple(chord(TON, SC, ch, 3, 59) + [in_range(deg_midi(TON, SC, ch), 59) + 12])
            if sec == "A" and var == 0:
                hits = [(36, 10), (84, 8)]
            elif sec == "A":
                hits = [(0, 8), (18, 8), (36, 8), (60, 8), (78, 8)]
            elif sec == "B":
                hits = [(0, 40), (48, 30), (84, 8)]
            else:
                hits = [(0, 90)] if build else []
            for tk, ln in hits:
                if fill and tk >= 72 and sec != "C":
                    continue
                dur = round(ln * T.tick / sr, 3)
                T.add("keys", T.pos(bar, tk, 2), brass_chord(sr, voic, dur, 0.9 if ln < 20 else 0.75),
                      gain=0.9)
            # ---- pads in B and C
            if sec in ("B", "C"):
                dur = TPB * T.tick / sr
                for m in chord(TON, SC, ch, 3, 62):
                    T.add("pad", T.pos(bar, 0), saw_pad_note(sr, m, dur, 2400.0, 0.2, 0.5, 4, 7), gain=0.7)
            # ---- pluck hook
            if sec == "B" or (sec == "C" and not fill) or (sec == "A" and var == 1 and b >= 4):
                for tk, ln, m, v in motif_notes(DEMB_LEAD[bar % 2], ch, 14, TON, SC):
                    dur = round(ln * T.tick / sr, 3)
                    T.add("lead", T.pos(bar, tk, 2), pluck_note(sr, m, dur, 0.85 if tk % 24 == 0 else 0.7), pan=0.05)
        bar0 = si * 8
        if sec != "C":
            T.add("fx", T.pos(bar0, 0), crash(sr, 1.2, si % 2 + 6), pan=0.3, gain=0.5)
        if si > 0 and PLAN[si - 1][0] == "C" or sec == "B":
            rs = riser(sr, 2 * TPB * T.tick / sr, si + 30)
            T.add("fx", T.pos(bar0, 0) - len(rs), rs, gain=0.5)
            T.add("fx", T.pos(bar0, 0), impact(sr, si + 3), gain=0.4)
    T.mono_line("bass", bass, glide=0.05, decay=0.5, rel=0.02, drive=1.8, harm=0.15)
    mid = [(s, d, m + 12, sl, v) for s, d, m, sl, v in bass]
    T.mono_line("bass2", mid, glide=0.05, decay=0.3, rel=0.02, drive=2.5, wave="saw", cutoff=900.0)
    levels = {"kick": -17.5, "snare": -16.5, "hats": -25.0, "perc": -23.0, "bass": -17.5, "bass2": -22.0,
              "keys": -18.0, "lead": -19.5, "pad": -24.0, "fx": -26.0}
    sends = {"snare": 0.2, "keys": 0.2, "lead": 0.3, "pad": 0.3, "perc": 0.15, "fx": 0.2}
    return T.finish(levels, sends, wet=0.35, rt60=1.5, duck={"pad": 0.3, "keys": 0.2, "bass2": 0.2},
                    hp_bus={"keys": 150.0, "lead": 250.0, "pad": 150.0, "bass2": 60.0},
                    delay=("lead", 0.75, 0.4, 0.35), label="radio_dembow")


# ======================================================================== sfx

def finish_sfx(x, db=-18.0, peak=0.89, sr=SR, fin=0.001, fout=0.02):
    x = fftfilt(x, hp(35.0, 2), sr)
    x = fade(x, sr, fin, fout)
    g = 10 ** ((db - loud(x, sr)) / 20.0)
    pk = float(np.max(np.abs(x)))
    if pk * g > peak:
        # peaky one-shot: up to 6 dB of smooth limiting (no clipping), then turn it down if needed
        g = min(g, peak / pk * 10 ** (6.0 / 20.0))
        y, _, _ = limiter(np.stack([x * g, x * g]), peak, sr, rel=0.08)
        return y[0]
    return x * g


def step(v):
    """Sneaker on asphalt: heel thump + rubber scuff + grit, toe roll ~50 ms later."""
    rng = np.random.default_rng(100 + v)
    n = ns(0.24)
    t = tn(n)
    x = np.zeros(n)
    f = (85 + 15 * v) * (1 + 0.6 * np.exp(-t / 0.01))
    heel = np.sin(TAU * np.cumsum(f) / SR) * np.exp(-t / 0.022)
    heel += butter(noise(n, rng), "lowpass", 1200) * np.exp(-t / 0.012) * 0.5
    x += heel
    d = ns(0.045 + 0.012 * rng.uniform())
    m = n - d
    tt = tn(m)
    scuff = butter(noise(m, rng), "bandpass", [1600 + 300 * v, 5200]) * (np.clip(tt / 0.006, 0, 1) * np.exp(-tt / 0.03))
    grit = np.zeros(m)
    for _ in range(14):
        k = int(rng.uniform(0, 0.05) * SR)
        if k < m:
            grit[k] += rng.uniform(-1, 1)
    grit = butter(grit, "bandpass", [2500, 9000]) * 3.0
    toe = 0.35 * scuff + 0.25 * grit + 0.4 * np.sin(TAU * 120 * tt) * np.exp(-tt / 0.015)
    x[d:] += toe
    if v == 3:
        sq = np.sin(TAU * np.cumsum(1900 + 500 * tt[: ns(0.03)]) / SR) * np.hanning(ns(0.03))
        x[d + ns(0.01): d + ns(0.01) + len(sq)] += 0.08 * sq
    return finish_sfx(x, -21.0, fout=0.03)


def spray_loop():
    """Aerosol hiss, exactly periodic over L (circular filters), with nozzle flutter + spits."""
    rng = np.random.default_rng(301)
    L = 1.5
    n = ns(L)
    x = fftfilt(noise(n, rng), chain(hp(2400.0, 2), summ(flat(0.5), bp(6500.0, 1.2, 1.2), bp(11000.0, 2.0, 0.6))))
    x *= 1.0 + 0.12 * lfo(n, 9.0, rng) + 0.05 * np.sin(TAU * qf(31.0, L) * tn(n))
    spit = np.zeros(n)
    for _ in range(18):
        add_wrap(spit, rng.integers(0, n), rng.uniform(-1, 1) * np.exp(-tn(ns(0.004)) / 0.0008))
    x += fftfilt(spit, hp(3000.0, 2)) * 1.5
    x = set_rms(x, -19.0, 0.89)
    return with_tail(x)


def spray_rattle():
    """Can shake: the mixing ball clacks against both ends, two shakes, hollow can body."""
    rng = np.random.default_rng(302)
    n = ns(0.95)
    x = np.zeros(n)
    for shake0 in (0.0, 0.45):
        for k in range(7):
            tt = shake0 + k * 0.055 + rng.uniform(-0.006, 0.006)
            m = ns(0.05)
            fs = [rng.uniform(2600, 3200), rng.uniform(4300, 5100), rng.uniform(6800, 7600)]
            c = modes(m, SR, fs, [1.0, 0.7, 0.4], [0.008, 0.006, 0.004], rng)
            c += butter(noise(m, rng), "highpass", 3000) * np.exp(-tn(m) / 0.0015) * 0.6
            add_at(x, ns(tt), c * (1.0 if k % 2 == 0 else 0.6) * (1 - 0.06 * k))
    body = butter(x, "bandpass", [900, 1500]) * 1.5
    return finish_sfx(x + body, -20.0)


def punch(v):
    """Body hit: low thump + skin slap + cloth swish before it."""
    rng = np.random.default_rng(400 + v)
    pre = 0.06
    n = ns(0.4 + pre)
    x = np.zeros(n)
    m = ns(pre)
    w = butter(noise(m, rng), "bandpass", [600, 3000]) * np.linspace(0, 1, m) ** 2 * 0.25
    x[:m] += w
    k = n - m
    t = tn(k)
    f = (95 + 20 * v) * (1 + 0.9 * np.exp(-t / 0.012))
    thump = np.sin(TAU * np.cumsum(f) / SR) * np.exp(-t / (0.07 + 0.02 * v))
    slap = butter(noise(k, rng), "bandpass", [1200 + 300 * v, 4500]) * np.exp(-t / 0.01)
    whomp = butter(noise(k, rng), "lowpass", 400) * np.exp(-t / 0.05)
    x[m:] += np.tanh(2.5 * (thump + 0.6 * slap + 0.7 * whomp))
    return finish_sfx(x, -15.0, fout=0.05)


def door_open():
    """Car door opening: handle clack, latch release chunk, seal peel, faint hinge."""
    rng = np.random.default_rng(501)
    n = ns(0.8)
    x = np.zeros(n)
    add_at(x, 0, modes(ns(0.05), SR, [1100, 2350, 3900], [1, 0.6, 0.3], [0.012, 0.008, 0.005], rng))
    m = ns(0.25)
    t = tn(m)
    chunk = np.sin(TAU * 140 * t) * np.exp(-t / 0.03) + modes(m, SR, [2100, 3350, 5200], [0.5, 0.4, 0.2],
                                                                [0.05, 0.03, 0.02], rng)
    add_at(x, ns(0.09), chunk)
    m = ns(0.35)
    peel = butter(noise(m, rng), "lowpass", 900) * np.sin(np.linspace(0, np.pi, m)) ** 2 * 0.3
    add_at(x, ns(0.13), peel)
    m = ns(0.35)
    t = tn(m)
    creak = np.zeros(m)
    tick_t = 0.0
    while tick_t < 0.33:
        creak[ns(tick_t)] = rng.uniform(0.5, 1.0)
        tick_t += 1.0 / (60 + 30 * tick_t / 0.33 + rng.uniform(-5, 5))
    creak = butter(creak, "bandpass", [1300, 2200]) * np.sin(np.linspace(0, np.pi, m)) * 0.6
    add_at(x, ns(0.3), creak)
    return finish_sfx(x, -19.0, fout=0.05)


def door_close():
    """Car door slam: air push, heavy body thump, latch clank, short panel rattle."""
    rng = np.random.default_rng(502)
    n = ns(0.9)
    x = np.zeros(n)
    m = ns(0.14)
    x[:m] += butter(noise(m, rng), "lowpass", 600) * np.linspace(0, 1, m) ** 3 * 0.25
    s0 = ns(0.14)
    m = n - s0
    t = tn(m)
    f = 62 * (1 + 0.8 * np.exp(-t / 0.015))
    body = np.sin(TAU * np.cumsum(f) / SR) * np.exp(-t / 0.14)
    thud = butter(noise(m, rng), "bandpass", [150, 500]) * np.exp(-t / 0.04) * 1.5
    clank = modes(m, SR, [1700, 2900, 4400, 6100], [0.6, 0.5, 0.3, 0.15], [0.06, 0.04, 0.03, 0.02], rng)
    y = np.tanh(2.0 * (0.55 * body + thud)) + 0.6 * clank
    for k in range(5):
        tt = ns(0.06 + 0.035 * k + rng.uniform(0, 0.01))
        r = modes(ns(0.03), SR, [rng.uniform(900, 1400), rng.uniform(2500, 3500)], [1, 0.5], [0.01, 0.006], rng)
        add_at(y, tt, r * 0.12 * (1 - 0.15 * k))
    x[s0:] += y
    return finish_sfx(x, -15.0, fout=0.1)


def siren_loop():
    """Italian police two-tone ('bitonale'): hi-lo alternation, compression-driver horn.
    Tone frequencies are scaled so the total phase over L is a whole number of cycles."""
    L = 2.4
    n = ns(L)
    t = tn(n)
    hi_f, lo_f = 587.0, 440.0
    sq = np.sign(np.sin(TAU * t / 1.2))                          # +1 first half of each 1.2 s
    sq = fftfilt(sq, lp(25.0, 2))                                # ~25 ms glide between tones
    f = lo_f + (hi_f - lo_f) * (sq + 1) / 2
    cyc = np.sum(f) / SR
    f *= round(cyc) / cyc
    ph = (np.cumsum(f) / SR) % 1.0
    dt = f / SR
    x = np.where(ph < 0.42, 1.0, -1.0) + polyblep(ph, dt) - polyblep((ph + 0.58) % 1.0, dt)
    x += 0.5 * np.sin(TAU * ph)
    x = fftfilt(x, chain(hp(350.0, 2), summ(flat(0.4), bp(1250.0, 1.5, 1.2), bp(2600.0, 2.5, 0.6)), lp(6000.0, 2)))
    x = np.tanh(1.8 * x / np.max(np.abs(x)))
    x = set_rms(x, -14.0, 0.89)
    return with_tail(x)


def _stab(midis, dur, sr=SR, vel=0.95):
    return brass_chord(sr, tuple(midis), dur, vel)


def busted():
    """'Busted' stinger: two orchestral-ish brass hits (low, then lower) on a boom + snare, reverb."""
    rng = np.random.default_rng(601)
    n = ns(1.6)
    x = np.zeros(n)
    add_at(x, 0, impact(SR, 1) * 0.5)
    add_at(x, 0, _stab([53, 56, 60, 65], 0.22) * 0.8)
    add_at(x, 0, snare(SR, 200.0, 0.07, 0.18, 1200.0, 8000.0, 0.8, 9) * 0.5)
    s = ns(0.32)
    add_at(x, s, impact(SR, 2) * 0.55)
    add_at(x, s, _stab([49, 52, 56, 61], 0.7) * 0.9)
    add_at(x, s, snare(SR, 180.0, 0.08, 0.2, 1200.0, 8000.0, 0.8, 10) * 0.6)
    add_at(x, s, crash(SR, 1.0, 11)[: n - s] * 0.25)
    y = reverb_oneshot(x, SR, 1.4, 0.3, seed=1)
    y = y[: ns(2.4)]
    _ = rng
    return finish_sfx(y, -14.0, fout=0.4)


def ko():
    """'Wasted'-style KO stinger: reverse swell into a heavy slow boom, dark chord sagging down
    in pitch like a tape slowing, heartbeat thumps."""
    rng = np.random.default_rng(602)
    n = ns(3.4)
    x = np.zeros(n)
    sw = reverb_oneshot(_stab([38, 45, 50, 53], 0.3), SR, 1.6, 1.0, seed=2)
    sw = norm(sw[: ns(0.7)][::-1]) * np.linspace(0, 1, ns(0.7)) ** 2
    add_at(x, 0, sw * 0.5)
    s = ns(0.7)
    add_at(x, s, impact(SR, 3) * 0.45)
    m = n - s
    t = tn(m)
    sag = 2 ** (-np.clip(t - 0.4, 0, None) * 0.5 / 12)            # pitch slides down ~1 semitone/2 s
    chord_x = np.zeros(m)
    for mm in (38, 45, 48, 53, 57):
        for c in (-6, 6):
            chord_x += osc(midi_hz(mm) * 2 ** (c / 1200) * sag, m, "saw", SR, phase0=rng.uniform())
    chord_x = butter(chord_x, "lowpass", 1200) * np.exp(-t / 1.2) * np.clip(t / 0.01, 0, 1)
    add_at(x, s, chord_x / 10 * 1.3)
    for k, tt in enumerate((1.5, 1.75, 2.5, 2.75)):
        add_at(x, ns(tt), kick(SR, 45.0, 80.0, 0.03, 0.12, 0.0, 1.2) * (0.35 if k % 2 == 0 else 0.25))
    y = reverb_oneshot(x, SR, 2.0, 0.25, seed=3)[:n]
    return finish_sfx(y, -15.0, fout=0.6)


def cash():
    """Money pickup: bright two-tone 'ka-ching' bell + coins and a note rustle."""
    rng = np.random.default_rng(603)
    n = ns(0.8)
    x = np.zeros(n)
    add_at(x, 0, bell_note(SR, 88, 0.3, 2.0, 1.2)[:n] * 0.6)
    add_at(x, ns(0.07), bell_note(SR, 95, 0.5, 2.0, 1.4)[: n - ns(0.07)] * 0.8)
    for _ in range(14):
        tt = rng.uniform(0.0, 0.3)
        m = ns(0.12)
        c = modes(m, SR, [rng.uniform(3500, 6500), rng.uniform(7000, 11000)], [1, 0.5], [0.04, 0.02], rng)
        add_at(x, ns(tt), c * rng.uniform(0.1, 0.25))
    m = ns(0.2)
    rustle = butter(noise(m, rng), "bandpass", [2000, 8000]) * np.sin(np.linspace(0, np.pi, m)) * 0.15
    add_at(x, ns(0.02), rustle)
    return finish_sfx(x, -17.0, fout=0.2)


def _scratch(src, motion, sr=SR):
    """Turntable scratch: read src at a position curve (seconds), crossfader gating zero crossings."""
    pos = np.clip(motion * sr, 0, len(src) - 2)
    y = np.interp(pos, np.arange(len(src)), src)
    speed = np.abs(np.gradient(motion)) * sr
    y *= np.clip(speed / 0.3, 0, 1)
    return y


def respect():
    """Graffiti done: kick+snare hit, scratched brass 'ahh' (baby + chirp scratches), shimmer chime."""
    rng = np.random.default_rng(604)
    n = ns(1.7)
    x = np.zeros(n)
    src = _stab([55, 59, 62, 67], 0.5, vel=1.0)
    src = src + 0.4 * butter(noise(len(src), rng), "bandpass", [700, 1500]) * np.exp(-tn(len(src)) / 0.2)
    m = ns(0.75)
    t = tn(m)
    # hand motion: forward-back strokes, the last one a fast chirp
    motion = 0.05 + 0.09 * (1 - np.cos(TAU * t / 0.25)) / 2
    motion = np.where(t > 0.5, 0.05 + 0.12 * np.abs(np.sin(TAU * (t - 0.5) / 0.25)), motion)
    sc = _scratch(src, motion)
    fader = np.where((t > 0.5) & (((t - 0.5) % 0.0625) > 0.04), 0.0, 1.0)
    fader = np.convolve(fader, np.ones(48) / 48, "same")
    add_at(x, ns(0.08), sc * fader * 1.2)
    add_at(x, 0, kick(SR, 50.0, 170.0) * 0.8)
    add_at(x, 0, snare(SR, 210.0, 0.06, 0.15, 1500.0, 9000.0, 0.6, 12) * 0.6)
    add_at(x, ns(0.84), kick(SR, 50.0, 170.0) * 0.7)
    add_at(x, ns(0.84), _stab([55, 59, 62, 67, 71], 0.45) * 0.7)
    for k, mm in enumerate((86, 91, 95)):
        add_at(x, ns(0.9 + 0.06 * k), bell_note(SR, mm, 0.4)[: n - ns(0.9 + 0.06 * k)] * 0.25)
    y = reverb_oneshot(x, SR, 1.0, 0.18, seed=4)[:n]
    return finish_sfx(y, -15.0, fout=0.3)


def mission_start():
    """Mission start: low drum pulse building, filtered riser, three hits 'dum - dum - DAAH'."""
    rng = np.random.default_rng(605)
    n = ns(2.0)
    x = np.zeros(n)
    bpm = 100.0
    beat = 60 / bpm
    for k in range(3):
        add_at(x, ns(k * beat * 0.5), tom(SR, 80.0 + 10 * k, k) * (0.5 + 0.15 * k))
    rs = riser(SR, 0.75, 7)
    add_at(x, 0, rs * 0.35)
    s = ns(0.75)
    add_at(x, s, kick(SR, 50.0, 170.0))
    add_at(x, s, clap(SR, 4))
    add_at(x, s, _stab([50, 53, 57, 62], 0.6) * 0.9)
    add_at(x, s, crash(SR, 1.0, 12)[: n - s] * 0.25)
    _ = rng
    y = reverb_oneshot(x, SR, 1.3, 0.25, seed=5)[:n]
    return finish_sfx(y, -14.5, fout=0.4)


def mission_pass():
    """Mission passed: one bar of boom-bap (100 BPM) under an ascending brass riff I-IV-V-I in Bb,
    a scratch flourish on beat 3, final chord ringing out (~3.2 s)."""
    rng = np.random.default_rng(606)
    n = ns(3.3)
    x = np.zeros(n)
    beat = 0.6
    B = lambda k: ns(k * beat)                                 # noqa: E731
    K = kick(SR, 50.0, 170.0, 0.03, 0.25)
    S = snare(SR, 200.0, 0.06, 0.15, 1500.0, 9000.0, 0.7, 13)
    for k in (0, 1.75, 2.5):
        add_at(x, B(k), K)
    for k in (1, 3):
        add_at(x, B(k), S * 0.8)
        add_at(x, B(k), clap(SR, 5) * 0.4)
    for k in np.arange(0, 4, 0.5):
        add_at(x, B(k), hat(SR, 0.04, 1.0, int(k * 2) % 4) * (0.3 if k % 1 else 0.4))
    riff = [(0.0, [58, 62, 65, 70], 0.3), (1.5, [63, 67, 70, 75], 0.3), (3.0, [65, 69, 72, 77], 0.3),
            (4.0, [70, 74, 77, 82], 0.9)]
    for k, ch, d in riff:
        add_at(x, B(k), _stab(ch, d, vel=1.0) * (1.0 if k < 4 else 1.1))
        add_at(x, B(k), _stab([c - 12 for c in ch[:2]], d, vel=0.8) * 0.5)
    add_at(x, B(4), K)
    add_at(x, B(4), crash(SR, 1.4, 13)[: n - B(4)] * 0.35)
    m = ns(0.3)
    t = tn(m)
    src = _stab([70, 74, 77], 0.4)
    sc = _scratch(src, 0.04 + 0.08 * np.abs(np.sin(TAU * t / 0.3)))
    add_at(x, B(2.5), sc * 0.6)
    for k, mm in enumerate((82, 86, 89, 94)):
        add_at(x, B(4) + ns(0.05 * k), bell_note(SR, mm, 0.6)[: n - B(4) - ns(0.05 * k)] * 0.2)
    _ = rng
    y = reverb_oneshot(x, SR, 1.5, 0.25, seed=6)[:n]
    return finish_sfx(y, -14.0, fout=0.5)


def mission_fail():
    """Mission failed: descending minor brass, a dragging beat that slows to a halt (tape stop)."""
    n = ns(2.6)
    x = np.zeros(n)
    beat = 0.6
    for k, (ch, d) in enumerate([([57, 60, 64], 0.35), ([56, 59, 63], 0.35), ([55, 58, 62], 0.35),
                                 ([50, 53, 57, 62], 1.0)]):
        add_at(x, ns(k * beat * 0.75), _stab(ch, d, vel=0.85))
    add_at(x, 0, kick(SR, 50.0, 160.0))
    add_at(x, ns(0.9), snare(SR, 200.0, 0.06, 0.15, 1500.0, 9000.0, 0.7, 14) * 0.7)
    add_at(x, ns(1.35), kick(SR, 50.0, 160.0))
    # tape stop: read position slows down over the last 1.2 s
    t = tn(n)
    t0 = 1.35
    rate = np.where(t < t0, 1.0, np.clip(1 - (t - t0) / 1.1, 0, 1) ** 1.5)
    readpos = np.cumsum(rate) - 1
    y = np.interp(readpos, np.arange(n), x)
    y = reverb_oneshot(y, SR, 1.2, 0.2, seed=8)[:n]
    return finish_sfx(y, -15.0, fout=0.3)


def phone():
    """Phone message ping: three quick marimba-bell notes going up, then a soft echo."""
    n = ns(1.0)
    x = np.zeros(n)
    for k, (tt, mm) in enumerate([(0.0, 84), (0.09, 88), (0.18, 91), (0.42, 91)]):
        s = marimba_note(SR, mm, 0.9) + 0.5 * bell_note(SR, mm + 12, 0.2, 2.0, 0.8)[: ns(1.2)]
        add_at(x, ns(tt), s * (0.4 if k == 3 else 1.0))
    return finish_sfx(x, -18.0, fout=0.2)


def whistle():
    """Pedestrian whistle 'fiu-fiuu': two glides with vibrato and breath."""
    rng = np.random.default_rng(608)
    n = ns(0.95)
    x = np.zeros(n)
    for s0, d, (fa, fb, fc) in ((0.0, 0.2, (1300, 2300, 2200)), (0.3, 0.55, (1250, 2500, 1700))):
        m = ns(d)
        t = tn(m) / d
        f = np.where(t < 0.35, fa + (fb - fa) * (t / 0.35) ** 0.6, fb + (fc - fb) * np.clip((t - 0.35) / 0.65, 0, 1) ** 1.5)
        f *= 1 + 0.01 * np.sin(TAU * 7 * t * d)
        tone = np.sin(TAU * np.cumsum(f) / SR)
        br = butter(noise(m, rng), "bandpass", [1500, 4000]) * 0.08
        env = np.clip(t / 0.08, 0, 1) * np.clip((1 - t) / 0.15, 0, 1)
        add_at(x, ns(s0), (tone + br) * env)
    return finish_sfx(x, -19.0)


def radio_tune():
    """Radio static between stations (~0.4 s): flickering band noise, heterodyne whistle, crackles."""
    rng = np.random.default_rng(609)
    n = ns(0.42)
    t = tn(n)
    st = butter(noise(n, rng), "bandpass", [300, 4500])
    st *= 0.6 + 0.4 * np.abs(butter(noise(n, rng), "lowpass", 40))
    whis = np.sin(TAU * np.cumsum(3200 * np.exp(-t / 0.25) + 600) / SR) * 0.15
    cr = np.zeros(n)
    for _ in range(25):
        cr[rng.integers(0, n)] = rng.uniform(-1, 1)
    cr = butter(cr, "highpass", 2000) * 4
    x = st / rms(st) * 0.3 + whis + cr
    x *= np.clip(t / 0.02, 0, 1)
    return finish_sfx(x, -20.0, fout=0.06)


# ======================================================================== ambience

def _traffic(n, L, rng, level_lp=400.0, passes=4, swell=1.0):
    bed = fftfilt(noise(n, rng), chain(lp(level_lp, 2), hp(30.0, 1)))
    bed *= 1 + 0.25 * lfo(n, 0.08, rng)
    x = bed / rms(bed)
    for k in range(passes):
        c = (k + rng.uniform(0.1, 0.9)) * L / passes
        w = rng.uniform(2.0, 4.0)
        m = ns(w * 3)
        tt = tn(m) - w * 1.5
        env = np.exp(-0.5 * (tt / (w / 2.5)) ** 2)
        car = butter(noise(m, rng), "bandpass", [120, 1400]) * env
        hum = np.sin(TAU * np.cumsum(np.full(m, rng.uniform(70, 110)) * (1 + 0.03 * np.tanh(-tt))) / SR) * env * 0.3
        sig = car / rms(car) + hum
        add_wrap(x, ns(c - w * 1.5), sig * swell * 1.2)
    return fftfilt(x, lp(2500.0, 2))


def _chirp(rng, f0, f1, d):
    m = ns(d)
    t = tn(m) / d
    f = f0 + (f1 - f0) * t ** rng.uniform(0.5, 1.5)
    return np.sin(TAU * np.cumsum(f) / SR) * np.sin(np.pi * t) ** 2


def street_day():
    """Day: distant traffic bed with passing cars, a far scooter, sparrows and a blackbird phrase."""
    rng = np.random.default_rng(701)
    L = 20.0
    n = ns(L)
    x = _traffic(n, L, rng, 450.0, 4, 1.0)
    # far scooter (2-stroke buzz) crossing
    m = ns(5.0)
    t = tn(m)
    f = 95 + 25 * np.sin(np.pi * t / 5.0)
    sc = osc(f, m, "saw") * np.exp(-0.5 * ((t - 2.5) / 1.0) ** 2)
    add_wrap(x, ns(11.0), butter(sc, "lowpass", 700) * 0.6)
    birds = np.zeros(n)
    for g in range(9):
        t0 = rng.uniform(0, L)
        for k in range(int(rng.integers(3, 7))):
            c = _chirp(rng, rng.uniform(3500, 5200), rng.uniform(4200, 7000), rng.uniform(0.03, 0.07))
            add_wrap(birds, ns(t0 + k * rng.uniform(0.08, 0.14)), c * rng.uniform(0.4, 1.0))
    t0 = 6.3
    for k, (fa, fb, d) in enumerate([(2100, 2600, 0.18), (2600, 2300, 0.12), (1900, 2900, 0.22),
                                     (3000, 2400, 0.1), (2200, 2200, 0.25)]):
        add_wrap(birds, ns(t0 + 0.2 * k), _chirp(rng, fa, fb, d) * 0.7)
    birds = fftfilt(birds, hp(1500.0, 2))
    x = x / rms(x) + 0.35 * birds / rms(birds)
    return with_tail(set_rms(x, -30.0, 0.5))


def street_night():
    """Night: quieter, darker traffic, crickets (two singers, integer chirps per loop), far dog barks."""
    rng = np.random.default_rng(702)
    L = 20.0
    n = ns(L)
    x = _traffic(n, L, rng, 280.0, 2, 0.7)
    acc = np.zeros(n)
    for j, (fc, rate, pulses) in enumerate(((qf(4400.0, L), 1.75, 3), (qf(4900.0, L), 2.25, 4))):
        count = round(L * rate / 2)                              # whole number of chirps per loop
        period = L / count
        pm = ns(0.012)
        pulse = np.sin(np.linspace(0, np.pi, pm)) ** 2
        am = np.zeros(n)
        for k in range(count):
            for p in range(pulses):
                add_wrap(am, ns(k * period + p * 0.022 + 0.31 * j), pulse * (0.8 + 0.2 * rng.uniform()))
        one = fftfilt(am, lp(200.0, 1)) * np.sin(TAU * fc * tn(n))
        one *= 1 + 0.3 * lfo(n, 0.1, rng)
        acc += one / (rms(one) + 1e-9) * (1.0 if j == 0 else 0.7)
    for tb in (4.0, 4.45, 13.2, 13.55, 13.9):
        m = ns(0.16)
        t = tn(m)
        f0 = 480 + rng.uniform(-40, 40)
        f = f0 * (1.15 - 0.3 * t / 0.16)
        tone = sum(np.sin(TAU * h * np.cumsum(f) / SR) / h for h in range(1, 6))
        nz = butter(noise(m, rng), "bandpass", [700, 1600])
        bark = (tone + 0.6 * nz / rms(nz)) * np.clip(t / 0.01, 0, 1) * np.exp(-t / 0.06)
        bark = butter(bark, "lowpass", 1400)
        echo = np.concatenate([bark, np.zeros(ns(0.25))])
        echo[ns(0.12):ns(0.12) + m] += 0.3 * bark
        add_wrap(x, ns(tb), echo * 1.2)
    x = x / rms(x) + 0.25 * acc / rms(acc)
    return with_tail(set_rms(x, -32.0, 0.5))


# ======================================================================== build table

def builders():
    b = {
        "music/radio_alte_drill": station_drill,
        "music/radio_bazar": station_bazar,
        "music/radio_afro": station_afro,
        "music/radio_dembow": station_dembow,
    }
    for v in range(4):
        b["sfx/step_%d" % v] = (lambda v=v: step(v))
    for v in range(3):
        b["sfx/punch_%d" % v] = (lambda v=v: punch(v))
    b.update({
        "sfx/spray_loop": spray_loop, "sfx/spray_rattle": spray_rattle,
        "sfx/door_open": door_open, "sfx/door_close": door_close, "sfx/siren_loop": siren_loop,
        "sfx/busted": busted, "sfx/ko": ko, "sfx/cash": cash, "sfx/respect": respect,
        "sfx/mission_start": mission_start, "sfx/mission_pass": mission_pass, "sfx/mission_fail": mission_fail,
        "sfx/phone": phone, "sfx/whistle": whistle, "sfx/radio_tune": radio_tune,
        "amb/street_day": street_day, "amb/street_night": street_night,
    })
    return b


LOOPS = {"spray_loop", "siren_loop", "street_day", "street_night"}

DESCR = {
    "spray_loop": "aerosol hiss, loop (L + 0.25 s tail)", "spray_rattle": "spray can shake",
    "door_open": "car door open", "door_close": "car door slam", "siren_loop": "Italian police two-tone, loop",
    "busted": "busted stinger", "ko": "KO / wasted stinger", "cash": "money pickup",
    "respect": "graffiti done stinger (scratch)", "mission_start": "mission start stinger",
    "mission_pass": "mission passed stinger", "mission_fail": "mission failed stinger",
    "phone": "phone message ping", "whistle": "pedestrian whistle", "radio_tune": "radio static between stations",
    "street_day": "day street ambience, loop", "street_night": "night street ambience, loop",
}


def write_credits():
    lines = ["# ULA audio credits", "",
             "Every file in this folder is ORIGINAL and generated from scratch by `tools/build_ula_audio.py`",
             "(numpy + scipy synthesis: oscillators, FM, Karplus-Strong strings, filtered noise, synthetic",
             "reverb). No samples, recordings or third-party melodies are used. Rebuild with",
             "`python3 -I tools/build_ula_audio.py` (add `--check` for a numeric report).", "",
             "WAV loops are L + 0.25 s long, the last 0.25 s an exact copy of the first (loop_player.gd",
             "convention). The OGG stations loop natively without a tail.", "",
             "| file | duration | size | content |", "|---|---|---|---|"]
    import soundfile as sf
    for grp in ("music", "sfx", "amb"):
        d = os.path.join(OUT, grp)
        if not os.path.isdir(d):
            continue
        for fn in sorted(os.listdir(d)):
            if not fn.endswith((".wav", ".ogg")):
                continue
            p = os.path.join(d, fn)
            info = sf.info(p)
            base = fn.rsplit(".", 1)[0]
            key = grp + "/" + base
            if key in STATIONS:
                name, style, bpm, k = STATIONS[key]
                what = '"%s" radio station: %s, %d BPM, %s' % (name, style, bpm, k)
            elif base.startswith("step_"):
                what = "sneaker footstep on asphalt"
            elif base.startswith("punch_"):
                what = "punch hit"
            else:
                what = DESCR.get(base, "")
            lines.append("| %s/%s | %.2f s | %d KB | %s |" % (grp, fn, info.duration, os.path.getsize(p) // 1024,
                                                             what))
    with open(os.path.join(OUT, "CREDITS.md"), "w") as f:
        f.write("\n".join(lines) + "\n")
    print("  CREDITS.md")


# ======================================================================== check

def _bpm_estimate(x, sr):
    """Tempo from the autocorrelation of an onset envelope (spectral-flux-ish, 5.8 ms hop)."""
    hop = 256
    m = x.mean(axis=0) if x.ndim == 2 else x
    nfr = len(m) // hop
    fr = m[: nfr * hop].reshape(nfr, hop)
    e = np.log1p(100 * np.sqrt(np.mean(fr ** 2, axis=1)))
    hi = butter(m, "highpass", 3000, sr)[: nfr * hop].reshape(nfr, hop)
    e = e + np.log1p(100 * np.sqrt(np.mean(hi ** 2, axis=1)))
    o = np.maximum(np.diff(e), 0)
    o -= o.mean()
    ac = np.fft.irfft(np.abs(np.fft.rfft(o, 2 * len(o))) ** 2)[: len(o)]
    fps = sr / hop
    best, bv = 0, -1e9
    for bpm in np.arange(80.0, 160.0, 0.25):
        lag = fps * 60 / bpm
        v = sum(np.interp(lag * k, np.arange(len(ac)), ac) for k in (1, 2, 4))
        if v > bv:
            best, bv = bpm, v
    return best


def check():
    import soundfile as sf
    total = 0
    rows = []
    for grp in ("music", "sfx", "amb"):
        d = os.path.join(OUT, grp)
        if not os.path.isdir(d):
            continue
        for fn in sorted(os.listdir(d)):
            if not fn.endswith((".wav", ".ogg")):
                continue
            p = os.path.join(d, fn)
            total += os.path.getsize(p)
            x, sr = sf.read(p, always_2d=True)
            x = x.T
            name = grp + "/" + fn
            mono = x.mean(axis=0)
            pk = 20 * np.log10(np.max(np.abs(x)) + 1e-9)
            line = "%-28s %6.2f s %5d KB  pk %5.1f dBFS  rms %6.1f  loud %6.1f" % (
                name, x.shape[1] / sr, os.path.getsize(p) // 1024, pk, 20 * np.log10(rms(mono)), loud(x, sr))
            if pk > -0.05:
                line += "  CLIPS?"
            base = fn.rsplit(".", 1)[0]
            seam_of = None
            if fn.endswith(".ogg"):
                seam_of = x
            elif base in LOOPS:
                nt = int(TAIL * sr)
                L = x.shape[1] - nt
                tail_ok = np.allclose(x[:, L:], x[:, :nt])
                line += "  tail %s" % ("ok" if tail_ok else "BAD")
                seam_of = x[:, :L]
            if seam_of is not None:
                worst_pct, worst_d2 = 0.0, 0.0
                for c in range(seam_of.shape[0]):
                    y = seam_of[c]
                    step_ = np.abs(np.diff(y))
                    seam = abs(y[0] - y[-1])
                    worst_pct = max(worst_pct, 100.0 * np.mean(step_ < seam))
                    d2 = abs(y[-2] - 2 * y[-1] + y[0]) / (np.percentile(np.abs(np.diff(y, 2)), 99.9) + 1e-9)
                    worst_d2 = max(worst_d2, d2)
                line += "  seam pct %.1f d2/p99.9 %.2f" % (worst_pct, worst_d2)
            if fn.endswith(".ogg"):
                f = freqs(x.shape[1], sr)
                spec = np.abs(np.fft.rfft(mono)) ** 2
                cen = float(np.sum(f * spec) / np.sum(spec))
                low = 10 * np.log10(np.sum(spec[f < 120]) / np.sum(spec))
                side = rms(x[0] - x[1]) / (rms(x[0] + x[1]) + 1e-9)
                line += "\n%30s centroid %5.0f Hz  sub<120Hz %5.1f dB  side/mid %.2f  tempo~%.1f BPM" % (
                    "", cen, low, side, _bpm_estimate(x, sr))
            rows.append(line)
    print("\n".join(rows))
    print("total %.1f MB in %s" % (total / 1e6, os.path.relpath(OUT, ROOT)))


# ======================================================================== main

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="*", default=None)
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    if a.check:
        check()
        return
    for key, fn in builders().items():
        if a.only and not any(key.startswith(o) for o in a.only):
            continue
        print(key)
        x = fn()
        if key.startswith("music/"):
            write_station(key + ".ogg", x)
        else:
            write_wav(key + ".wav", x)
    write_credits()
    print("done. Re-import in Godot to pick up the new files.")


if __name__ == "__main__":
    main()
