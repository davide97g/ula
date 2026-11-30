#!/usr/bin/env python3
"""Builds every Neon Run sound into assets/audio/<group>/ (see assets/audio/CREDITS.md).

Everything is synthesized here from scratch (numpy + scipy): no samples, no recordings.

Groups:
  car/   engine layers (turbo inline-four `eng_*`, inline-six `eng6_*`, twin-rotor `engr_*`,
         cross-plane V8 `eng8_*`, flat-four `engb_*`, V12 `eng12_*`), turbo, blow-off valve,
         backfires, shift, nitrous, tyres, wind, road, rain spray, impacts, scrape, start, horn
  ui/    menu ticks, confirm/back/buy/error, race countdown, lap, finish stinger, whooshes
  amb/   city night bed, rain bed, garage room tone
  music/ garage_loop.ogg: original ~81 s breakbeat/electro loop (95 BPM, F minor)

Loop format (scripts/audio/loop_player.gd relies on it): a loop WAV is L + TAIL seconds long
and its last TAIL seconds are an exact copy of its first TAIL seconds. Every loop here is
built *exactly periodic* over L (integer cycles of every partial, noise shaped with circular
FFT filters, events wrapped around the loop end), so the seam [L-1 sample → 0] is as smooth
as any other pair of samples. Mono 16-bit WAV, 48 kHz.

The music is stereo Ogg Vorbis WITHOUT the tail (Godot loops OGG natively: set
`stream.loop = true`, see scripts/audio/sfx.gd `music_stream()`), seamless as rendered.

Usage:  python3 -I tools/build_audio.py [--only NAME ...] [--check]
  Needs numpy + scipy (+ soundfile for the OGG). If they are missing the script creates a
  private venv in build/audio-venv (or $NEON_AUDIO_VENV) and re-runs itself there.
  --only car/eng_on_3 ui/move ...   build just those (prefix match on "group/name")
  --check                           print duration / peak / RMS / seam stats of every file
Run Godot's import afterwards (open the editor or `godot --headless --import`).
"""

import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _bootstrap():
    try:
        import numpy  # noqa: F401
        import scipy  # noqa: F401
        return
    except ImportError:
        pass
    if os.environ.get("NEON_AUDIO_BOOTSTRAPPED"):
        sys.exit("numpy/scipy still missing inside the venv; aborting")
    venv = os.environ.get("NEON_AUDIO_VENV") or os.path.join(ROOT, "build", "audio-venv")
    py = os.path.join(venv, "bin", "python3")
    if not os.path.exists(py):
        print("creating audio venv in %s (numpy, scipy, soundfile)" % venv)
        subprocess.run([sys.executable, "-m", "venv", venv], check=True)
        subprocess.run([py, "-m", "pip", "install", "-q", "numpy", "scipy", "soundfile"], check=True)
    env = dict(os.environ, NEON_AUDIO_BOOTSTRAPPED="1")
    os.execve(py, [py, "-I", os.path.abspath(__file__)] + sys.argv[1:], env)


_bootstrap()

import argparse  # noqa: E402
import shutil  # noqa: E402

import numpy as np  # noqa: E402
from scipy import signal  # noqa: E402

OUT = os.path.join(ROOT, "assets", "audio")
TAIL = 0.25          # s duplicated at the end of every loop (keep in sync with sound_lib.gd)
SR = 48000           # everything (project mix rate is 48 kHz)
SR_MUSIC = 44100
TAU = 2.0 * np.pi


# ======================================================================== helpers

def write_wav(rel, x, sr=SR):
    path = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    pcm = np.clip(np.round(np.asarray(x, dtype=np.float64) * 32767.0), -32767, 32767).astype("<i2")
    data = pcm.tobytes()
    ch = 1 if pcm.ndim == 1 else pcm.shape[1]
    import struct
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 36 + len(data)) + b"WAVE")
        f.write(b"fmt " + struct.pack("<IHHIIHH", 16, 1, ch, sr, sr * 2 * ch, 2 * ch, 16))
        f.write(b"data" + struct.pack("<I", len(data)) + data)
    print("  %-28s %6.2f s  %5d KB" % (rel, len(pcm) / sr, os.path.getsize(path) // 1024))


def with_tail(x, sr=SR):
    """x exactly periodic (len = L): append a copy of its first TAIL seconds."""
    return np.concatenate([x, x[: int(TAIL * sr)]])


def freqs(n, sr=SR):
    return np.fft.rfftfreq(n, 1.0 / sr)


def fftfilt(x, resp, sr=SR, pad=0.0):
    """Filter by a complex frequency response resp(f) (array of f -> array).
    pad = 0: circular (keeps a loop exactly periodic). pad > 0: linear, x is zero-padded by
    pad seconds first (one-shots ring out) and the padded length is returned."""
    if pad > 0:
        x = np.concatenate([x, np.zeros(int(pad * sr))])
    n = len(x)
    return np.fft.irfft(np.fft.rfft(x) * resp(freqs(n, sr)), n)


def _s(f, f0):
    return 1j * np.maximum(f, 1e-3) / f0


def bp(f0, q, gain=1.0):
    """2nd-order (analog) band-pass, peak `gain` at f0."""
    return lambda f: gain * (_s(f, f0) / q) / (_s(f, f0) ** 2 + _s(f, f0) / q + 1.0)


def lp(fc, order=2):
    def r(f):
        s = _s(f, fc)
        h = 1.0 / (s * s + 1.41421356 * s + 1.0)          # Butterworth pair
        return h ** (order // 2) * (1.0 / (1.0 + s) if order % 2 else 1.0)
    return r


def hp(fc, order=2):
    def r(f):
        s = _s(f, fc)
        h = s * s / (s * s + 1.41421356 * s + 1.0)
        return h ** (order // 2) * (s / (1.0 + s) if order % 2 else 1.0)
    return r


def comb(delay_s, g):
    """Feedback comb (pipe standing waves): 1 / (1 - g e^{-j w d})."""
    return lambda f: (1.0 - g) / (1.0 - g * np.exp(-1j * TAU * f * delay_s))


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
    +4 dB presence shelf). Used to level layers that crossfade into each other."""
    f = freqs(len(x), sr)
    w = (f * f / (f * f + 100.0 ** 2)) * (1.0 + 0.6 * f * f / (f * f + 1800.0 ** 2))
    w *= 1.0 / (1.0 + (f / 12000.0) ** 4)
    y = np.fft.irfft(np.fft.rfft(x) * w, len(x))
    return 20 * np.log10(rms(y))


def set_loud(x, db, peak=0.95, sr=SR):
    x = x * 10 ** ((db - loud(x, sr)) / 20.0)
    return limit_peak(x, peak)


def set_rms(x, db, peak=0.95):
    x = x * (10 ** (db / 20.0) / rms(x))
    return limit_peak(x, peak)


def limit_peak(x, peak):
    pk = float(np.max(np.abs(x)))
    if pk > peak:
        # soft-knee clip above 70 % of the ceiling instead of turning everything down
        knee = 0.7 * peak
        a = np.abs(x)
        over = a > knee
        y = x.copy()
        y[over] = np.sign(x[over]) * (knee + (peak - knee) * np.tanh((a[over] - knee) / (peak - knee)))
        return y
    return x


def norm(x):
    return x / (np.max(np.abs(x)) + 1e-12)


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


def env_ad(n, att, dec, sr=SR, curve=1.0):
    t = tn(n, sr)
    a = np.clip(t / max(att, 1e-5), 0, 1)
    return a * np.exp(-np.maximum(t - att, 0) / dec) ** curve


def butter(x, kind, fc, sr=SR, order=2):
    sos = signal.butter(order, fc, kind, fs=sr, output="sos")
    return signal.sosfilt(sos, x)


def shaper(x, drive, bias=0.0):
    return np.tanh(drive * x + bias) - np.tanh(bias)


def midi_hz(m):
    return 440.0 * 2 ** ((m - 69) / 12.0)


# ======================================================================== engines
#
# A firing = an exhaust blowdown pulse (fast rise, short decay) + a turbulence noise burst.
# The pulse train goes through the exhaust system: a pipe comb (standing waves), a few
# damped body/muffler resonances and a rasp band, then a waveshaper (load- and rpm-dependent
# drive, asymmetric for even harmonics) for the hard-edged growl. Intake roar is noise
# through the airbox/turbo-inlet resonances, amplitude-pulsed at the firing rate.
# Per-cylinder strength/timing differences repeat every engine cycle (2 revs): they put
# energy at half and whole engine orders below the firing frequency, which is what makes
# an engine growl instead of buzz. Everything is placed circularly => exactly periodic.

ENGINE_RPM = (1000, 2500, 4000, 5500, 7000, 8500)

ENGINES = {
    "i4": dict(
        cyl=4,
        # strength / timing (fraction of firing period) per cylinder in firing order 1-3-4-2
        cyl_amp=(1.0, 0.80, 1.12, 0.88), cyl_dt=(0.0, 0.045, -0.03, 0.035),
        pipe=(1.65, 0.42),                       # m, comb feedback
        reso=((78.0, 1.3, 0.8), (165.0, 2.2, 0.8), (340.0, 3.0, 0.62), (690.0, 3.2, 0.45),
              (1350.0, 2.6, 0.30), (2900.0, 2.0, 0.16)),
        intake=((620.0, 1.3, 1.0), (1700.0, 2.2, 0.7), (3400.0, 3.0, 0.35)),
        drive=(1.6, 4.2), bias=0.32, lp_hz=9500.0, jitter=(0.07, 0.22),
        centroid_on=(520.0, 1950.0), centroid_off=(360.0, 1000.0),     # Hz at 1000 / 8500 rpm
    ),
    "i6": dict(
        cyl=6,
        cyl_amp=(1.0, 0.95, 1.04, 0.97, 1.03, 0.94), cyl_dt=(0.0, 0.02, -0.015, 0.01, -0.02, 0.012),
        pipe=(2.25, 0.30),
        reso=((92.0, 1.4, 1.0), (205.0, 2.0, 0.75), (450.0, 2.4, 0.55), (920.0, 2.2, 0.36),
              (1900.0, 2.0, 0.18), (3600.0, 1.8, 0.06)),
        intake=((540.0, 1.2, 1.0), (1400.0, 2.0, 0.5), (2800.0, 2.5, 0.2)),
        drive=(1.3, 2.8), bias=0.18, lp_hz=8000.0, jitter=(0.04, 0.14),
        centroid_on=(460.0, 1600.0), centroid_off=(320.0, 850.0),
    ),
    # twin-rotor: two even firings per rev with very long port events -> a dense, buzzy,
    # saw-like note with little low-order growl; bright rasp, short pipe
    "rotary": dict(
        cyl=4,
        cyl_amp=(1.0, 0.97, 1.02, 0.99), cyl_dt=(0.0, 0.008, -0.006, 0.004),
        pipe=(1.2, 0.36),
        reso=((110.0, 1.2, 0.9), (240.0, 1.8, 0.8), (520.0, 2.4, 0.72), (1050.0, 2.6, 0.62),
              (2100.0, 2.4, 0.42), (4200.0, 2.0, 0.24)),
        intake=((800.0, 1.4, 1.0), (2000.0, 2.2, 0.6), (3800.0, 3.0, 0.3)),
        drive=(2.2, 5.0), bias=0.12, lp_hz=10500.0, jitter=(0.03, 0.12),
        centroid_on=(620.0, 2300.0), centroid_off=(420.0, 1150.0),
    ),
    # cross-plane V8 into one system: per-bank pulse strength/timing alternate unevenly
    # (bank order L R L L R L R R) -> strong half/whole orders = burble; long, deep pipe
    "v8": dict(
        cyl=8,
        cyl_amp=(1.0, 0.8, 1.06, 0.97, 0.78, 1.04, 0.84, 0.8),
        cyl_dt=(0.0, 0.06, -0.04, 0.05, -0.03, 0.06, -0.05, 0.02),
        pipe=(2.6, 0.35),
        reso=((62.0, 1.2, 1.0), (130.0, 1.8, 0.85), (280.0, 2.4, 0.6), (560.0, 2.6, 0.4),
              (1150.0, 2.4, 0.24), (2400.0, 2.0, 0.1)),
        intake=((420.0, 1.2, 1.0), (1100.0, 2.0, 0.5), (2400.0, 2.5, 0.2)),
        drive=(1.8, 3.6), bias=0.3, lp_hz=7000.0, jitter=(0.06, 0.18),
        centroid_on=(380.0, 1350.0), centroid_off=(260.0, 720.0),
    ),
    # flat-four with unequal-length headers: paired pulses bunch up -> the off-beat rumble
    "flat4": dict(
        cyl=4,
        cyl_amp=(1.0, 0.72, 1.15, 0.8), cyl_dt=(0.0, 0.11, -0.02, 0.09),
        pipe=(1.9, 0.4),
        reso=((70.0, 1.3, 1.0), (150.0, 2.0, 0.85), (310.0, 2.6, 0.6), (640.0, 3.0, 0.42),
              (1300.0, 2.6, 0.26), (2800.0, 2.0, 0.12)),
        intake=((560.0, 1.3, 1.0), (1500.0, 2.2, 0.6), (3100.0, 3.0, 0.3)),
        drive=(1.7, 4.0), bias=0.34, lp_hz=9000.0, jitter=(0.08, 0.22),
        centroid_on=(470.0, 1750.0), centroid_off=(330.0, 900.0),
    ),
    # "Deep": big-block cross-plane V8 through long, large-bore pipes and big mufflers. Very
    # uneven bank pulses (lazy burble at idle), low body resonances, soft saturation and
    # almost no high rasp: a round, chesty rumble that stays pleasant at high revs.
    "deep": dict(
        cyl=8,
        cyl_amp=(1.0, 0.74, 1.1, 0.95, 0.7, 1.08, 0.8, 0.76),
        cyl_dt=(0.0, 0.08, -0.05, 0.06, -0.04, 0.07, -0.06, 0.03),
        pipe=(3.4, 0.45),
        reso=((46.0, 1.1, 1.0), (94.0, 1.5, 0.95), (182.0, 2.0, 0.72), (360.0, 2.4, 0.42),
              (740.0, 2.4, 0.18), (1500.0, 2.0, 0.06)),
        intake=((300.0, 1.1, 1.0), (800.0, 1.8, 0.35), (1800.0, 2.2, 0.1)),
        drive=(1.15, 2.3), bias=0.36, lp_hz=4800.0, jitter=(0.08, 0.2),
        centroid_on=(230.0, 880.0), centroid_off=(170.0, 470.0),
        fizz=0.2, mech=0.3,
    ),
    # V12: six even firings per rev, tight balance -> smooth, high, silky scream
    "v12": dict(
        cyl=12,
        cyl_amp=(1.0, 0.98, 1.02, 0.99, 1.01, 0.97, 1.0, 0.99, 1.02, 0.98, 1.01, 0.99),
        cyl_dt=(0.0, 0.01, -0.008, 0.006, -0.01, 0.008, 0.0, -0.006, 0.01, -0.004, 0.006, -0.008),
        pipe=(2.0, 0.28),
        reso=((120.0, 1.4, 0.8), (260.0, 2.0, 0.8), (560.0, 2.4, 0.7), (1150.0, 2.6, 0.55),
              (2300.0, 2.4, 0.35), (4600.0, 2.0, 0.18)),
        intake=((700.0, 1.3, 1.0), (1800.0, 2.0, 0.6), (3600.0, 2.6, 0.3)),
        drive=(1.4, 3.0), bias=0.15, lp_hz=11000.0, jitter=(0.03, 0.1),
        centroid_on=(560.0, 2400.0), centroid_off=(380.0, 1200.0),
    ),
}


def firing_train(n, times, amps, rpm_at, load, rng, sr=SR, circular=True, noisy=1.0):
    """Blowdown pulses at `times` (samples, float) with `amps`; rpm_at(i) gives the rpm at
    firing i (pulse widths scale with it)."""
    x = np.zeros(n)
    for i, (t0, a) in enumerate(zip(times, amps)):
        rpm = rpm_at(i)
        ta = np.interp(rpm, (800, 9000), (0.0016, 0.00045))    # rise time
        td = np.interp(rpm, (800, 9000), (0.0050, 0.0011))     # pulse decay
        tz = np.interp(rpm, (800, 9000), (0.0070, 0.0016))     # turbulence decay
        L = int((ta + 6 * max(td, tz)) * sr)
        t = np.arange(L) / sr
        frac = t0 - np.floor(t0)
        t = t - frac / sr
        t = np.maximum(t, 0.0)
        pulse = np.where(t < ta, (t / ta) * np.exp(1.0 - t / ta), np.exp(-(t - ta) / td))
        turb = rng.standard_normal(L) * np.exp(-t / tz) * (0.25 + 0.55 * load) * noisy
        k = a * (pulse + turb)
        # negative rebound (pressure swing) keeps it from being a DC-ish thump train
        k -= a * 0.35 * np.exp(-np.maximum(t - 2.2 * td, 0) / (3 * td)) * (t > 2.2 * td)
        if circular:
            add_wrap(x, int(np.floor(t0)), k)
        else:
            add_at(x, int(np.floor(t0)), k)
    return x


def exhaust_response(spec, load, rev):
    d, g = spec["pipe"]
    rs = [bp(f, q, a * ((0.55 + 0.45 * load) if f > 1000 else 1.0) * ((0.7 + 0.6 * rev) if f > 2000 else 1.0))
          for f, q, a in spec["reso"]]
    return chain(summ(flat(0.10 + 0.08 * load), *rs), comb(2.0 * d / 343.0, g), hp(28.0, 2))


def engine_post(x, spec, load, rev, sr=SR):
    x = x / (rms(x) + 1e-12) * 0.25
    lo, hi = spec["drive"]
    drive = lo + (hi - lo) * (0.25 + 0.75 * load) * (0.35 + 0.65 * rev)
    x = shaper(x, drive, spec["bias"])
    # rasp: a little extra fizz on top at high revs under load (post-shaper band)
    fz = fftfilt(x, chain(hp(2500.0, 2), lp(7000.0, 2)), sr)
    x = x + spec.get("fizz", 1.0) * (0.15 + 0.45 * rev * load) * fz
    x = fftfilt(x, chain(lp(spec["lp_hz"] * (0.75 + 0.25 * load), 2), hp(30.0, 2)), sr)
    return x


def engine_layer(char, rpm, load, seed):
    spec = ENGINES[char]
    rng = np.random.default_rng(seed)
    cyl = spec["cyl"]
    cycle = 120.0 / rpm                       # one engine cycle (2 revs) = all cylinders fire once
    k = max(1, round(1.7 / cycle))            # whole cycles in a ~1.7 s loop
    n = round(k * cycle * SR)
    events = k * cyl
    period = n / events                       # samples per firing (exact for this loop)
    rev = (rpm - 1000.0) / 7500.0
    spread = np.interp(rev, (0, 1), (1.0, 0.45))
    jit = spec["jitter"][0] if load > 0.5 else spec["jitter"][1]
    times, amps = [], []
    for e in range(events):
        c = e % cyl
        a = (spec["cyl_amp"][c] ** (1.6 * spread)) * (1.0 + rng.normal(0, jit))
        if load < 0.5:
            a *= 0.55
            if rng.random() < 0.10 * (0.4 + rev):
                a *= rng.uniform(0.2, 0.5)          # lean / partial burn on overrun
            elif rng.random() < 0.05 * (0.3 + rev):
                a *= rng.uniform(1.5, 2.1)          # burble pop
        t = (e + spec["cyl_dt"][c] * spread + rng.normal(0, 0.008 * spread)) * period
        times.append(t)
        amps.append(max(a, 0.05))
    pulses = firing_train(n, times, amps, lambda i: rpm, load, rng, noisy=1.0 if load > 0.5 else 0.6)
    exh = fftfilt(pulses, exhaust_response(spec, load, rev))
    # intake roar: resonant noise pulsed by the intake strokes (same firing rate)
    t = np.arange(n)
    ph = (t / period) % 1.0
    env = (0.35 + 0.65 * np.exp(-((ph - 0.3) / 0.22) ** 2))
    intake = fftfilt(rng.standard_normal(n), summ(*[bp(f, q, a) for f, q, a in spec["intake"]]))
    intake *= env
    ig = (0.10 + 0.32 * rev) * (1.0 if load > 0.5 else 0.22)
    # mechanical: valvetrain / timing-belt tick at the camshaft rate (= cycle/…): faint high band
    mech = fftfilt(rng.standard_normal(n), chain(bp(5200.0, 3.0), flat(1.0))) * (0.5 + 0.5 * np.cos(TAU * ph))
    x = exh / rms(exh) + ig * intake / rms(intake) + 0.025 * spec.get("mech", 1.0) * mech / rms(mech)
    if load < 0.5:
        # overrun burble: sparse crackles riding on the exhaust (few per loop, higher revs)
        for _ in range(int(rng.integers(1, 3) + 5 * rev)):
            p = float(rng.uniform(0, n))
            amp = rng.uniform(0.6, 1.6)
            L = int(0.012 * SR)
            tt = np.arange(L) / SR
            cr = rng.standard_normal(L) * np.exp(-tt / 0.0025) * amp
            add_wrap(x, p, fftfilt(cr, chain(hp(900.0, 2), bp(1800, 0.8, 2.0)), SR, 0.0) * 2.2)
    y = engine_post(x, spec, load, rev)
    if load < 0.5:
        y = fftfilt(y, hp(75.0, 2))           # overrun: lighter body
    lo, hi = spec["centroid_on"] if load > 0.5 else spec["centroid_off"]
    return tilt_to_centroid(y, lo * (hi / lo) ** rev)


def centroid(x, sr=SR):
    X = np.abs(np.fft.rfft(x)) ** 2
    f = freqs(len(x), sr)
    return float((f * X).sum() / (X.sum() + 1e-20))


def tilt(slope_db_oct, pivot=500.0, lo=40.0, hi=9000.0):
    """Spectral tilt of slope dB/octave around pivot, flat outside [lo, hi] (zero phase)."""
    def r(f):
        oct_ = np.log2(np.clip(f, lo, hi) / pivot)
        return (10 ** (slope_db_oct * oct_ / 20.0)).astype(complex)
    return r


def tilt_to_centroid(x, target, sr=SR):
    """Bisect a spectral tilt so the layer's centroid lands on `target` Hz: keeps the
    brightness rising smoothly from layer to layer (crossfades don't jump in timbre)."""
    a, b = -6.0, 6.0
    for _ in range(18):
        m = 0.5 * (a + b)
        if centroid(fftfilt(x, tilt(m), sr), sr) < target:
            a = m
        else:
            b = m
    return fftfilt(x, tilt(0.5 * (a + b)), sr)


def engine_all(char, prefix):
    out = {}
    for i, rpm in enumerate(ENGINE_RPM):
        for load, tag, target in ((1.0, "on", -17.0), (0.0, "off", -21.0)):
            seed = 1000 * list(ENGINES).index(char) + 10 * i + (load > 0.5)
            y = engine_layer(char, rpm, load, seed)
            out["car/%s_%s_%d" % (prefix, tag, i)] = with_tail(set_loud(y, target))
    return out


def start_sound():
    """Starter crank (whine + compression rhythm) then catch: rpm flares and settles to idle."""
    rng = np.random.default_rng(77)
    spec = ENGINES["i4"]
    crank_t, catch_t, dur = 0.95, 0.95, 2.9
    n = int(dur * SR)
    t = tn(n)
    # Starter: geared motor whine (~ 9x crank speed) with a lumpy compression rhythm.
    crank_rpm = 230.0 + 40.0 * np.clip(t / 0.3, 0, 1)
    comp_rate = crank_rpm / 60.0 * 2.0                 # 4 cyl: 2 compressions per rev
    comp_ph = np.cumsum(comp_rate) / SR
    lump = 0.55 + 0.45 * np.cos(TAU * comp_ph) ** 2
    motor = osc(crank_rpm / 60.0 * 14.0 * (0.92 + 0.08 * lump), n, "saw") * 0.5 + osc(crank_rpm / 60.0 * 28.0, n, "square") * 0.15
    motor = butter(motor, "lowpass", 2200.0)
    rattle = butter(rng.standard_normal(n), "bandpass", (900.0, 3500.0)) * 0.35
    mask = np.clip((crank_t + 0.04 - t) / 0.04, 0, 1) * np.clip(t / 0.02, 0, 1)
    starter = (motor + rattle) * lump * mask
    # Compression thuds while cranking (low, through the exhaust).
    comp_times = []
    k = 1
    while True:
        idx = np.searchsorted(comp_ph, k)
        if idx >= n or t[idx] > crank_t:
            break
        comp_times.append(idx)
        k += 1
    thud = np.zeros(n)
    for c in comp_times:
        L = int(0.07 * SR)
        tt = np.arange(L) / SR
        add_at(thud, c, np.sin(TAU * 55 * tt) * np.exp(-tt / 0.025) * 0.6)
    # Catch: rpm curve.
    rpm_curve = lambda s: np.where(
        s < catch_t, 300.0,
        np.where(s < catch_t + 0.32, 300.0 + 2600.0 * ((s - catch_t) / 0.32) ** 0.7,
                 950.0 + 1950.0 * np.exp(-(s - catch_t - 0.32) / 0.35)))
    # firing times by integrating firing rate after catch
    times, rpms = [], []
    s = catch_t
    while s < dur:
        r = float(rpm_curve(np.array([s]))[0])
        times.append(s * SR)
        rpms.append(r)
        s += 60.0 / r / 2.0
    amps = [(1.4 if i < 3 else 1.0) * (spec["cyl_amp"][i % 4]) * (1 + rng.normal(0, 0.1)) for i in range(len(times))]
    pulses = firing_train(n, times, amps, lambda i: rpms[i], 0.8, rng, circular=False)
    exh = fftfilt(pulses, exhaust_response(spec, 0.8, 0.2), SR, 0.3)[:n]
    eng = engine_post(exh / rms(exh[int(catch_t * SR):]) * 0.6, spec, 0.7, 0.25)
    # disengage clank
    clank = np.zeros(n)
    L = int(0.08 * SR)
    tt = np.arange(L) / SR
    add_at(clank, int((catch_t + 0.03) * SR), (np.sin(TAU * 1450 * tt) + 0.6 * np.sin(TAU * 2630 * tt)) * np.exp(-tt / 0.012) * 0.3)
    x = 0.55 * starter / rms(starter[: int(crank_t * SR)]) * 0.25 + thud * 0.25 + eng + clank
    x = fade(x, SR, 0.01, 0.35)
    return set_rms(x, -17.0)


# ======================================================================== turbo / BOV / pops

def turbo_spool():
    rng = np.random.default_rng(5)
    L = 2.0
    n = int(L * SR)
    t = tn(n)
    f0 = qf(2900.0, L)
    ph_dev = 0.8 * lfo(n, 3.0, rng)                    # slow periodic phase wobble
    tone = np.sin(TAU * f0 * t + ph_dev) + 0.35 * np.sin(TAU * qf(f0 * 1.012, L) * t + 0.5 * ph_dev) \
        + 0.12 * np.sin(TAU * 2 * f0 * t + 2 * ph_dev) + 0.08 * np.sin(TAU * qf(f0 * 0.5, L) * t)
    hiss = fftfilt(rng.standard_normal(n), bp(f0, 9.0))
    whoosh = fftfilt(rng.standard_normal(n), bp(1500.0, 0.7))
    x = 0.5 * tone / rms(tone) + 0.35 * hiss / rms(hiss) + 0.22 * whoosh / rms(whoosh)
    x *= 1.0 + 0.08 * lfo(n, 6.0, rng)
    return with_tail(set_loud(x, -22.0))


def bov(variant):
    rng = np.random.default_rng(40 + variant)
    if variant == 2:   # flutter / chatter: "stu-tu-tu-tu"
        dur = 0.75
        n = int(dur * SR)
        t = tn(n)
        rate = 24.0 - 10.0 * (t / dur)
        ph = np.cumsum(rate) / SR
        chop = np.abs(np.sin(np.pi * ph)) ** 4
        body = fftfilt(rng.standard_normal(n), summ(bp(520.0, 2.2, 1.0), bp(1350.0, 2.5, 0.7), bp(3200.0, 2.0, 0.25)))
        hiss = fftfilt(rng.standard_normal(n), hp(3000.0, 2))
        e = env_ad(n, 0.004, 0.32)
        x = (body / rms(body) * chop * 1.0 + 0.25 * hiss / rms(hiss) * (0.4 + 0.6 * chop)) * e
        x = shaper(x * 0.4, 1.8)
        return fade(set_rms(x, -16.0), SR, 0.001, 0.08)
    dur = (0.55, 0.9)[variant]
    n = int(dur * SR)
    t = tn(n)
    nz = rng.standard_normal(n)
    hi = fftfilt(nz, chain(hp(4500.0, 2), lp(13000.0, 2)))
    mid = fftfilt(rng.standard_normal(n), bp(2300.0, 1.4))
    lo = fftfilt(rng.standard_normal(n), bp(800.0, 1.0))
    sharp = variant == 0
    e_hi = env_ad(n, 0.003, 0.09 if sharp else 0.20)
    e_mid = env_ad(n, 0.006, 0.16 if sharp else 0.30)
    e_lo = env_ad(n, 0.002, 0.03)
    x = hi / rms(hi) * e_hi + 0.6 * mid / rms(mid) * e_mid + 0.5 * lo / rms(lo) * e_lo
    if not sharp:      # a faint whistle sliding down as the pressure drops
        x += 0.18 * osc(3600.0 - 1400.0 * t / dur, n) * env_ad(n, 0.01, 0.25)
    return fade(set_rms(x, -15.0 if sharp else -17.0), SR, 0.0008, 0.06)


def pop(n_total, at, amp, size, rng):
    """One exhaust pop: low pressure thump + sharp crack + pipe ring."""
    L = int((0.06 + 0.12 * size) * SR)
    t = tn(L)
    f = 45.0 + 110.0 * np.exp(-t / 0.012)
    thump = np.sin(TAU * np.cumsum(f) / SR) * np.exp(-t / (0.02 + 0.04 * size))
    crack = rng.standard_normal(L) * np.exp(-t / (0.0018 + 0.002 * size))
    ring = fftfilt(rng.standard_normal(L) * np.exp(-t / 0.004), summ(bp(340.0, 5.0), bp(690.0, 5.0, 0.7), bp(1350, 4.0, 0.4)))
    k = 1.0 * thump + 0.9 * crack + 0.6 * ring / (np.max(np.abs(ring)) + 1e-9)
    buf = np.zeros(n_total)
    add_at(buf, int(at * SR), amp * k)
    return buf


def backfire(variant):
    rng = np.random.default_rng(60 + variant)
    plans = {
        0: [(0.0, 1.0, 1.0)],                                               # single bang
        1: [(0.0, 0.8, 0.7), (0.085, 1.0, 0.9)],                            # double pop
        2: [(0.0, 0.7, 0.5), (0.05, 0.5, 0.35), (0.09, 0.9, 0.6), (0.16, 0.45, 0.3), (0.21, 0.6, 0.4)],
        3: [(i * 0.028 + rng.uniform(0, 0.012), rng.uniform(0.25, 0.7), 0.2) for i in range(9)],  # crackle
    }[variant]
    dur = max(p[0] for p in plans) + 0.4
    n = int(dur * SR)
    x = np.zeros(n)
    for at, amp, size in plans:
        x += pop(n, at, amp, size, rng)
    x = shaper(x / np.max(np.abs(x)) * 1.0, 2.2)
    x = fftfilt(x, hp(40.0, 2))
    return fade(set_rms(x, (-14.0, -15.0, -16.0, -19.0)[variant]), SR, 0.0005, 0.05)


def shift_sound():
    rng = np.random.default_rng(90)
    dur = 0.35
    n = int(dur * SR)
    t = tn(n)
    thunk = np.sin(TAU * np.cumsum(95.0 - 40.0 * np.clip(t / 0.05, 0, 1)) / SR) * np.exp(-t / 0.035)
    click = np.zeros(n)
    L = int(0.05 * SR)
    tt = tn(L)
    metal = sum(a * np.sin(TAU * f * tt) for f, a in ((1180, 1.0), (2710, 0.6), (4150, 0.35))) * np.exp(-tt / 0.008)
    add_at(click, int(0.004 * SR), metal * 0.5)
    add_at(click, int(0.048 * SR), metal * 0.3)   # gate engages
    gr = fftfilt(rng.standard_normal(n) * np.exp(-t / 0.01), bp(2200.0, 1.0))
    p = pop(n, 0.07, 0.35, 0.25, rng)
    x = 1.0 * thunk + click + 0.25 * gr / np.max(np.abs(gr)) + p
    return fade(set_rms(x, -18.0), SR, 0.0005, 0.05)


# ======================================================================== nitrous / tyres / air

def nos_start():
    rng = np.random.default_rng(101)
    dur = 1.5
    n = int(dur * SR)
    t = tn(n)
    hi = fftfilt(rng.standard_normal(n), chain(hp(2500.0, 2), lp(14000.0, 2)))
    body = fftfilt(rng.standard_normal(n), bp(1100.0, 0.8))
    e = np.clip(t / 0.015, 0, 1) * (0.55 + 0.45 * np.exp(-t / 0.18)) * np.clip((dur - t) / 0.6, 0, 1) ** 1.5
    x = (hi / rms(hi) + 0.55 * body / rms(body) * np.exp(-t / 0.4)) * e
    clk = np.zeros(n)
    L = int(0.03 * SR)
    tt = tn(L)
    add_at(clk, 0, (np.sin(TAU * 1900 * tt) + 0.5 * np.sin(TAU * 3700 * tt)) * np.exp(-tt / 0.004))
    x = x + 1.5 * clk
    return fade(set_rms(x, -16.0), SR, 0.0005, 0.05)


def nos_loop():
    rng = np.random.default_rng(102)
    L = 3.0
    n = int(L * SR)
    rush = fftfilt(rng.standard_normal(n), summ(bp(900.0, 0.6), bp(2600.0, 0.9, 0.6)))
    hiss = fftfilt(rng.standard_normal(n), chain(hp(4000.0, 2), lp(12000.0, 2)))
    x = rush / rms(rush) + 0.6 * hiss / rms(hiss)
    x *= 1.0 + 0.12 * lfo(n, 1.5, rng) + 0.05 * lfo(n, 14.0, rng)
    return with_tail(set_rms(x, -19.0))


def skid_asphalt():
    """Loud tyre screech: several resonant tonal bands with stick-slip roughness and warble."""
    rng = np.random.default_rng(111)
    L = 3.0
    n = int(L * SR)
    t = tn(n)
    w = qf(5.3, L)
    x = np.zeros(n)
    for f, a, bw in ((960.0, 1.0, 22.0), (1430.0, 0.75, 30.0), (2140.0, 0.5, 40.0), (3080.0, 0.28, 55.0), (4370.0, 0.12, 70.0)):
        f = qf(f, L)
        # phase noise: periodic random walk-ish deviation (bandwidth ~ bw), circular
        pn = fftfilt(rng.standard_normal(n), lp(bw, 2))
        pn = pn / rms(pn) * (bw / 18.0)
        dev = f * 0.014 / w   # warble: ±1.4 %
        x += a * np.sin(TAU * f * t + dev * np.sin(TAU * w * t + rng.uniform(0, TAU)) + pn)
    am = 0.72 + 0.18 * lfo(n, 9.0, rng) + 0.10 * lfo(n, 35.0, rng)
    scrub = fftfilt(rng.standard_normal(n), chain(bp(1800.0, 0.7)))
    y = x * am + 0.35 * scrub / rms(scrub) * rms(x)
    y = shaper(y / np.max(np.abs(y)), 1.6)
    return with_tail(set_rms(y, -14.0))


def skid_soft():
    rng = np.random.default_rng(112)
    L = 2.5
    n = int(L * SR)
    t = tn(n)
    scrub = fftfilt(rng.standard_normal(n), chain(bp(1100.0, 0.6), lp(5000.0, 2)))
    grain = 0.6 + 0.4 * np.abs(lfo(n, 40.0, rng))
    f = qf(880.0, L)
    pn = fftfilt(rng.standard_normal(n), lp(60.0, 2))
    tone = np.sin(TAU * f * t + pn / rms(pn) * 3.0)
    x = scrub / rms(scrub) * grain + 0.22 * tone
    x *= 1.0 + 0.15 * lfo(n, 3.0, rng)
    return with_tail(set_rms(x, -20.0))


def road():
    """Tyres rolling on wet asphalt: water hiss + spatter + low rumble."""
    rng = np.random.default_rng(121)
    L = 3.0
    n = int(L * SR)
    hiss = fftfilt(rng.standard_normal(n), chain(hp(1400.0, 2), lp(9000.0, 2)))
    spat = np.zeros(n)
    for _ in range(int(L * 900)):
        p = rng.uniform(0, n)
        Lg = int(0.002 * SR)
        add_wrap(spat, p, rng.standard_normal(Lg) * np.exp(-np.arange(Lg) / (0.0005 * SR)) * rng.exponential(1.0))
    spat = fftfilt(spat, chain(hp(2000.0, 2), lp(10000.0, 2)))
    rumble = fftfilt(rng.standard_normal(n), chain(lp(240.0, 4), hp(35.0, 2)))
    x = hiss / rms(hiss) + 0.5 * spat / rms(spat) + 0.9 * rumble / rms(rumble)
    x *= 1.0 + 0.06 * lfo(n, 2.0, rng)
    return with_tail(set_rms(x, -20.0))


def wind():
    rng = np.random.default_rng(131)
    L = 4.0
    n = int(L * SR)
    a = fftfilt(rng.standard_normal(n), bp(380.0, 0.7))
    b = fftfilt(rng.standard_normal(n), bp(1250.0, 1.1))
    c = fftfilt(rng.standard_normal(n), chain(hp(3000.0, 2), lp(8000, 2)))
    m1 = 0.8 + 0.2 * lfo(n, 0.8, rng)
    m2 = 0.7 + 0.3 * lfo(n, 1.6, rng)
    x = a / rms(a) * m1 + 0.45 * b / rms(b) * m2 + 0.12 * c / rms(c)
    return with_tail(set_rms(x, -19.0))


def rain_tyres():
    rng = np.random.default_rng(141)
    L = 3.0
    n = int(L * SR)
    spray = fftfilt(rng.standard_normal(n), chain(hp(1800.0, 2), lp(11000.0, 2)))
    drops = np.zeros(n)
    for _ in range(int(L * 1400)):
        p = rng.uniform(0, n)
        Lg = int(0.004 * SR)
        f = rng.uniform(2500, 7000)
        tt = tn(Lg)
        add_wrap(drops, p, np.sin(TAU * f * tt) * np.exp(-tt / 0.0008) * rng.exponential(1.0))
    swish = 0.75 + 0.25 * lfo(n, 3.0, rng)
    low = fftfilt(rng.standard_normal(n), bp(500.0, 0.8))
    x = (spray / rms(spray) + 0.45 * drops / rms(drops)) * swish + 0.35 * low / rms(low)
    return with_tail(set_rms(x, -20.0))


# ======================================================================== impacts / scrape / horn

METAL_MODES = (410.0, 655.0, 1020.0, 1530.0, 2210.0, 2870.0, 3640.0, 4710.0)


def impact(variant):
    rng = np.random.default_rng(150 + variant)
    size = (1.0, 0.75, 1.25)[variant]
    dur = 1.3
    n = int(dur * SR)
    t = tn(n)
    f = 38.0 + 55.0 * np.exp(-t / 0.05) / size
    thud = np.sin(TAU * np.cumsum(f) / SR) * np.exp(-t / (0.10 * size))
    body = fftfilt(rng.standard_normal(n) * np.exp(-t / 0.03), lp(300.0, 2))
    crunch = np.zeros(n)
    k = int(40 * size)
    for i in range(k):
        at = abs(rng.normal(0, 0.06 * size)) + (0.0 if i < 4 else rng.uniform(0, 0.04))
        Lg = int(rng.uniform(0.004, 0.02) * SR)
        g = rng.standard_normal(Lg) * np.exp(-np.arange(Lg) / (Lg / 4)) * rng.uniform(0.3, 1.0) * np.exp(-at / 0.15)
        add_at(crunch, int(at * SR), g)
    modes = summ(*[bp(m * rng.uniform(0.94, 1.06) / size ** 0.3, rng.uniform(12, 30), rng.uniform(0.3, 1.0)) for m in METAL_MODES])
    crunch = fftfilt(crunch, summ(modes, chain(hp(1500.0, 2), flat(0.4))), SR, 0.0)
    ring = np.zeros(n)
    for m in METAL_MODES[2:6]:
        fr = m * rng.uniform(0.9, 1.1)
        ring += rng.uniform(0.2, 0.5) * np.sin(TAU * fr * t + rng.uniform(0, TAU)) * np.exp(-t / rng.uniform(0.12, 0.35))
    x = 1.0 * thud + 0.6 * body / (np.max(np.abs(body)) + 1e-9) + 0.9 * crunch / np.max(np.abs(crunch)) + 0.12 * ring
    if variant == 2:  # plus a shatter of plastic/glass fragments
        sh = np.zeros(n)
        for _ in range(60):
            at = 0.03 + rng.exponential(0.12)
            Lg = int(0.02 * SR)
            tt = tn(Lg)
            add_at(sh, int(at * SR), np.sin(TAU * rng.uniform(3500, 9000) * tt) * np.exp(-tt / 0.004) * rng.uniform(0.1, 0.5) * np.exp(-at / 0.3))
        x += 0.5 * sh
    x = shaper(x / np.max(np.abs(x)), 1.8)
    return fade(set_rms(x, -15.0), SR, 0.0005, 0.25)


def scrape():
    """Metal grinding along a wall: stick-slip excitation of panel modes + rasp + faint squeal."""
    rng = np.random.default_rng(161)
    L = 2.5
    n = int(L * SR)
    t = tn(n)
    exc = np.zeros(n)
    for _ in range(int(L * 140)):
        p = rng.uniform(0, n)
        Lg = int(0.006 * SR)
        add_wrap(exc, p, rng.standard_normal(Lg) * np.exp(-np.arange(Lg) / (0.0012 * SR)) * rng.exponential(1.0))
    modes = summ(*[bp(m * 1.13, rng.uniform(25, 45), rng.uniform(0.4, 1.0)) for m in METAL_MODES])
    grind = fftfilt(exc, modes)
    rasp = fftfilt(rng.standard_normal(n), chain(hp(2200.0, 2), lp(9000.0, 2)))
    rasp *= 0.6 + 0.4 * np.abs(lfo(n, 28.0, rng))
    sq = np.sin(TAU * qf(2480.0, L) * t + 2.0 * lfo(n, 7.0, rng))
    x = grind / rms(grind) + 0.7 * rasp / rms(rasp) + 0.12 * sq * (0.5 + 0.5 * lfo(n, 1.2, rng))
    x *= 1.0 + 0.2 * lfo(n, 4.0, rng)
    return with_tail(set_rms(x, -17.0))


def horn():
    """Dual-tone electric horn (G4 + B4), buzzy diaphragm, loopable while held."""
    L = 1.0
    n = int(L * SR)
    t = tn(n)
    x = np.zeros(n)
    for f, amp in ((392.0, 1.0), (494.0, 0.85)):
        for h in range(1, 20):
            fh = f * h
            if fh > 10000:
                break
            a = amp / h ** 0.7 * (1.0 + 1.6 * np.exp(-((fh - 2600.0) / 1000.0) ** 2)) * (1.0 if h % 2 else 0.65)
            x += a * np.sin(TAU * fh * t + h * 0.003 * np.sin(TAU * 6.0 * t))
    x = shaper(x / np.max(np.abs(x)), 1.6)
    return with_tail(set_rms(x, -16.0))


# ======================================================================== UI

def ui_move():
    n = int(0.05 * SR)
    t = tn(n)
    x = osc(2600.0, n, "square", pw=0.3) * np.exp(-t / 0.008) * 0.5 + osc(5200.0, n) * np.exp(-t / 0.004) * 0.4
    x = butter(x, "highpass", 600.0)
    return fade(set_rms(x, -22.0), SR, 0.0003, 0.01)


def ui_select():
    n = int(0.24 * SR)
    t = tn(n)
    f = np.where(t < 0.05, 740.0, 1110.0)
    x = osc(f, n, "saw") * 0.5 + osc(f * 2.0, n, "square", pw=0.25) * 0.25
    x = butter(x, "lowpass", 4200.0) * env_ad(n, 0.002, 0.09)
    kick = np.sin(TAU * np.cumsum(160.0 * np.exp(-t / 0.02) + 60.0) / SR) * np.exp(-t / 0.05)
    x = x + 0.6 * kick
    return fade(set_rms(x, -17.0), SR, 0.0005, 0.03)


def ui_back():
    n = int(0.2 * SR)
    t = tn(n)
    f = np.where(t < 0.05, 880.0, 587.0)
    x = osc(f, n, "tri") + 0.3 * osc(f, n, "square", pw=0.4)
    x = butter(x, "lowpass", 3000.0) * env_ad(n, 0.002, 0.07)
    return fade(set_rms(x, -20.0), SR, 0.0005, 0.03)


def ui_buy():
    """Synthetic 'ka-ching': drawer thunk + bell-like inharmonic ring + coin shimmer."""
    rng = np.random.default_rng(171)
    n = int(1.0 * SR)
    t = tn(n)
    thunk = np.sin(TAU * np.cumsum(140 * np.exp(-t / 0.02) + 70) / SR) * np.exp(-t / 0.04)
    clk = butter(rng.standard_normal(n) * np.exp(-t / 0.004), "bandpass", (1500.0, 6000.0))
    bell = np.zeros(n)
    on = int(0.07 * SR)
    tb = tn(n - on)
    for r, a, d in ((1.0, 1.0, 0.35), (2.76, 0.5, 0.18), (5.40, 0.25, 0.09), (1.5, 0.35, 0.25), (8.9, 0.1, 0.05)):
        bell[on:] += a * np.sin(TAU * 1975.0 * r * tb) * np.exp(-tb / d)
    bell[on:] += 0.7 * np.sin(TAU * 2637.0 * tb) * np.exp(-tb / 0.3)
    shim = np.zeros(n)
    for i in range(10):
        at = 0.08 + i * 0.022 + rng.uniform(0, 0.01)
        Lg = int(0.05 * SR)
        tt = tn(Lg)
        add_at(shim, int(at * SR), np.sin(TAU * rng.uniform(4000, 8000) * tt) * np.exp(-tt / 0.01) * (0.4 - 0.03 * i))
    x = 0.6 * thunk + 0.3 * clk / np.max(np.abs(clk)) + 0.5 * bell / np.max(np.abs(bell)) + 0.5 * shim
    return fade(set_rms(x, -18.0), SR, 0.0005, 0.1)


def ui_error():
    n = int(0.32 * SR)
    t = tn(n)
    gate = ((t < 0.11) | ((t > 0.15) & (t < 0.27))).astype(float)
    gate = butter(gate, "lowpass", 300.0)
    x = osc(196.0, n, "square", pw=0.45) + 0.6 * osc(207.6, n, "saw")
    x = butter(x, "lowpass", 2200.0) * gate
    return fade(set_rms(x, -20.0), SR, 0.001, 0.02)


def ui_count(go):
    dur = 0.9 if go else 0.3
    n = int(dur * SR)
    t = tn(n)
    if go:
        x = sum(a * osc(f, n, "square", pw=0.5) for f, a in ((1046.5, 1.0), (1318.5, 0.6), (1568.0, 0.5)))
        x = butter(x, "lowpass", 5000.0) * env_ad(n, 0.003, 0.45)
        x += 0.5 * osc(523.25, n, "saw") * env_ad(n, 0.003, 0.3)
    else:
        x = osc(784.0, n, "square", pw=0.5) * 0.7 + osc(1568.0, n) * 0.3
        x = butter(x, "lowpass", 4000.0) * env_ad(n, 0.002, 0.12)
    return fade(set_rms(x, -16.0 if go else -18.0), SR, 0.0005, 0.04)


def ui_lap():
    n = int(0.6 * SR)
    x = np.zeros(n)
    for i, m in enumerate((72, 76, 79, 84)):
        on = int(i * 0.06 * SR)
        L = n - on
        tt = tn(L)
        f = midi_hz(m)
        v = (osc(f, L, "square", pw=0.3) * 0.5 + osc(f * 2, L) * 0.3) * env_ad(L, 0.002, 0.18 if i == 3 else 0.07)
        x[on:] += v
    x = butter(x, "lowpass", 6000.0)
    return fade(set_rms(x, -18.0), SR, 0.0005, 0.05)


def ui_finish():
    """Race finish stinger: rising synth arpeggio into a wide detuned chord, sub hit, shimmer."""
    rng = np.random.default_rng(181)
    dur = 3.2
    n = int(dur * SR)
    t = tn(n)
    x = np.zeros(n)
    arp = (65, 68, 72, 75, 77, 80, 84)   # F minor-ish climbing, lands on a bright Ab major colour
    for i, m in enumerate(arp):
        on = int(i * 0.07 * SR)
        L = int(0.25 * SR)
        v = osc(midi_hz(m), L, "square", pw=0.35) * env_ad(L, 0.002, 0.07)
        add_at(x, on, 0.35 * butter(v, "lowpass", 5000.0))
    on = int(0.5 * SR)
    L = n - on
    tt = tn(L)
    chord = np.zeros(L)
    for m in (56, 63, 68, 72, 75, 80):     # Ab major add9-ish wide voicing
        for d in (-0.12, 0.0, 0.11):
            chord += osc(midi_hz(m) * 2 ** (d / 12), L, "saw", phase0=rng.uniform())
    chord = butter(chord, "lowpass", 3200.0)
    chord *= env_ad(L, 0.01, 1.1) * (1.0 - np.clip((tt - (dur - 0.5 - 0.6)) / 0.6, 0, 1))
    x[on:] += 0.12 * chord
    sub = np.sin(TAU * np.cumsum(55 + 80 * np.exp(-tt / 0.04)) / SR) * np.exp(-tt / 0.35)
    x[on:] += 0.7 * sub
    sh = butter(rng.standard_normal(L), "highpass", 6000.0) * env_ad(L, 0.005, 0.5)
    x[on:] += 0.08 * sh
    # simple echo for space
    y = x.copy()
    for k, g in ((0.21, 0.35), (0.42, 0.18), (0.63, 0.08)):
        d = int(k * SR)
        y[d:] += g * x[:-d]
    return fade(set_rms(y, -17.0), SR, 0.0005, 0.3)


def whoosh(dur, lo, hi, seed, level, tonal=False):
    rng = np.random.default_rng(seed)
    n = int(dur * SR)
    t = tn(n)
    u = t / dur
    # band-pass sweep by overlap-adding short filtered frames
    nz = rng.standard_normal(n)
    hop = int(0.01 * SR)
    win = np.hanning(2 * hop)
    y = np.zeros(n + 2 * hop)
    for s in range(0, n, hop):
        seg = nz[s:s + 2 * hop]
        if len(seg) < 2 * hop:
            seg = np.pad(seg, (0, 2 * hop - len(seg)))
        c = s / n
        fc = lo * (hi / lo) ** np.sin(np.pi * min(c, 1.0))
        sos = signal.butter(2, (fc / 1.6, min(fc * 1.6, SR / 2 - 100)), "bandpass", fs=SR, output="sos")
        y[s:s + 2 * hop] += signal.sosfilt(sos, seg) * win
    y = y[:n]
    e = np.sin(np.pi * np.clip(u, 0, 1)) ** 2 * (1 - 0.3 * u)
    x = y * e
    if tonal:
        f = 300.0 * (1.0 + 1.2 * np.sin(np.pi * u))
        x += 0.15 * rms(x) / 0.7 * osc(f, n, "sine") * e
    return fade(set_rms(x, level), SR, 0.002, 0.03)


# ======================================================================== ambience

def city_night():
    """Distant city at night: low hum, far traffic swells, a far bike, highway hiss. 20 s loop."""
    rng = np.random.default_rng(191)
    L = 20.0
    n = int(L * SR)
    t = tn(n)
    hum = fftfilt(rng.standard_normal(n), chain(lp(160.0, 4), hp(25.0, 2)))
    hum = hum / rms(hum) * (1.0 + 0.15 * lfo(n, 0.1, rng))
    tone = sum(a * np.sin(TAU * qf(f, L) * t + rng.uniform(0, TAU)) for f, a in ((50.0, 0.2), (100.0, 0.12), (150.0, 0.05)))
    hiss = fftfilt(rng.standard_normal(n), chain(bp(900.0, 0.5), lp(3000.0, 2)))
    hiss = hiss / rms(hiss) * (0.7 + 0.3 * lfo(n, 0.15, rng))
    traffic = np.zeros(n)
    for i in range(9):
        cen = (i + rng.uniform(0.1, 0.9)) * L / 9.0
        width = rng.uniform(1.2, 3.0)
        span = int(width * 3 * SR)
        tt = (np.arange(span) - span / 2) / SR
        e = np.exp(-(tt / width) ** 2)
        car = butter(rng.standard_normal(span), "bandpass", (rng.uniform(150, 300), rng.uniform(900, 1800))) * e
        # a hint of engine tone, Doppler-ish glide
        f0 = rng.uniform(70, 130)
        car += 0.3 * osc(f0 * (1.0 - 0.04 * np.tanh(tt / width)), span, "saw") * e * 0.3
        add_wrap(traffic, (cen - width * 1.5) * SR, car * rng.uniform(0.5, 1.0))
    traffic = fftfilt(traffic, lp(2000.0, 2))
    # far sport bike pulling away (rising rpm, faint), once
    span = int(4.0 * SR)
    tt = tn(span)
    rpmf = 90 + 160 * np.clip(tt / 1.3, 0, 1) - 60 * (tt > 1.35) * np.clip((tt - 1.35) / 0.2, 0, 1) + 70 * np.clip((tt - 1.6) / 1.5, 0, 1)
    bike = butter(osc(rpmf, span, "saw"), "lowpass", 900.0) * np.sin(np.pi * tt / 4.0) ** 3
    add_wrap(traffic, 11.0 * SR, 0.25 * bike / rms(bike) * rms(traffic))
    x = 0.8 * hum + 0.08 * tone / rms(tone) * 0.5 + 0.35 * hiss + traffic / rms(traffic) * 0.6
    x = fftfilt(x, hp(25.0, 2))
    return with_tail(set_rms(x, -26.0))


def rain_bed():
    rng = np.random.default_rng(201)
    L = 10.0
    n = int(L * SR)
    bed = fftfilt(rng.standard_normal(n), chain(hp(500.0, 2), lp(9000.0, 2), summ(flat(0.6), bp(3000.0, 0.6, 0.6))))
    drops = np.zeros(n)
    for _ in range(int(L * 2500)):
        p = rng.uniform(0, n)
        Lg = int(0.006 * SR)
        tt = tn(Lg)
        f = rng.uniform(1500, 8000)
        add_wrap(drops, p, np.sin(TAU * f * tt) * np.exp(-tt / rng.uniform(0.0005, 0.002)) * rng.exponential(1.0))
    big = np.zeros(n)
    for _ in range(int(L * 60)):
        p = rng.uniform(0, n)
        Lg = int(0.03 * SR)
        tt = tn(Lg)
        f = rng.uniform(600, 2000)
        add_wrap(big, p, np.sin(TAU * f * tt * (1 + 2 * tt)) * np.exp(-tt / 0.006) * rng.uniform(0.3, 1.0))
    low = fftfilt(rng.standard_normal(n), bp(250.0, 0.7))
    x = bed / rms(bed) + 0.5 * drops / rms(drops) + 0.25 * big / rms(big) + 0.3 * low / rms(low)
    x *= 1.0 + 0.08 * lfo(n, 0.3, rng)
    return with_tail(set_rms(x, -22.0))


def garage():
    rng = np.random.default_rng(211)
    L = 10.0
    n = int(L * SR)
    t = tn(n)
    room = fftfilt(rng.standard_normal(n), chain(lp(700.0, 2), hp(40.0, 2)))
    mains = sum(a * np.sin(TAU * qf(f, L) * t + rng.uniform(0, TAU)) for f, a in ((50.0, 1.0), (100.0, 0.7), (150.0, 0.3), (200.0, 0.2), (300.0, 0.08)))
    buzz = osc(qf(100.0, L), n, "saw") * 0.5
    buzz = fftfilt(buzz, chain(hp(1500.0, 2), lp(6000.0, 2)))
    buzz *= 0.8 + 0.2 * lfo(n, 0.5, rng)
    fridge = fftfilt(rng.standard_normal(n), bp(180.0, 4.0))
    x = room / rms(room) + 0.35 * mains / rms(mains) + 0.08 * buzz / rms(buzz) + 0.15 * fridge / rms(fridge)
    return with_tail(set_rms(x, -32.0))


# ======================================================================== music
# "Garage loop": original composition for Neon Run. 95 BPM, F minor, 32 bars (~80.8 s).
# Progression (2 bars each): Fm9 | Dbmaj9 | Bbm9 | Csus4 -> C7(b9). Sections of 8 bars:
#   A groove (drums, bass, pads)  B + FM-bell melody  C + plucked arp, busier hats
#   D breakdown (half-time kick, held bass, pads + arp) and a snare/noise build back into A.
# Rendered circularly: every tail (pads, echoes, reverb) wraps into the start => seamless.

BPM = 95.0
BARS = 32


def _pan(x, p):
    """p in [-1, 1] -> stereo (n, 2), equal power."""
    a = (p + 1) * np.pi / 4
    return np.stack([x * np.cos(a), x * np.sin(a)], axis=1)


def music_garage():
    sr = SR_MUSIC
    rng = np.random.default_rng(2024)
    step = sr * 60.0 / BPM / 4.0               # 16th note in samples (float)
    n = int(round(BARS * 16 * step))
    mix = {k: np.zeros((n, 2)) for k in ("drums", "bass", "pads", "bell", "arp", "fx")}

    def pos(bar, s16, swing=True):
        p = (bar * 16 + s16) * step
        if swing and s16 % 2 == 1:
            p += 0.11 * step
        return p

    # ---------------------------------------------------------------- drum voices
    def kick():
        L = int(0.45 * sr)
        t = tn(L, sr)
        f = 47.0 + 120.0 * np.exp(-t / 0.03)
        b = np.sin(TAU * np.cumsum(f) / sr) * np.exp(-t / 0.22)
        c = rng.standard_normal(L) * np.exp(-t / 0.0015) * 0.3
        return np.tanh(1.8 * (b + c))

    def snare(g=1.0):
        L = int(0.3 * sr)
        t = tn(L, sr)
        nz = butter(rng.standard_normal(L), "bandpass", (1200.0, 9000.0), sr) * np.exp(-t / 0.11)
        tone = (np.sin(TAU * 188 * t) + 0.5 * np.sin(TAU * 336 * t)) * np.exp(-t / 0.05)
        return g * (0.9 * nz / np.max(np.abs(nz)) + 0.6 * tone)

    hat_f = np.array([317.0, 452.0, 571.0, 683.0, 822.0, 1040.0]) * 1.9

    def hat(open_=False, g=1.0):
        L = int((0.35 if open_ else 0.07) * sr)
        t = tn(L, sr)
        m = sum(osc(f, L, "square", sr) for f in hat_f) + 0.6 * rng.standard_normal(L)
        m = butter(m, "highpass", 7000.0, sr)
        return g * m / np.max(np.abs(m)) * np.exp(-t / (0.12 if open_ else 0.018))

    def rim():
        L = int(0.08 * sr)
        t = tn(L, sr)
        return (np.sin(TAU * 1700 * t) + 0.6 * np.sin(TAU * 820 * t)) * np.exp(-t / 0.012) * 0.6

    def shaker(g=1.0):
        L = int(0.09 * sr)
        t = tn(L, sr)
        s = butter(rng.standard_normal(L), "bandpass", (5000.0, 12000.0), sr)
        return g * s / np.max(np.abs(s)) * np.sin(np.pi * np.clip(t / 0.09, 0, 1)) ** 2

    K = [kick() for _ in range(2)]

    # two-bar break (steps 0..31): (step, kind, gain)
    groove = [(0, "k", 1.0), (6, "k", 0.8), (10, "k", 0.95), (4, "s", 1.0), (12, "s", 1.0), (7, "g", 0.28), (15, "g", 0.22),
              (16, "k", 1.0), (19, "k", 0.7), (24, "k", 0.85), (27, "k", 0.75), (20, "s", 1.0), (28, "s", 1.0),
              (30, "g", 0.3), (31, "g", 0.2), (22, "r", 0.5), (9, "r", 0.35)]
    for bar in range(0, BARS, 2):
        sec = bar // 8
        for s, kind, g in groove:
            b, st = bar + s // 16, s % 16
            if sec == 3:   # breakdown: half-time kick, snare on 3 only, no ghosts
                if kind == "k" and s not in (0, 16, 24):
                    continue
                if kind == "s" and s not in (12, 28):
                    continue
                if kind in ("g", "r"):
                    continue
            v = {"k": lambda: K[s % 2] * 0.9, "s": lambda: snare(1.0), "g": lambda: snare(1.0), "r": rim}[kind]() * g
            p = _pan(v, {"k": 0.0, "s": 0.05, "g": -0.1, "r": 0.35}[kind])
            add_wrap(mix["drums"][:, 0], pos(b, st), p[:, 0])
            add_wrap(mix["drums"][:, 1], pos(b, st), p[:, 1])
        for s in range(32):
            b, st = bar + s // 16, s % 16
            if sec == 3:
                v = shaker(0.25 if s % 2 else 0.4)
                pn = 0.4
            elif sec == 2:
                if s % 16 == 14:
                    v, pn = hat(True, 0.45), -0.3
                else:
                    v, pn = hat(False, (0.55 if s % 4 == 2 else 0.3) * rng.uniform(0.8, 1.1)), -0.3
            else:
                if s % 2:
                    if rng.random() < 0.35:
                        v, pn = hat(False, 0.18), -0.3
                    else:
                        continue
                else:
                    v, pn = hat(s == 30 and sec == 1, 0.5 if s % 4 == 2 else 0.32), -0.3
            p = _pan(v, pn)
            add_wrap(mix["drums"][:, 0], pos(b, st), p[:, 0])
            add_wrap(mix["drums"][:, 1], pos(b, st), p[:, 1])
    # build in the last bar: snare roll + noise riser into bar 0
    for i in range(16):
        g = 0.15 + 0.6 * (i / 15) ** 2
        v = _pan(snare(g), 0.05)
        for c in range(2):
            add_wrap(mix["drums"][:, c], pos(31, i, False), v[:, c])
    rl = int(16 * step)
    tt = tn(rl, sr)
    riser = butter(rng.standard_normal(rl), "highpass", 1500.0, sr) * (tt / tt[-1]) ** 2.5
    riser *= 0.5 + 0.5 * np.sin(TAU * (2 + 10 * tt / tt[-1]) * tt)
    for c, ph in ((0, 0), (1, 1)):
        add_wrap(mix["fx"][:, c], pos(31, 0, False), riser * 0.35)

    # ---------------------------------------------------------------- harmony
    # (bass root midi, pad voicing midi) per 2-bar chord; chord 4 changes on its 2nd bar
    chords = [
        (41, (56, 60, 63, 67), None),                  # Fm9: Ab C Eb G over F
        (37, (53, 56, 60, 63), None),                  # Dbmaj9: F Ab C Eb over Db
        (34, (56, 60, 61, 65), None),                  # Bbm9: Ab C Db F over Bb
        (36, (58, 60, 65, 67), (58, 60, 64, 67)),      # Csus4 -> C7: Bb C F G / Bb C E G
    ]

    def pad_note(m, L):
        out = np.zeros((L, 2))
        t = tn(L, sr)
        for side, dets in ((0, (-0.11, 0.04)), (1, (-0.04, 0.12))):
            v = sum(osc(midi_hz(m + d), L, "saw", sr, phase0=rng.uniform()) for d in dets)
            out[:, side] = v
        e = np.clip(t / 0.7, 0, 1) * np.clip((t[-1] - t) / 0.9, 0, 1)
        lfo_ = 0.85 + 0.15 * np.sin(TAU * 0.21 * t + rng.uniform(0, TAU))
        for c in range(2):
            dark = butter(out[:, c], "lowpass", 900.0, sr)
            brig = butter(out[:, c], "lowpass", 2200.0, sr)
            out[:, c] = (dark * lfo_ + brig * (1 - lfo_) * 0.6) * e
        return out

    def bass_note(m, L, accent=1.0):
        t = tn(L, sr)
        f = midi_hz(m)
        v = osc(f, L, "saw", sr) * 0.7 + osc(f, L, "square", sr, pw=0.3) * 0.3
        dark = butter(v, "lowpass", 220.0, sr)
        brig = butter(v, "lowpass", 1300.0, sr)
        fe = np.exp(-t / 0.09) * accent
        e = np.clip(t / 0.004, 0, 1) * np.clip((t[-1] - t) / 0.03, 0, 1)
        sub = np.sin(TAU * f * t) * 0.8
        return np.tanh(1.4 * (dark * (1 - fe) + brig * fe + sub)) * e

    # bass rhythm over a 2-bar chord: (step, semitone offset, length in steps, accent)
    bass_a = [(0, 0, 3, 1.0), (3, 0, 2, 0.5), (6, 12, 2, 0.8), (10, 0, 3, 0.7), (14, 7, 2, 0.6),
              (16, 0, 3, 1.0), (19, 0, 1, 0.4), (22, 10, 2, 0.8), (24, 12, 3, 0.7), (27, 7, 2, 0.5), (30, 3, 2, 0.6)]
    bass_turn = [(0, 0, 3, 1.0), (3, 0, 2, 0.5), (6, 12, 2, 0.8), (10, 0, 3, 0.7), (14, 7, 2, 0.6),
                 (16, 0, 3, 1.0), (19, 0, 1, 0.4), (22, 10, 2, 0.8), (24, 12, 2, 0.7), (27, 4, 2, 0.8), (30, 7, 2, 0.9)]
    bass_held = [(0, 0, 14, 0.6), (14, 7, 2, 0.4), (16, 0, 12, 0.5), (28, 12, 4, 0.4)]

    # melody (bell) per chord, section B: (step, midi, length steps) – original line
    melody = [
        [(0, 72, 6), (6, 75, 4), (10, 79, 10), (22, 77, 4), (26, 75, 6)],
        [(0, 72, 6), (6, 68, 4), (10, 72, 6), (16, 75, 8), (24, 77, 2), (26, 75, 6)],
        [(0, 73, 6), (6, 72, 4), (10, 68, 6), (16, 65, 6), (22, 68, 4), (26, 72, 6)],
        [(0, 72, 10), (10, 70, 4), (14, 67, 2), (16, 76, 8), (24, 79, 4), (28, 76, 4)],
    ]
    arp_gate = [1, 0, 1, 1, 0, 1, 1, 0, 1, 0, 1, 1, 0, 1, 0, 1]
    arp_seq = [0, 2, 1, 3, 2, 0, 3, 1, 2, 3, 0, 2, 1, 3, 2, 0]

    def bell(m, L):
        t = tn(L, sr)
        f = midi_hz(m)
        idx = 2.2 * np.exp(-t / 0.25) + 0.3
        v = np.sin(TAU * f * t + idx * np.sin(TAU * 2.0 * f * t)) * np.exp(-t / 0.9)
        v += 0.25 * np.sin(TAU * 3.01 * f * t) * np.exp(-t / 0.2)
        return v * np.clip(t / 0.003, 0, 1) * np.clip((t[-1] - t) / 0.05, 0, 1)

    def pluck(m, L):
        t = tn(L, sr)
        f = midi_hz(m)
        v = osc(f, L, "square", sr, pw=0.32)
        fe = np.exp(-t / 0.05)
        v = butter(v, "lowpass", 700.0, sr) * (1 - fe) + butter(v, "lowpass", 4000.0, sr) * fe
        return v * np.exp(-t / 0.12) * np.clip(t / 0.002, 0, 1)

    for bar in range(0, BARS, 2):
        ci = (bar // 2) % 4
        sec = bar // 8
        root, v1, v2 = chords[ci]
        # pads: whole 2 bars (or 1+1 for the sus->dom change), overlapping release wraps
        segs = [(0, 32, v1)] if v2 is None else [(0, 16, v1), (16, 16, v2)]
        for s0, ln, voicing in segs:
            L = int((ln + 6) * step)
            for m in voicing:
                pn = pad_note(m, L) * (0.8 if sec != 3 else 1.0)
                for c in range(2):
                    add_wrap(mix["pads"][:, c], pos(bar, s0, False), pn[:, c])
        # bass
        if sec == 3:
            pat = bass_held
        elif ci == 3:
            pat = bass_turn
        else:
            pat = bass_a
        for s, off, ln, acc in pat:
            m = root + off
            if ci == 3 and s >= 16 and off == 4:
                m = root + 4             # E natural (C7) leading back to F
            v = bass_note(m, int(ln * step * 0.92), acc)
            for c in range(2):
                add_wrap(mix["bass"][:, c], pos(bar + s // 16, s % 16), v)
        # bell melody (B), echoed softly in D's second half
        if sec == 1 or (sec == 3 and bar >= 28):
            for s, m, ln in melody[ci]:
                v = _pan(bell(m, int((ln + 8) * step)) * (1.0 if sec == 1 else 0.6), 0.25)
                for c in range(2):
                    add_wrap(mix["bell"][:, c], pos(bar + s // 16, s % 16), v[:, c])
        # arp (C, and D)
        if sec in (2, 3):
            for s in range(32):
                if not arp_gate[s % 16]:
                    continue
                voic = v1 if (v2 is None or s < 16) else v2
                tl = sorted(voic)
                m = tl[arp_seq[s % 16] % 4] + 12
                v = _pan(pluck(m, int(3 * step)) * (0.9 if s % 4 == 0 else 0.6), -0.35 + 0.7 * ((s // 3) % 2))
                for c in range(2):
                    add_wrap(mix["arp"][:, c], pos(bar + s // 16, s % 16), v[:, c])

    # ---------------------------------------------------------------- effects (all circular)
    def circ_delay(x, d_samples, fb, n_taps=6, pingpong=True):
        y = x.copy()
        for k in range(1, n_taps + 1):
            g = fb ** k
            sh = np.roll(x, int(round(k * d_samples)), axis=0)
            if pingpong and k % 2 == 1:
                sh = sh[:, ::-1]
            y += g * sh
        return y

    def circ_reverb(x, decay=2.2, wet=0.25):
        Lr = int(decay * 1.5 * sr)
        t = tn(Lr, sr)
        out = np.zeros_like(x)
        for c in range(2):
            ir = rng.standard_normal(Lr) * np.exp(-t / (decay / 6.9))
            ir = butter(ir, "lowpass", 5000.0, sr)
            ir[: int(0.012 * sr)] = 0.0
            ir /= np.sqrt(np.sum(ir ** 2))
            h = np.zeros(n)
            h[:Lr] = ir
            out[:, c] = np.fft.irfft(np.fft.rfft(x[:, c]) * np.fft.rfft(h), n)
        return x + wet * out

    mix["arp"] = circ_delay(mix["arp"], 3 * step, 0.42)
    mix["bell"] = circ_delay(mix["bell"], 6 * step, 0.3)
    lvl = {"drums": 0.9, "bass": 0.75, "pads": 0.30, "bell": 0.32, "arp": 0.26, "fx": 0.25}
    for k in mix:
        mix[k] = mix[k] / (np.max(np.abs(mix[k])) + 1e-9) * lvl[k]
    bus = sum(mix.values())
    send = mix["pads"] + mix["bell"] + mix["arp"] + 0.4 * mix["drums"] + 0.6 * mix["fx"]
    bus = bus + circ_reverb(send, 2.6, 0.35) - send
    # master: gentle glue + soft clip + level
    bus = bus / np.max(np.abs(bus)) * 0.9
    bus = np.tanh(1.3 * bus) / np.tanh(1.3)
    bus = bus / rms(bus) * 10 ** (-16.0 / 20)
    pk = np.max(np.abs(bus))
    if pk > 0.95:
        bus *= 0.95 / pk
    return bus


def write_ogg(rel, x, sr):
    """Stereo OGG Vorbis via soundfile (libsndfile), else ffmpeg's native vorbis, else WAV."""
    path = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    try:
        import soundfile as sf
        sf.write(path, x, sr, format="OGG", subtype="VORBIS", compression_level=0.35)
        print("  %-28s %6.2f s  %5d KB (ogg/soundfile)" % (rel, len(x) / sr, os.path.getsize(path) // 1024))
        return
    except Exception as e:  # noqa: BLE001
        print("  soundfile OGG unavailable (%s), trying ffmpeg" % e)
    if shutil.which("ffmpeg"):
        pcm = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
        subprocess.run(["ffmpeg", "-y", "-v", "error", "-f", "s16le", "-ar", str(sr), "-ac", "2", "-i", "-",
                        "-c:a", "vorbis", "-strict", "experimental", "-b:a", "192k", path], input=pcm, check=True)
        print("  %-28s %6.2f s  %5d KB (ogg/ffmpeg)" % (rel, len(x) / sr, os.path.getsize(path) // 1024))
        return
    write_wav(rel[:-4] + ".wav", x, sr)


# ======================================================================== build table

def builders():
    b = {}
    b["car/eng_"] = lambda: engine_all("i4", "eng")
    b["car/eng6_"] = lambda: engine_all("i6", "eng6")
    b["car/engr_"] = lambda: engine_all("rotary", "engr")
    b["car/eng8_"] = lambda: engine_all("v8", "eng8")
    b["car/engb_"] = lambda: engine_all("flat4", "engb")
    b["car/eng12_"] = lambda: engine_all("v12", "eng12")
    b["car/engd_"] = lambda: engine_all("deep", "engd")
    one = {
        "car/turbo_spool": turbo_spool,
        "car/bov_0": lambda: bov(0), "car/bov_1": lambda: bov(1), "car/bov_2": lambda: bov(2),
        "car/backfire_0": lambda: backfire(0), "car/backfire_1": lambda: backfire(1),
        "car/backfire_2": lambda: backfire(2), "car/backfire_3": lambda: backfire(3),
        "car/shift": shift_sound, "car/nos_start": nos_start, "car/nos_loop": nos_loop,
        "car/skid_asphalt": skid_asphalt, "car/skid_soft": skid_soft, "car/road": road, "car/wind": wind,
        "car/rain_tyres": rain_tyres,
        "car/impact_0": lambda: impact(0), "car/impact_1": lambda: impact(1), "car/impact_2": lambda: impact(2),
        "car/scrape": scrape, "car/start": start_sound, "car/horn": horn,
        "ui/move": ui_move, "ui/select": ui_select, "ui/back": ui_back, "ui/buy": ui_buy, "ui/error": ui_error,
        "ui/count_beep": lambda: ui_count(False), "ui/count_go": lambda: ui_count(True), "ui/lap": ui_lap,
        "ui/finish": ui_finish,
        "ui/whoosh": lambda: whoosh(0.38, 500.0, 4500.0, 221, -20.0),
        "ui/camera_swoosh": lambda: whoosh(0.85, 250.0, 2600.0, 222, -19.0, tonal=True),
        "amb/city_night": city_night, "amb/rain": rain_bed, "amb/garage": garage,
    }
    for k, f in one.items():
        b[k] = (lambda f=f, k=k: {k: f()})
    b["music/garage_loop"] = lambda: {"music/garage_loop": music_garage()}
    return b


LOOPS = {"turbo_spool", "nos_loop", "skid_asphalt", "skid_soft", "road", "wind", "rain_tyres", "scrape", "horn",
         "city_night", "rain", "garage"}


def is_loop(name):
    base = name.split("/")[-1]
    return base in LOOPS or base.startswith("eng")


def check():
    """Duration / peak / RMS / seam report for every WAV (loops: last loop sample vs first,
    compared with the typical sample-to-sample step; tail must equal the head)."""
    rows = []
    for grp in sorted(os.listdir(OUT)):
        d = os.path.join(OUT, grp)
        if not os.path.isdir(d):
            continue
        for fn in sorted(os.listdir(d)):
            if not fn.endswith(".wav"):
                continue
            with open(os.path.join(d, fn), "rb") as f:
                raw = f.read()
            x = np.frombuffer(raw[44:], dtype="<i2").astype(np.float64) / 32767.0
            sr = int.from_bytes(raw[24:28], "little")
            name = grp + "/" + fn[:-4]
            line = "%-24s %6.2f s  pk %5.1f dB  rms %6.1f dB  loud %6.1f" % (
                name, len(x) / sr, 20 * np.log10(np.max(np.abs(x)) + 1e-9), 20 * np.log10(rms(x)), loud(x, sr))
            if is_loop(name):
                nt = int(TAIL * sr)
                L = len(x) - nt
                tail_ok = np.array_equal(x[L:], x[:nt])
                step = np.abs(np.diff(x[:L]))
                seam = abs(x[0] - x[L - 1])
                rank = 100.0 * np.mean(step < seam)     # seam step's percentile among all steps
                # 2nd difference across the seam vs the body (a click shows up as an outlier)
                d2 = np.abs(x[L - 2] - 2 * x[L - 1] + x[0]) / (np.percentile(np.abs(np.diff(x[:L], 2)), 99.9) + 1e-9)
                line += "  loop L=%.3f seam step %.4f (pct %.1f, d2/p99.9 %.2f) tail %s" % (
                    L / sr, seam, rank, d2, "ok" if tail_ok else "BAD")
            rows.append(line)
    print("\n".join(rows))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="*", default=None)
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    if a.check:
        check()
        return
    for key, fn in builders().items():
        if a.only and not any(key.startswith(o) or o.startswith(key) for o in a.only):
            continue
        print(key)
        for name, x in fn().items():
            if a.only and not any(name.startswith(o) or key.startswith(o) for o in a.only):
                continue
            if name.startswith("music/"):
                write_ogg(name + ".ogg", x, SR_MUSIC)
            else:
                write_wav(name + ".wav", x)
    print("done. Re-import in Godot to pick up the new files.")


if __name__ == "__main__":
    main()
