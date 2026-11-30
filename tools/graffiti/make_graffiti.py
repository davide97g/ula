#!/usr/bin/env python3
"""Generate the graffiti / street-art textures for ULA - Underground Le Alte.

Everything is procedural (Pillow + numpy), drawn with the fonts in assets/fonts/ula/.
Output: RGBA PNGs, straight (non-premultiplied) alpha, transparent background, in assets/graffiti/.

Rebuild:
    python3 -m venv build/gfx-venv && build/gfx-venv/bin/pip install pillow numpy
    build/gfx-venv/bin/python -I tools/graffiti/make_graffiti.py            # everything
    build/gfx-venv/bin/python -I tools/graffiti/make_graffiti.py tag_03 logo # only some outputs

Deterministic: every image has its own fixed seed.
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
FONTS = ROOT / "assets" / "fonts" / "ula"
OUT = ROOT / "assets" / "graffiti"

SEDG = "SedgwickAveDisplay-Regular.ttf"
MARK = "PermanentMarker-Regular.ttf"
BUNG = "Bungee-Regular.ttf"
SHADE = "BungeeShade-Regular.ttf"
DIRT = "RubikDirt-Regular.ttf"
SPRAY = "RubikSprayPaint-Regular.ttf"

_font_cache: dict = {}


def font(name: str, size: int) -> ImageFont.FreeTypeFont:
    key = (name, int(size))
    if key not in _font_cache:
        _font_cache[key] = ImageFont.truetype(str(FONTS / name), int(size))
    return _font_cache[key]


def hexc(h: str) -> np.ndarray:
    h = h.lstrip("#")
    return np.array([int(h[i : i + 2], 16) / 255.0 for i in (0, 2, 4)])


# --------------------------------------------------------------------------- array helpers


def _fast(n: int) -> int:
    return int(math.ceil(n / 32.0) * 32)


def blur(a: np.ndarray, s: float, wrap: bool = False) -> np.ndarray:
    """Gaussian blur through the FFT (exact, float). wrap=True blurs as a torus (tileable)."""
    if s <= 0.05:
        return a.copy()
    h, w = a.shape
    if wrap:
        src = a
        H, W = h, w
    else:
        p = int(3 * s) + 2
        H, W = _fast(h + 2 * p), _fast(w + 2 * p)
        src = np.zeros((H, W))
        src[p : p + h, p : p + w] = a
    fy = np.fft.fftfreq(H)[:, None]
    fx = np.fft.rfftfreq(W)[None, :]
    k = np.exp(-2.0 * math.pi**2 * s * s * (fx * fx + fy * fy))
    r = np.fft.irfft2(np.fft.rfft2(src) * k, s=(H, W))
    return r if wrap else r[p : p + h, p : p + w]


def sstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def dilate(m: np.ndarray, r: float) -> np.ndarray:
    """Round dilation by ~r px (blur + threshold at the 2-sigma level), anti-aliased."""
    if r <= 0.3:
        return m
    s = r / 2.0
    b = blur(m, s)
    v0 = 0.0228
    hw = 0.054 / s * 0.8
    return sstep(max(v0 - hw, 0.002), v0 + hw, b)


def round_mask(m: np.ndarray, r: float) -> np.ndarray:
    """Round off corners (bubble letters)."""
    b = blur(m, r)
    hw = min(0.3, 0.4 / r)
    return sstep(0.5 - hw, 0.5 + hw, b)


def shift(a: np.ndarray, dx: float, dy: float) -> np.ndarray:
    dx, dy = int(round(dx)), int(round(dy))
    h, w = a.shape
    out = np.zeros_like(a)
    if abs(dx) >= w or abs(dy) >= h:
        return out
    out[max(dy, 0) : h + min(dy, 0), max(dx, 0) : w + min(dx, 0)] = a[
        max(-dy, 0) : h + min(-dy, 0), max(-dx, 0) : w + min(-dx, 0)
    ]
    return out


def fnoise(h, w, scale, rng, octaves=4, wrap=False, persistence=0.55):
    """Fractal noise in 0..1, mean 0.5."""
    out = np.zeros((h, w))
    amp, tot, s = 1.0, 0.0, float(scale)
    for _ in range(octaves):
        b = blur(rng.standard_normal((h, w)), s, wrap)
        b /= b.std() + 1e-9
        out += amp * b
        tot += amp
        amp *= persistence
        s /= 2.0
        if s < 0.6:
            break
    out /= tot
    return 0.5 + 0.5 * np.tanh(out * 1.1)


def roughen(m, rng, amt=0.32, scale=2.5, grain=0.25):
    """Irregular sprayed edge: noisy threshold of a softened mask."""
    h, w = m.shape
    b = blur(m, 1.3)
    n = fnoise(h, w, scale, rng, octaves=3) - 0.5
    g = rng.random((h, w)) - 0.5
    edge = sstep(0.03, 0.5, b) * (1 - sstep(0.5, 0.97, b))
    v = b + n * amt * edge * 2 + g * grain * edge
    return sstep(0.44, 0.56, v)


def shape_mask(w, h, fn, ss=3):
    """Supersampled ImageDraw shape -> anti-aliased float mask. fn(draw, ss)."""
    im = Image.new("L", (w * ss, h * ss), 0)
    fn(ImageDraw.Draw(im), ss)
    return np.asarray(im.resize((w, h), Image.LANCZOS), dtype=np.float64) / 255.0


def bbox(m, thr=0.5):
    ys, xs = np.where(m > thr)
    if len(xs) == 0:
        return 0, 0, 1, 1
    return xs.min(), ys.min(), xs.max() + 1, ys.max() + 1


# --------------------------------------------------------------------------- canvas


class Canvas:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.c = np.zeros((h, w, 3))  # premultiplied
        self.a = np.zeros((h, w))

    def layer(self, col, alpha):
        a = np.clip(alpha, 0.0, 1.0)
        col = np.asarray(col, dtype=np.float64)
        if col.ndim == 1:
            col = col[None, None, :]
        self.c = self.c * (1 - a[..., None]) + col * a[..., None]
        self.a = self.a * (1 - a) + a

    def fit(self, margin=4):
        """Shrink the drawing (if needed) so nothing touches the image border."""
        ys, xs = np.where(self.a > 0.01)
        if len(xs) == 0:
            return
        x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
        if x0 >= margin and y0 >= margin and x1 <= self.w - margin and y1 <= self.h - margin:
            return
        s = min(1.0, (self.w - 2 * margin) / (x1 - x0), (self.h - 2 * margin) / (y1 - y0))
        nw, nh = max(1, int((x1 - x0) * s)), max(1, int((y1 - y0) * s))

        def rs(ch):
            im = Image.fromarray(ch[y0:y1, x0:x1].astype(np.float32), "F")
            return np.asarray(im.resize((nw, nh), Image.LANCZOS), dtype=np.float64)

        # keep the drawing centred where it was, clamped inside the margins
        cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
        ox = int(min(max(cx - nw / 2, margin), self.w - margin - nw))
        oy = int(min(max(cy - nh / 2, margin), self.h - margin - nh))
        c = np.zeros_like(self.c)
        a = np.zeros_like(self.a)
        for k in range(3):
            c[oy:oy + nh, ox:ox + nw, k] = rs(self.c[..., k])
        a[oy:oy + nh, ox:ox + nw] = rs(self.a)
        self.c, self.a = np.clip(c, 0, 1), np.clip(a, 0, 1)

    def image(self, fit=True) -> Image.Image:
        if fit:
            self.fit()
        a = np.clip(self.a, 0, 1)
        rgb = np.where(a[..., None] > 1e-4, self.c / np.maximum(a[..., None], 1e-4), 0)
        arr = np.dstack([np.clip(rgb, 0, 1), a])
        return Image.fromarray((arr * 255 + 0.5).astype(np.uint8), "RGBA")


# --------------------------------------------------------------------------- lettering


def _layout(text, fontname, fs, rng, jitter, tracking, arc, line_gap):
    """Per-letter jittered glyph patches in a common coordinate system."""
    glyphs = []  # (patch float, x, y)
    lines = text.split("\n")
    y_cursor = 0.0
    line_boxes = []
    for line in lines:
        f = font(fontname, fs)
        x = 0.0
        n = max(1, len(line.replace(" ", "")))
        idx = 0
        start = len(glyphs)
        for c in line:
            adv = f.getlength(c)
            if c == " ":
                x += adv * 0.75
                continue
            sc = 1 + rng.uniform(-0.07, 0.09) * jitter
            ang = rng.uniform(-7, 7) * jitter
            dy = rng.uniform(-0.05, 0.05) * fs * jitter - arc * fs * math.sin(math.pi * (idx + 0.5) / n)
            fsz = int(fs * sc)
            gf = font(fontname, fsz)
            pw, ph = int(fsz * 2.6 + adv), int(fsz * 2.6)
            g = Image.new("L", (pw, ph), 0)
            ox, oy = fsz * 0.8, fsz * 1.8
            ImageDraw.Draw(g).text((ox, oy), c, font=gf, fill=255, anchor="ls")
            g = g.rotate(ang, resample=Image.BICUBIC, center=(ox + adv * sc / 2, oy - fsz * 0.35))
            glyphs.append([np.asarray(g, dtype=np.float64) / 255.0, x - ox, y_cursor - oy + dy])
            x += adv * sc * tracking
            idx += 1
        # line bbox
        xs0, xs1, ys0, ys1 = [], [], [], []
        for p, gx, gy in glyphs[start:]:
            x0, y0, x1, y1 = bbox(p, 0.3)
            xs0.append(gx + x0); xs1.append(gx + x1); ys0.append(gy + y0); ys1.append(gy + y1)
        line_boxes.append((start, len(glyphs), min(xs0), max(xs1), min(ys0), max(ys1)))
        y_cursor += fs * line_gap
    # center lines horizontally
    maxw = max(b[3] - b[2] for b in line_boxes)
    for start, end, x0, x1, _, _ in line_boxes:
        off = (maxw - (x1 - x0)) / 2 - x0
        for g in glyphs[start:end]:
            g[1] += off
    return glyphs


def word_letters(text, fontname, box, size, rng_seed, jitter=1.0, tracking=0.9, arc=0.0,
                 line_gap=0.82, skew=0.0, bubble=0.0):
    """Lay out `text` and fit it into box=(cx, cy, maxw, maxh) on a canvas of `size`.
    Returns a list of per-letter masks (canvas-sized float arrays)."""
    W, H = size
    cx, cy, bw, bh = box

    def build(fs):
        rng = np.random.default_rng(rng_seed)
        glyphs = _layout(text, fontname, fs, rng, jitter, tracking, arc, line_gap)
        x0 = min(gx + bbox(p, 0.3)[0] for p, gx, gy in glyphs)
        y0 = min(gy + bbox(p, 0.3)[1] for p, gx, gy in glyphs)
        x1 = max(gx + bbox(p, 0.3)[2] for p, gx, gy in glyphs)
        y1 = max(gy + bbox(p, 0.3)[3] for p, gx, gy in glyphs)
        return glyphs, (x0, y0, x1, y1)

    fs = 200
    _, (x0, y0, x1, y1) = build(fs)
    sw, sh = x1 - x0, y1 - y0
    shw = sw + abs(skew) * sh
    s = min(bw / shw, bh / sh)
    fs = max(20, int(fs * s * 1.0))
    glyphs, (x0, y0, x1, y1) = build(fs)
    sw, sh = x1 - x0, y1 - y0
    shw = sw + abs(skew) * sh
    s = min(bw / shw, bh / sh)
    letters = []
    for p, gx, gy in glyphs:
        # source -> canvas : u = s*(x' ) + tx, x' = x + skew*(y - ymid)
        ymid = (y0 + y1) / 2
        tx = cx - s * (x0 + x1) / 2
        ty = cy - s * (y0 + y1) / 2
        # patch pixel (i,j) has global coords (gx+i, gy+j); inverse map for PIL affine:
        # x = (u - tx)/s - skew*((v - ty)/s - ymid) ; patch i = x - gx
        a = 1 / s
        b = -skew / s
        c = -tx / s + skew * ty / s + skew * ymid - gx
        d, e, f_ = 0.0, 1 / s, -ty / s - gy
        im = Image.fromarray((p * 255).astype(np.uint8), "L")
        out = im.transform((W, H), Image.AFFINE, (a, b, c, d, e, f_), resample=Image.BICUBIC)
        m = np.asarray(out, dtype=np.float64) / 255.0
        if bubble > 0:
            m = round_mask(m, bubble)
        letters.append(m)
    return letters


# --------------------------------------------------------------------------- fills


def fill_colors(kind, stops, bb, shape, rng, extra=None):
    """Colour field for the letter fill. stops: list of hex colours."""
    h, w = shape
    x0, y0, x1, y1 = bb
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float64)
    ty = np.clip((ys - y0) / max(1, y1 - y0), 0, 1)
    tx = np.clip((xs - x0) / max(1, x1 - x0), 0, 1)
    cols = [hexc(s) for s in stops]

    def ramp(t):
        t = np.clip(t, 0, 1) * (len(cols) - 1)
        i = np.minimum(t.astype(int), len(cols) - 2)
        f = (t - i)[..., None]
        ca = np.array(cols)[i]
        cb = np.array(cols)[i + 1]
        return ca * (1 - f) + cb * f

    if kind == "diag":
        out = ramp(tx * 0.65 + ty * 0.35)
    elif kind == "split":
        wave = y0 + (y1 - y0) * (0.52 + 0.06 * np.sin(xs / max(8, (x1 - x0)) * 2 * math.pi * 2.3))
        top = ramp(ty * 0.4)
        bot = ramp(0.6 + ty * 0.4)
        k = sstep(-1.2, 1.2, ys - wave)[..., None]
        out = top * (1 - k) + bot * k
        line = (np.abs(ys - wave) < max(2, (y1 - y0) * 0.018))[..., None]
        out = np.where(line, np.array([1.0, 1.0, 1.0]), out)
    elif kind == "chrome":
        # banded metallic: light-dark-light with a hard horizon
        t = ty
        out = ramp(t)
        horizon = sstep(0.47, 0.53, t)[..., None]
        out = out * (1 - horizon * 0.35)
    elif kind == "fade":
        n = fnoise(h, w, max(8, (y1 - y0) * 0.18), rng, octaves=3)
        out = ramp(np.clip(ty + (n - 0.5) * 0.9, 0, 1))
    else:  # vgrad
        out = ramp(ty)

    if extra == "stripes":
        per = max(10, (y1 - y0) * 0.16)
        band = (np.mod(xs + ys * 0.8, per) < per * 0.32)[..., None]
        out = np.where(band, out * 0.72 + 0.28, out)
    elif extra == "bubbles":
        m = np.zeros((h, w))
        im = Image.new("L", (w, h), 0)
        d = ImageDraw.Draw(im)
        R = (y1 - y0) * 0.09
        for _ in range(int((x1 - x0) / max(1, R) * 2.2)):
            cx, cy = rng.uniform(x0, x1), rng.uniform(y0, y1)
            r = R * rng.uniform(0.35, 1.0)
            d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=255, width=max(2, int(r * 0.28)))
            d.ellipse([cx - r * 0.45, cy - r * 0.6, cx - r * 0.1, cy - r * 0.25], fill=255)
        m = blur(np.asarray(im, dtype=np.float64) / 255.0, 0.6)[..., None]
        out = out * (1 - m * 0.55) + m * 0.55
    elif extra == "dots":
        per = max(8, (y1 - y0) * 0.085)
        cxg = (np.mod(xs, per) - per / 2)
        cyg = (np.mod(ys, per) - per / 2)
        r = per * 0.46 * sstep(0.25, 1.0, ty)
        dots = sstep(0.5, -0.5, np.sqrt(cxg**2 + cyg**2) - r)[..., None]
        dc = hexc(stops[-1]) * 0.55
        out = out * (1 - dots * 0.8) + dc * dots * 0.8
    # sprayed unevenness
    n = fnoise(h, w, max(6, (y1 - y0) * 0.08), rng, octaves=3)
    out = np.clip(out * (0.9 + 0.2 * n[..., None]), 0, 1)
    return out


# --------------------------------------------------------------------------- effects


def make_drips(M, n, wr, lr, rng, inside=6, min_gap=None):
    """Paint drips running down from the lowest edges of mask M."""
    h, w = M.shape
    colmax = M.max(0)
    cols = np.where(colmax > 0.5)[0]
    if len(cols) == 0 or n <= 0:
        return np.zeros_like(M)
    bottoms = np.array([np.where(M[:, x] > 0.5)[0].max() for x in cols])
    weight = (bottoms - bottoms.min() + 1.0) ** 2.2
    weight /= weight.sum()
    min_gap = min_gap or wr[1] * 3
    chosen = []
    tries = 0
    while len(chosen) < n and tries < 400:
        tries += 1
        i = rng.choice(len(cols), p=weight)
        x = cols[i]
        if any(abs(x - c) < min_gap for c in chosen):
            continue
        # skip columns where the bottom is a sharp tip (needs some flat-ish bottom)
        chosen.append(x)

    def draw(d, ss):
        for x in chosen:
            y = np.where(M[:, x] > 0.5)[0].max()
            ww = rng.uniform(*wr)
            L = rng.uniform(*lr)
            y1 = min(y + L, h - ww * 1.6 - 3)
            if y1 < y + ww:
                continue
            X, Y0, Y1, WW = x * ss, (y - inside) * ss, y1 * ss, ww * ss
            # neck
            d.polygon([(X - WW * 1.6, Y0), (X + WW * 1.6, Y0), (X + WW * 0.5, Y0 + WW * 3 + inside * ss),
                       (X - WW * 0.5, Y0 + WW * 3 + inside * ss)], fill=255)
            # stream, slightly thinning
            d.polygon([(X - WW / 2, Y0), (X + WW / 2, Y0), (X + WW * 0.38, Y1), (X - WW * 0.38, Y1)], fill=255)
            r = WW * rng.uniform(0.55, 0.75)
            d.ellipse([X - r, Y1 - r * 1.3, X + r, Y1 + r], fill=255)

    return shape_mask(w, h, draw, ss=2)


def extrude_layers(cv, O, dx, dy, depth, near, far, edge, te):
    """3D block extrusion of mask O in direction (dx,dy), colours near->far."""
    steps = int(depth)
    if steps <= 0:
        return np.zeros_like(O)
    E = np.zeros_like(O)
    for k in range(1, steps + 1):
        E = np.maximum(E, shift(O, dx * k, dy * k))
    if te > 0:
        cv.layer(hexc(edge), dilate(E, te))
    nc, fc = hexc(near), hexc(far)
    for k in range(steps, 0, -1):
        t = (k - 1) / max(1, steps - 1)
        cv.layer(nc * (1 - t) + fc * t, shift(O, dx * k, dy * k))
    return E


def sparkle(cv, cx, cy, r, col="#ffffff", ang=0.0):
    W, H = cv.w, cv.h

    def fn(d, ss):
        pts = []
        for i in range(8):
            a = ang + i * math.pi / 4
            rr = r if i % 2 == 0 else r * 0.16
            pts.append(((cx + math.cos(a) * rr) * ss, (cy + math.sin(a) * rr) * ss))
        d.polygon(pts, fill=255)

    m = shape_mask(W, H, fn)
    cv.layer(hexc(col), blur(m, r * 0.25) * 0.5)
    cv.layer(hexc(col), m)


def star_pts(cx, cy, r, ang=-math.pi / 2, n=5, inner=0.45):
    pts = []
    for i in range(n * 2):
        a = ang + i * math.pi / n
        rr = r if i % 2 == 0 else r * inner
        pts.append((cx + math.cos(a) * rr, cy + math.sin(a) * rr))
    return pts


def crown_pts(cx, cy, w, h, ang=0.0):
    """Crown polygon (3 spikes) + tip positions, rotated around (cx,cy)."""
    raw = [(-0.5, 0.5), (-0.5, -0.15), (-0.5, -0.5), (-0.25, -0.05), (0.0, -0.62), (0.25, -0.05),
           (0.5, -0.5), (0.5, -0.15), (0.5, 0.5)]
    tips = [(-0.5, -0.5), (0.0, -0.62), (0.5, -0.5)]
    ca, sa = math.cos(ang), math.sin(ang)

    def tr(p):
        x, y = p[0] * w, p[1] * h
        return (cx + x * ca - y * sa, cy + x * sa + y * ca)

    return [tr(p) for p in raw], [tr(p) for p in tips]


def deco(cv, mask, fill, outline="#111111", t=6.0, hl=True, shadow=0.0, rng=None, outer=None, t2=0.0):
    """Paint a decoration shape: optional outer line, outline, fill, top-left highlight."""
    O = dilate(mask, t)
    if outer:
        OL = dilate(O, t2)
        if shadow:
            cv.layer(hexc("#000000"), blur(shift(OL, shadow, shadow), shadow * 0.6) * 0.45)
        cv.layer(hexc(outer), OL)
    elif shadow:
        cv.layer(hexc("#000000"), blur(shift(O, shadow, shadow), shadow * 0.6) * 0.45)
    cv.layer(hexc(outline), O)
    if isinstance(fill, str):
        cv.layer(hexc(fill), mask)
    else:
        cv.layer(fill, mask)
    if hl:
        o = max(2, t * 0.7)
        cv.layer(hexc("#ffffff"), mask * (1 - shift(mask, o, o)) * 0.85)


def poly_mask(cv, pts):
    return shape_mask(cv.w, cv.h, lambda d, ss: d.polygon([(x * ss, y * ss) for x, y in pts], fill=255))


def crown(cv, cx, cy, w, h, ang, fill="#ffd21f", outline="#111111", t=6, outer=None, t2=0, shadow=0):
    pts, tips = crown_pts(cx, cy, w, h, ang)
    r = w * 0.085

    def fn(d, ss):
        d.polygon([(x * ss, y * ss) for x, y in pts], fill=255)
        for x, y in tips:
            d.ellipse([(x - r) * ss, (y - r) * ss, (x + r) * ss, (y + r) * ss], fill=255)

    m = shape_mask(cv.w, cv.h, fn)
    deco(cv, m, fill, outline, t, outer=outer, t2=t2, shadow=shadow)


def star(cv, cx, cy, r, fill, outline="#111111", t=5, ang=-math.pi / 2, outer=None, t2=0):
    deco(cv, poly_mask(cv, star_pts(cx, cy, r, ang)), fill, outline, t, outer=outer, t2=t2)


def bezier(p0, p1, p2, p3, n=48):
    out = []
    for i in range(n + 1):
        t = i / n
        a = (1 - t) ** 3
        b = 3 * (1 - t) ** 2 * t
        c = 3 * (1 - t) * t * t
        e = t**3
        out.append((a * p0[0] + b * p1[0] + c * p2[0] + e * p3[0], a * p0[1] + b * p1[1] + c * p2[1] + e * p3[1]))
    return out


def arrow(cv, ctrl, width, fill, outline="#111111", t=5, outer=None, t2=0):
    pts = bezier(*ctrl)
    (xa, ya), (xb, yb) = pts[-4], pts[-1]
    ang = math.atan2(yb - ya, xb - xa)
    head = width * 2.6

    def fn(d, ss):
        P = [(x * ss, y * ss) for x, y in pts[:-3]]
        n = len(P)
        for i in range(n - 1):  # tapered stroke
            wv = width * (0.45 + 0.55 * i / n)
            d.line([P[i], P[i + 1]], fill=255, width=max(1, int(wv * ss)))
            r = wv * ss / 2
            d.ellipse([P[i][0] - r, P[i][1] - r, P[i][0] + r, P[i][1] + r], fill=255)
        tip = (xb + math.cos(ang) * head * 0.35, yb + math.sin(ang) * head * 0.35)
        l = (xb + math.cos(ang + 2.4) * head, yb + math.sin(ang + 2.4) * head)
        rr = (xb + math.cos(ang - 2.4) * head, yb + math.sin(ang - 2.4) * head)
        back = (xb - math.cos(ang) * head * 0.25, yb - math.sin(ang) * head * 0.25)
        d.polygon([(p[0] * ss, p[1] * ss) for p in (tip, l, back, rr)], fill=255)

    m = shape_mask(cv.w, cv.h, fn)
    deco(cv, m, fill, outline, t, outer=outer, t2=t2)


def overspray(cv, M, col, rng, radius, strength=0.3, speck=0.05, speck_col=None):
    h, w = M.shape
    halo = blur(M, radius)
    halo = np.clip(halo * 1.6, 0, 1)
    n = fnoise(h, w, radius * 0.9, rng, octaves=3)
    cv.layer(hexc(col), halo**0.9 * strength * (0.35 + n) * (1 - M))
    sp = (rng.random((h, w)) < halo**1.6 * speck).astype(np.float64)
    sp = np.clip(blur(sp, 0.55) * 2.2, 0, 1)
    cv.layer(hexc(speck_col or col), sp * 0.85)


# --------------------------------------------------------------------------- the throw-up painter


def paint_word(cv, letters, P, rng):
    """Full graffiti treatment of a word. P: style dict. Returns dict with useful masks."""
    S = cv.h / 512.0 * P.get("scale", 1.0)
    t = P.get("outline_w", 13) * S
    t2 = P.get("outer_w", 6) * S
    depth = P.get("depth", 16) * S
    ddir = P.get("dir", (1, 1))
    dn = math.hypot(*ddir)
    dx, dy = ddir[0] / dn, ddir[1] / dn
    stacked = P.get("stacked", False)

    letters = [roughen(m, rng, amt=P.get("rough", 0.32)) for m in letters]
    U = np.maximum.reduce(letters)
    bb = bbox(U)
    fillc = fill_colors(P.get("fill", "vgrad"), P["stops"], bb, U.shape, rng, P.get("extra"))

    # drips (fill-coloured strands that the outline wraps)
    nd = P.get("drips", 4)
    D = make_drips(U, nd, (P.get("drip_w", 9) * S * 0.7, P.get("drip_w", 9) * S * 1.2),
                   (25 * S, P.get("drip_len", 90) * S), rng, inside=4 * S)
    F = np.maximum(U, D)
    O_all = dilate(F, t)
    O_all = roughen(O_all, rng, amt=0.2, scale=3 * S)
    # thin outline-only drips
    D2 = make_drips(O_all, P.get("drips2", 3), (3 * S, 5 * S), (20 * S, P.get("drip_len", 90) * S * 0.8), rng,
                    inside=3 * S)
    O_all = np.maximum(O_all, D2)

    # whole-word extents for halo/outer/shadow
    if depth > 0:
        E_all = np.zeros_like(O_all)
        for k in range(1, int(depth) + 1, 2):
            E_all = np.maximum(E_all, shift(O_all, dx * k, dy * k))
    else:
        E_all = np.zeros_like(O_all)
    OL_all = dilate(np.maximum(O_all, E_all), t2) if t2 > 0 else np.maximum(O_all, E_all)

    if P.get("halo"):
        overspray(cv, OL_all, P["halo"], rng, radius=P.get("halo_r", 22) * S, strength=P.get("halo_a", 0.35),
                  speck=P.get("speck", 0.05), speck_col=P.get("speck_col"))
    sh = P.get("shadow", 10) * S
    if sh > 0:
        cv.layer(hexc("#000000"), blur(shift(OL_all, sh * 0.6, sh), sh * 0.7) * P.get("shadow_a", 0.45))

    if not stacked:
        if t2 > 0:
            cv.layer(hexc(P.get("outer", "#ffffff")), OL_all)
        if depth > 0:
            extrude_layers(cv, O_all, dx, dy, depth, P["ext_near"], P["ext_far"], P.get("outline", "#111111"),
                           P.get("ext_edge", 2.5) * S)
        cv.layer(hexc(P.get("outline", "#111111")), O_all)
        cv.layer(fillc, F)
    else:
        for i, m in enumerate(letters):
            Fi = m
            Oi = dilate(Fi, t)
            if t2 > 0:
                Ei = np.zeros_like(Oi)
                for k in range(1, int(depth) + 1, 2):
                    Ei = np.maximum(Ei, shift(Oi, dx * k, dy * k))
                cv.layer(hexc(P.get("outer", "#ffffff")), dilate(np.maximum(Oi, Ei), t2))
            if depth > 0:
                extrude_layers(cv, Oi, dx, dy, depth, P["ext_near"], P["ext_far"], P.get("outline", "#111111"),
                               P.get("ext_edge", 2.5) * S)
            cv.layer(hexc(P.get("outline", "#111111")), Oi)
            cv.layer(fillc, Fi)
        # drips on top, connected
        Dout = dilate(D, t) * (1 - U)
        cv.layer(hexc(P.get("outline", "#111111")), np.maximum(Dout, D2 * (1 - U)))
        cv.layer(fillc, D)

    # highlights: top-left rim + shine strokes
    o = max(2.0, t * 0.45)
    rim = F * (1 - shift(F, o, o))
    cv.layer(hexc(P.get("hl", "#ffffff")), rim * P.get("hl_a", 0.8))
    if P.get("shine", True):
        for m in letters:
            x0, y0, x1, y1 = bbox(m)
            if x1 - x0 < 8:
                continue
            sx, sy = x0 + (x1 - x0) * 0.28, y0 + (y1 - y0) * 0.22
            L = (y1 - y0) * 0.14
            wv = max(2, (y1 - y0) * 0.035)

            def fn(d, ss, sx=sx, sy=sy, L=L, wv=wv):
                d.line([(sx * ss, (sy + L) * ss), ((sx + L * 0.25) * ss, sy * ss)], fill=255, width=int(wv * ss))
                r = wv * 0.7 * ss
                d.ellipse([(sx + L * 0.45) * ss - r, (sy - L * 0.15) * ss - r, (sx + L * 0.45) * ss + r,
                           (sy - L * 0.15) * ss + r], fill=255)

            if rng.random() < P.get("shine_p", 0.6):
                cv.layer(hexc("#ffffff"), shape_mask(cv.w, cv.h, fn, ss=2) * m * 0.9)
    return {"U": U, "F": F, "O": O_all, "OL": OL_all, "bb": bbox(OL_all), "letters": letters, "S": S}


# --------------------------------------------------------------------------- tags


TAGS = [
    # text, font, kwargs for layout, style
    ("ULA", BUNG, dict(bubble=6, jitter=0.8, tracking=0.86, skew=-0.12, arc=0.08),
     dict(stops=["#fff36b", "#ffb41f", "#ff4b1f"], fill="vgrad", outline="#120a1f", outer="#ffffff",
          ext_near="#8a2be2", ext_far="#2b0a4f", depth=20, dir=(1, 1.1), halo="#ff6a1a", drips=5,
          deco=["crown", "sparkles"])),
    ("LE ALTE", SEDG, dict(jitter=0.8, tracking=0.97, skew=-0.18, arc=0.06),
     dict(stops=["#5ef2e2", "#1aa6c9", "#1e3fa8", "#0b1f66"], fill="split", outline="#0a0a12", outer="#f3f3f3",
          ext_near="#0b1f66", ext_far="#04081f", depth=10, dir=(1, 1.4), halo="#1aa6c9", drips=6,
          deco=["arrow"])),
    ("ALTE\nCREW", BUNG, dict(bubble=5, jitter=0.9, tracking=0.84, skew=-0.1, line_gap=0.78),
     dict(stops=["#ff8ad8", "#e0249a", "#6a137a"], fill="vgrad", extra="stripes", outline="#14051c",
          outer="#ffe95c", ext_near="#1fd1c1", ext_far="#0a5a63", depth=14, dir=(-1, 1.2), halo="#e0249a",
          drips=4, outline_w=10, deco=["star"])),
    ("246", BUNG, dict(bubble=6, jitter=0.9, tracking=0.88, skew=-0.15),
     dict(stops=["#ffffff", "#ffd6d6", "#ff3030", "#a30d0d"], fill="vgrad", extra="dots", outline="#111111",
          outer="#ffd400", ext_near="#2a2a2a", ext_far="#000000", depth=22, dir=(1, 1), halo="#ff3030",
          drips=4, deco=["star", "sparkles"])),
    ("CECCATO", MARK, dict(jitter=0.85, tracking=0.94, skew=-0.12, arc=0.1),
     dict(stops=["#e6ff5c", "#7be23a", "#1a9e4b", "#0a5a2f"], fill="fade", outline="#082012", outer="#ffffff",
          ext_near="#0d3b25", ext_far="#03140c", depth=14, dir=(1, 1.2), halo="#7be23a", drips=6,
          deco=["sparkles"])),
    ("MONTEKKIO", SEDG, dict(jitter=0.6, tracking=0.95, skew=-0.2, arc=-0.05),
     dict(stops=["#ffd23f", "#ff7a1a", "#ff2e88", "#9b1fd1"], fill="diag", outline="#120816", outer="#e8f7ff",
          ext_near="#3b1255", ext_far="#12051c", depth=10, dir=(1, 1.3), halo="#ff2e88", drips=6,
          outline_w=11, deco=["crown"])),
    ("BRETELLA", BUNG, dict(bubble=4, jitter=0.85, tracking=0.86, skew=-0.1, arc=0.07),
     dict(stops=["#c9f6ff", "#38c7ff", "#1d6bff", "#1a2fa8"], fill="vgrad", extra="bubbles", outline="#06102a",
          outer="#ffffff", ext_near="#ffcc22", ext_far="#a36200", depth=14, dir=(1, 1.1), halo="#38c7ff",
          drips=5, outline_w=10, deco=["arrow"])),
    ("SAN\nPAOLO", MARK, dict(jitter=0.8, tracking=0.94, skew=-0.12, line_gap=0.8),
     dict(stops=["#fff7c2", "#ffd24a", "#e09a12", "#8a5200"], fill="vgrad", outline="#1a0f00", outer="#3a1d6e",
          ext_near="#5a1fa0", ext_far="#1f0840", depth=12, dir=(1, 1.2), halo="#ffd24a", drips=5,
          deco=["crown", "sparkles"])),
    ("ZIO", BUNG, dict(bubble=7, jitter=0.8, tracking=0.84, skew=-0.14, arc=0.06),
     dict(stops=["#ffffff", "#d9e1ea", "#8d9aab", "#ffffff", "#c3ccd8", "#5b6676"], fill="chrome",
          outline="#0b0b10", outer="#2d7bff", ext_near="#1d4fd1", ext_far="#081a4f", depth=22, dir=(1, 1),
          halo="#2d7bff", drips=4, deco=["arrow", "sparkles"])),
    ("KRUX", BUNG, dict(bubble=4, jitter=0.85, tracking=0.88, skew=-0.12, arc=0.05),
     dict(stops=["#ff4a3d", "#c4100e", "#3a0505", "#120202"], fill="split", outline="#f6f1e6", outer="#111111",
          ext_near="#111111", ext_far="#000000", depth=14, dir=(-1, 1.1), halo="#c4100e", drips=5,
          speck_col="#111111", deco=["star"])),
    ("NOVA", MARK, dict(jitter=0.8, tracking=0.95, skew=-0.2, arc=0.08),
     dict(stops=["#fbe3ff", "#d36bff", "#7b2cff", "#2a0e7a"], fill="fade", outline="#0f0520", outer="#5ef2e2",
          ext_near="#ff4fa3", ext_far="#6a0f3b", depth=12, dir=(1, 1.2), halo="#d36bff", drips=5,
          deco=["stars", "sparkles"])),
    ("MANDI", MARK, dict(jitter=0.9, tracking=0.93, skew=-0.22, arc=0.05),
     dict(stops=["#d8ff3a", "#b7f000"], fill="vgrad", outline="#0a0a0a", outer=None, outer_w=0,
          ext_near="#0a0a0a", ext_far="#0a0a0a", depth=0, dir=(1, 1), halo="#b7f000", halo_a=0.22, drips=7,
          drips2=5, outline_w=7, shadow=0, shine=False, deco=["underline"])),
]


def add_decos(cv, res, P, rng, which):
    S = res["S"]
    x0, y0, x1, y1 = res["bb"]
    letters = res["letters"]
    out_col = P.get("outline", "#111111")
    for d in which:
        if d == "crown":
            lb = bbox(letters[rng.integers(0, len(letters))])
            cw = (lb[2] - lb[0]) * 0.8
            crown(cv, (lb[0] + lb[2]) / 2 + cw * 0.1, lb[1] - cw * 0.22, cw, cw * 0.55, rng.uniform(-0.3, 0.15),
                  fill="#ffd21f", outline=out_col, t=6 * S, outer="#ffffff", t2=3 * S, shadow=4 * S)
        elif d == "star":
            star(cv, x1 - 10 * S, y0 + 22 * S, 34 * S, "#ffe95c", out_col, t=5 * S, ang=rng.uniform(-2, -1),
                 outer="#ffffff", t2=3 * S)
        elif d == "stars":
            for _ in range(3):
                star(cv, rng.uniform(x0, x1), rng.choice([y0 + 5 * S, y1 - 5 * S]), rng.uniform(14, 24) * S,
                     "#ffffff", out_col, t=4 * S, ang=rng.uniform(-2, -1))
        elif d == "sparkles":
            for _ in range(3):
                sparkle(cv, rng.uniform(x0 + 30 * S, x1 - 30 * S), rng.uniform(y0 + 10 * S, y0 + (y1 - y0) * 0.4),
                        rng.uniform(14, 26) * S, ang=rng.uniform(0, 0.5))
        elif d == "arrow":
            ex, ey = x1 - 20 * S, (y0 + y1) / 2
            ctrl = [(ex - 40 * S, y1 - 30 * S), (ex + 40 * S, y1 + 10 * S), (ex + 70 * S, y0 + 60 * S),
                    (min(cv.w - 60 * S, ex + 55 * S), y0 + 4 * S)]
            arrow(cv, ctrl, 16 * S, P["stops"][1], out_col, t=5 * S, outer=P.get("outer") or "#ffffff", t2=3 * S)
        elif d == "underline":
            ctrl = [(x0 + 10 * S, y1 - 10 * S), (x0 + (x1 - x0) * 0.4, y1 + 25 * S),
                    (x0 + (x1 - x0) * 0.75, y1 + 5 * S), (x1 - 15 * S, y1 - 25 * S)]
            arrow(cv, ctrl, 11 * S, P["stops"][0], out_col, t=4 * S)


def make_tag(i):
    text, fname, lk, P = TAGS[i]
    W, H = 1024, 512
    rng = np.random.default_rng(1000 + i)
    cv = Canvas(W, H)
    two = "\n" in text
    box = (W / 2, H * 0.47, W * 0.78, H * (0.66 if two else 0.5))
    letters = word_letters(text, fname, box, (W, H), 77 + i, **lk)
    res = paint_word(cv, letters, P, rng)
    add_decos(cv, res, P, rng, P.get("deco", []))
    return cv.image()


# --------------------------------------------------------------------------- pieces


def bg_cloud(cv, cx, cy, rx, ry, rng, col, outline, t, dots=None, n=16):
    def fn(d, ss):
        d.ellipse([(cx - rx) * ss, (cy - ry) * ss, (cx + rx) * ss, (cy + ry) * ss], fill=255)
        for k in range(n):
            a = 2 * math.pi * k / n + rng.uniform(-0.1, 0.1)
            r = min(rx, ry) * rng.uniform(0.3, 0.45)
            px, py = cx + math.cos(a) * rx * 0.92, cy + math.sin(a) * ry * 0.9
            d.ellipse([(px - r) * ss, (py - r) * ss, (px + r) * ss, (py + r) * ss], fill=255)

    m = roughen(shape_mask(cv.w, cv.h, fn, ss=2), rng, amt=0.25, scale=4)
    O = dilate(m, t)
    cv.layer(hexc("#000000"), blur(shift(O, 14, 18), 14) * 0.35)
    cv.layer(hexc(outline), O)
    cv.layer(hexc(col), m)
    if dots:
        h, w = m.shape
        ys, xs = np.mgrid[0:h, 0:w].astype(np.float64)
        per = 26.0
        rr = per * 0.45 * sstep(cy - ry, cy + ry, ys)
        dd = sstep(0.5, -0.5, np.hypot(np.mod(xs, per) - per / 2, np.mod(ys + xs * 0.0, per) - per / 2) - rr)
        cv.layer(hexc(dots), dd * m * 0.85)
    return m


def bg_burst(cv, cx, cy, r1, r2, n, rng, col, outline, t, col2=None):
    pts = []
    for k in range(n * 2):
        a = 2 * math.pi * k / (n * 2) + rng.uniform(-0.05, 0.05)
        r = (r1 if k % 2 == 0 else r2) * rng.uniform(0.9, 1.08)
        pts.append((cx + math.cos(a) * r * 1.9, cy + math.sin(a) * r))
    m = roughen(poly_mask(cv, pts), rng, amt=0.25, scale=4)
    O = dilate(m, t)
    cv.layer(hexc("#000000"), blur(shift(O, 14, 18), 14) * 0.35)
    cv.layer(hexc(outline), O)
    if col2:
        h, w = m.shape
        ys, xs = np.mgrid[0:h, 0:w].astype(np.float64)
        ang = np.arctan2(ys - cy, (xs - cx) / 1.9)
        rays = (np.mod(ang, 2 * math.pi / 14) < math.pi / 14)
        cv.layer(np.where(rays[..., None], hexc(col), hexc(col2)), m)
    else:
        cv.layer(hexc(col), m)
    return m


def flames(cv, x0, x1, base, hmax, rng, cols=("#ff2a00", "#ff8a00", "#ffe14a"), outline="#111111", t=6):
    n = int((x1 - x0) / (hmax * 0.38))
    layers = []
    for li, c in enumerate(cols):
        sc = 1 - li * 0.28

        def fn(d, ss, sc=sc):
            for k in range(n):
                cx = x0 + (k + 0.5) * (x1 - x0) / n + rng.uniform(-8, 8)
                hh = hmax * sc * rng.uniform(0.6, 1.0)
                ww = (x1 - x0) / n * 0.75 * sc
                lean = rng.uniform(-0.35, 0.35) * ww
                pts = bezier((cx - ww, base), (cx - ww * 1.1, base - hh * 0.45), (cx - ww * 0.2 + lean, base - hh * 0.6),
                             (cx + lean * 1.6, base - hh), 20)
                pts += bezier((cx + lean * 1.6, base - hh), (cx + ww * 0.5 + lean, base - hh * 0.5),
                              (cx + ww * 1.1, base - hh * 0.35), (cx + ww, base), 20)
                d.polygon([(x * ss, y * ss) for x, y in pts], fill=255)
            d.ellipse([(x0 - 10) * ss, (base - hmax * 0.16 * sc) * ss, (x1 + 10) * ss, (base + hmax * 0.12) * ss],
                      fill=255)

        layers.append(shape_mask(cv.w, cv.h, fn, ss=2))
    O = dilate(layers[0], t)
    cv.layer(hexc(outline), O)
    for m, c in zip(layers, cols):
        cv.layer(hexc(c), m)


def eyes(cv, lm, S, look=(0.25, 0.1)):
    x0, y0, x1, y1 = bbox(lm)
    w = x1 - x0
    r = w * 0.17
    cy = y0 + (y1 - y0) * 0.3
    for cx in (x0 + w * 0.33, x0 + w * 0.67):
        def fn(d, ss, cx=cx):
            d.ellipse([(cx - r) * ss, (cy - r * 1.25) * ss, (cx + r) * ss, (cy + r * 1.25) * ss], fill=255)

        m = shape_mask(cv.w, cv.h, fn)
        cv.layer(hexc("#111111"), dilate(m, 5 * S))
        cv.layer(hexc("#ffffff"), m)
        pr = r * 0.48
        px, py = cx + look[0] * r, cy + look[1] * r

        def fp(d, ss):
            d.ellipse([(px - pr) * ss, (py - pr) * ss, (px + pr) * ss, (py + pr) * ss], fill=255)

        cv.layer(hexc("#111111"), shape_mask(cv.w, cv.h, fp))
        cv.layer(hexc("#ffffff"), shape_mask(cv.w, cv.h, lambda d, ss: d.ellipse(
            [(px - pr * 0.1) * ss, (py - pr * 0.65) * ss, (px + pr * 0.35) * ss, (py - pr * 0.2) * ss], fill=255)))


def splats(cv, n, rng, cols, area):
    x0, y0, x1, y1 = area
    for _ in range(n):
        cx, cy, r = rng.uniform(x0, x1), rng.uniform(y0, y1), rng.uniform(10, 34)

        def fn(d, ss, cx=cx, cy=cy, r=r):
            d.ellipse([(cx - r) * ss, (cy - r) * ss, (cx + r) * ss, (cy + r) * ss], fill=255)
            for _ in range(9):
                a = rng.uniform(0, 2 * math.pi)
                dd = r * rng.uniform(1.2, 2.6)
                rr = r * rng.uniform(0.08, 0.3)
                px, py = cx + math.cos(a) * dd, cy + math.sin(a) * dd
                d.ellipse([(px - rr) * ss, (py - rr) * ss, (px + rr) * ss, (py + rr) * ss], fill=255)

        cv.layer(hexc(cols[rng.integers(0, len(cols))]), shape_mask(cv.w, cv.h, fn, ss=2))


def make_piece(i):
    W, H = 2048, 1024
    rng = np.random.default_rng(2000 + i)
    cv = Canvas(W, H)
    if i == 0:
        bg_cloud(cv, W / 2, H * 0.5, W * 0.36, H * 0.3, rng, "#2be0c7", "#111111", 10, dots="#1a8f9e")
        splats(cv, 8, rng, ["#ff2e88", "#ffd21f"], (W * 0.12, H * 0.1, W * 0.88, H * 0.9))
        letters = word_letters("ULA", BUNG, (W / 2, H * 0.5, W * 0.62, H * 0.5), (W, H), 501, bubble=18,
                               jitter=0.7, tracking=0.82, skew=-0.12, arc=0.08)
        P = dict(stops=["#fff36b", "#ffb41f", "#ff4b1f", "#c4100e"], fill="split", outline="#111111",
                 outer="#ffffff", ext_near="#8a2be2", ext_far="#24063f", depth=26, dir=(1, 1.1), halo="#ff2e88",
                 halo_a=0.3, drips=7, stacked=True, outline_w=14, outer_w=7)
        res = paint_word(cv, letters, P, rng)
        eyes(cv, res["letters"][0], res["S"], look=(0.35, 0.15))
        lb = bbox(res["letters"][2])
        crown(cv, (lb[0] + lb[2]) / 2 + 30, lb[1] - 40, (lb[2] - lb[0]) * 0.75, (lb[2] - lb[0]) * 0.42, 0.2,
              t=12, outer="#ffffff", t2=6, shadow=8)
        for _ in range(4):
            sparkle(cv, rng.uniform(W * 0.2, W * 0.8), rng.uniform(H * 0.12, H * 0.3), rng.uniform(26, 44))
        star(cv, W * 0.17, H * 0.28, 60, "#ffd21f", t=10, outer="#ffffff", t2=5)
    elif i == 1:
        bg_burst(cv, W / 2, H * 0.5, H * 0.46, H * 0.3, 11, rng, "#ffd21f", "#111111", 10, col2="#ffb000")
        flames(cv, W * 0.18, W * 0.82, H * 0.92, H * 0.34, rng, t=10)
        letters = word_letters("LE ALTE", SEDG, (W / 2, H * 0.47, W * 0.78, H * 0.46), (W, H), 502, jitter=0.9,
                               tracking=0.82, skew=-0.18, arc=0.08)
        P = dict(stops=["#c9f6ff", "#38c7ff", "#1d6bff", "#2a0e7a"], fill="vgrad", extra="bubbles",
                 outline="#0b0b16", outer="#ffffff", ext_near="#e0249a", ext_far="#4a0630", depth=24,
                 dir=(1, 1.2), halo="#ff6a1a", halo_a=0.25, drips=8, outline_w=14, outer_w=7)
        res = paint_word(cv, letters, P, rng)
        for _ in range(3):
            star(cv, rng.uniform(W * 0.15, W * 0.85), rng.uniform(H * 0.08, H * 0.2), rng.uniform(30, 48),
                 "#ffffff", t=8, ang=rng.uniform(-2, -1))
    elif i == 2:
        splats(cv, 22, rng, ["#7b2cff", "#2be0c7", "#ff2e88"], (W * 0.08, H * 0.1, W * 0.92, H * 0.9))
        flames(cv, W * 0.22, W * 0.78, H * 0.86, H * 0.5, rng, cols=("#7b2cff", "#2d7bff", "#5ef2e2"), t=10)
        letters = word_letters("ULA", DIRT, (W / 2, H * 0.48, W * 0.6, H * 0.56), (W, H), 503, jitter=0.7,
                               tracking=0.86, skew=-0.14, arc=0.05, bubble=6)
        P = dict(stops=["#ffffff", "#d9e1ea", "#8d9aab", "#ffffff", "#c3ccd8", "#5b6676"], fill="chrome",
                 outline="#0b0b10", outer="#ff2e88", ext_near="#2d2d3a", ext_far="#050508", depth=30, dir=(1, 1),
                 halo="#7b2cff", halo_a=0.3, drips=6, stacked=True, outline_w=14, outer_w=8)
        res = paint_word(cv, letters, P, rng)
        lb = bbox(res["letters"][0])
        crown(cv, (lb[0] + lb[2]) / 2, lb[1] - 50, (lb[2] - lb[0]) * 0.8, (lb[2] - lb[0]) * 0.45, -0.25,
              t=12, outer="#ffffff", t2=6, shadow=8)
        x0, y0, x1, y1 = res["bb"]
        arrow(cv, [(x1 - 80, y1 - 60), (x1 + 60, y1 + 20), (x1 + 120, y0 + 160), (x1 + 70, y0 + 30)], 30,
              "#ff2e88", t=10, outer="#ffffff", t2=5)
        for _ in range(5):
            sparkle(cv, rng.uniform(W * 0.25, W * 0.75), rng.uniform(H * 0.15, H * 0.4), rng.uniform(26, 46))
    else:
        # rounded panel with drips
        def fn(d, ss):
            d.rounded_rectangle([W * 0.1 * ss, H * 0.16 * ss, W * 0.9 * ss, H * 0.8 * ss], radius=int(90 * ss),
                                fill=255)

        m = roughen(shape_mask(W, H, fn, ss=2), rng, amt=0.3, scale=4)
        D = make_drips(m, 14, (8, 16), (40, 170), rng, inside=4)
        m = np.maximum(m, D)
        cv.layer(hexc("#000000"), blur(shift(dilate(m, 10), 12, 16), 12) * 0.35)
        cv.layer(hexc("#111111"), dilate(m, 10))
        cv.layer(fill_colors("fade", ["#ff2e88", "#9b1fd1", "#2a0e7a"], bbox(m), m.shape, rng), m)
        letters = word_letters("LE\nALTE", BUNG, (W / 2, H * 0.47, W * 0.66, H * 0.62), (W, H), 504, bubble=12,
                               jitter=0.7, tracking=0.86, skew=-0.1, line_gap=0.8)
        P = dict(stops=["#e6ff5c", "#7be23a", "#1a9e4b"], fill="vgrad", extra="stripes", outline="#111111",
                 outer="#ffffff", ext_near="#ffd21f", ext_far="#a36200", depth=22, dir=(-1, 1.1), halo=None,
                 drips=6, stacked=True, outline_w=12, outer_w=6)
        res = paint_word(cv, letters, P, rng)
        eyes(cv, res["letters"][4], res["S"], look=(0.3, 0.3))
        lb = bbox(res["letters"][0])
        crown(cv, (lb[0] + lb[2]) / 2, lb[1] - 36, (lb[2] - lb[0]) * 0.9, (lb[2] - lb[0]) * 0.5, -0.2,
              t=10, outer="#ffffff", t2=5, shadow=8)
        for _ in range(3):
            star(cv, rng.uniform(W * 0.62, W * 0.86), rng.uniform(H * 0.2, H * 0.7), rng.uniform(26, 44),
                 "#ffd21f", t=8, ang=rng.uniform(-2, -1))
    return cv.image()


# --------------------------------------------------------------------------- logo


def brush_mask(w, h, rng, box, wrap=False, ragged=0.35):
    """Dry-brush horizontal stroke inside box=(x0,y0,x1,y1)."""
    x0, y0, x1, y1 = box
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float64)
    bh = y1 - y0
    tx = (xs - x0) / (x1 - x0)
    # body: wobbly top/bottom edges
    top = y0 + bh * 0.08 * (fnoise(1, w, 30, rng, octaves=2)[0] - 0.5) * 4 + bh * 0.1 * tx[0]
    bot = y1 + bh * 0.1 * (fnoise(1, w, 40, rng, octaves=2)[0] - 0.5) * 4 - bh * 0.06 * tx[0]
    body = sstep(-1.5, 1.5, ys - top[None, :]) * sstep(1.5, -1.5, ys - bot[None, :])
    # ragged ends
    endn = fnoise(h, 1, bh * 0.08, rng, octaves=3)[:, 0][:, None]
    left = sstep(0.0, 0.06, tx - (endn - 0.5) * 0.1 - 0.02)
    right = sstep(0.0, 0.08, (1 - tx) - (endn[::-1] - 0.5) * 0.14 - 0.02)
    # bristle streaks: noise stretched along x
    br = rng.standard_normal((h, max(8, w // 40)))
    br = np.asarray(Image.fromarray(((br * 0.25 + 0.5).clip(0, 1) * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC),
                    dtype=np.float64) / 255.0
    dry = sstep(0.62, 1.0, tx)  # paint runs dry towards the right
    streak = sstep(0.2 + 0.5 * dry, 0.45 + 0.5 * dry, br + (fnoise(h, w, 3, rng, octaves=2) - 0.5) * 0.5)
    return body * left * right * (0.25 + 0.75 * streak) * (1 - dry * 0.25)


def make_logo():
    W, H = 2048, 1024
    rng = np.random.default_rng(3000)
    cv = Canvas(W, H)
    letters = word_letters("ULA", BUNG, (W / 2, H * 0.45, W * 0.64, H * 0.48), (W, H), 600, bubble=16, jitter=0.55,
                           tracking=0.84, skew=-0.12, arc=0.06)
    P = dict(stops=["#fff9b0", "#ffe03a", "#ff9a1a", "#ff3d2e"], fill="split", outline="#0c0612", outer="#ffffff",
             ext_near="#c21e8c", ext_far="#2b0a4f", depth=30, dir=(1, 1.15), halo="#ff2e88", halo_a=0.22, halo_r=16,
             drips=6, stacked=True, outline_w=15, outer_w=8, shadow=14, shine_p=1.0)
    res = paint_word(cv, letters, P, rng)
    lb = bbox(res["letters"][0])
    crown(cv, (lb[0] + lb[2]) / 2 - 10, lb[1] - 30, (lb[2] - lb[0]) * 0.62, (lb[2] - lb[0]) * 0.34, -0.25,
          t=12, outer="#ffffff", t2=6, shadow=8)
    for x, y, r in ((0.78, 0.13, 46), (0.25, 0.62, 30), (0.84, 0.48, 34)):
        sparkle(cv, W * x, H * y, r)
    # subtitle on a black brush stroke
    bm = brush_mask(W, H, rng, (W * 0.13, H * 0.76, W * 0.87, H * 0.93))
    cv.layer(hexc("#000000"), blur(shift(bm, 6, 8), 6) * 0.4)
    cv.layer(hexc("#0c0612"), bm * 0.96)
    sub = word_letters("UNDERGROUND LE ALTE", BUNG, (W / 2, H * 0.845, W * 0.66, H * 0.1), (W, H), 601, jitter=0.15,
                       tracking=0.98, skew=-0.08)
    U = np.maximum.reduce(sub)
    cv.layer(hexc("#ff2e88"), shift(dilate(U, 3), 5, 5))
    cv.layer(hexc("#ffffff"), roughen(U, rng, amt=0.15, grain=0.15))
    return cv.image()


# --------------------------------------------------------------------------- stencils / stickers


def sticker(cv, m, rng, border=16, rot_shadow=8):
    """White die-cut sticker border + soft shadow under shape mask m (drawn before content)."""
    B = dilate(m, border)
    cv.layer(hexc("#000000"), blur(shift(B, rot_shadow * 0.5, rot_shadow), rot_shadow) * 0.4)
    cv.layer(hexc("#f7f5ef"), B)


def stencil_paint(cv, m, col, rng, halo=18):
    """Spray through a stencil: hard-ish rough edge, uneven density, overspray dust."""
    h, w = m.shape
    m = roughen(m, rng, amt=0.2, scale=2, grain=0.3)
    overspray(cv, m, col, rng, radius=halo, strength=0.28, speck=0.06)
    dens = 0.78 + 0.22 * fnoise(h, w, 30, rng, octaves=3)
    cv.layer(hexc(col), m * dens)


def can_shape(d, ss, cx, cy, s, label=True, nozzle=True):
    """Spray can silhouette centred at (cx,cy), height ~ 2*s. Label bands are cut out (stencil bridges)."""
    bw, bh = s * 0.62, s * 1.25
    top = cy - bh * 0.45
    d.rounded_rectangle([(cx - bw / 2) * ss, top * ss, (cx + bw / 2) * ss, (cy + bh * 0.62) * ss],
                        radius=int(s * 0.1 * ss), fill=255)
    # shoulder dome
    d.ellipse([(cx - bw / 2) * ss, (top - bw * 0.32) * ss, (cx + bw / 2) * ss, (top + bw * 0.32) * ss], fill=255)
    # cap
    cw = bw * 0.42
    d.rounded_rectangle([(cx - cw / 2) * ss, (top - bw * 0.62) * ss, (cx + cw / 2) * ss, (top - bw * 0.2) * ss],
                        radius=int(s * 0.05 * ss), fill=255)
    if nozzle:
        d.rectangle([(cx - cw / 2 - s * 0.12) * ss, (top - bw * 0.56) * ss, (cx - cw / 2) * ss,
                     (top - bw * 0.42) * ss], fill=255)
    if label:
        for k, yy in enumerate((0.05, 0.3)):
            d.rectangle([(cx - bw / 2 + s * 0.07) * ss, (cy + bh * yy - s * 0.05) * ss,
                         (cx + bw / 2 - s * 0.07) * ss, (cy + bh * yy + s * 0.05) * ss], fill=0)
        d.ellipse([(cx - s * 0.12) * ss, (cy - bh * 0.25) * ss, (cx + s * 0.12) * ss, (cy - bh * 0.25 + s * 0.24) * ss],
                  fill=0)


def make_stencil(i):
    W = H = 512
    rng = np.random.default_rng(4000 + i)
    cv = Canvas(W, H)
    if i == 0:  # crown sticker
        pts, tips = crown_pts(W / 2, H * 0.55, W * 0.66, H * 0.42, -0.12)
        r = W * 0.055

        def fn(d, ss):
            d.polygon([(x * ss, y * ss) for x, y in pts], fill=255)
            for x, y in tips:
                d.ellipse([(x - r) * ss, (y - r) * ss, (x + r) * ss, (y + r) * ss], fill=255)

        m = shape_mask(W, H, fn)
        sticker(cv, dilate(m, 8), rng, border=18)
        fillc = fill_colors("vgrad", ["#fff36b", "#ffd21f", "#ff9a1a"], bbox(m), m.shape, rng)
        deco(cv, m, fillc, "#111111", 8)
        # gems
        for k, (gx, gy) in enumerate(((0.38, 0.62), (0.5, 0.6), (0.62, 0.58))):
            cx, cy = W * gx, H * gy
            g = shape_mask(W, H, lambda d, ss, cx=cx, cy=cy: d.ellipse(
                [(cx - 22) * ss, (cy - 22) * ss, (cx + 22) * ss, (cy + 22) * ss], fill=255))
            cv.layer(hexc("#111111"), dilate(g, 5))
            cv.layer(hexc(["#ff2e88", "#2be0c7", "#7b2cff"][k]), g)
            cv.layer(hexc("#ffffff"), g * (1 - shift(g, 6, 6)) * 0.9)
    elif i == 1:  # spray can stencil
        m = shape_mask(W, H, lambda d, ss: can_shape(d, ss, W * 0.52, H * 0.55, H * 0.36))
        # mist puff from the nozzle
        mist = np.zeros((H, W))
        for _ in range(26):
            a = rng.uniform(-0.5, 0.5) + math.pi
            dd = rng.uniform(18, 140)
            cx, cy = W * 0.42 + math.cos(a) * dd, H * 0.24 + math.sin(a) * dd * 0.6
            rr = rng.uniform(3, 9) * (1 - dd / 200)
            mist = np.maximum(mist, shape_mask(W, H, lambda d, ss, cx=cx, cy=cy, rr=rr: d.ellipse(
                [(cx - rr) * ss, (cy - rr) * ss, (cx + rr) * ss, (cy + rr) * ss], fill=255)))
        stencil_paint(cv, np.maximum(m, mist), "#151515", rng)
    elif i == 2:  # LE ALTE 36075 slap sticker
        def fn(d, ss):
            d.rounded_rectangle([W * 0.08 * ss, H * 0.2 * ss, W * 0.92 * ss, H * 0.8 * ss], radius=int(36 * ss),
                                fill=255)

        m = shape_mask(W, H, fn)
        # rotate the whole sticker a little
        rot = lambda a: np.asarray(Image.fromarray((a * 255).astype(np.uint8)).rotate(-6, resample=Image.BICUBIC),
                                   dtype=np.float64) / 255.0
        m = rot(m)
        sticker(cv, m, rng, border=4, rot_shadow=8)
        top = rot(shape_mask(W, H, lambda d, ss: d.rectangle([0, 0, W * ss, H * 0.47 * ss], fill=255))) * m
        cv.layer(hexc("#e3262e"), m)
        cv.layer(hexc("#f7f5ef"), m * (1 - top))
        cv.layer(hexc("#f7f5ef"), np.maximum.reduce(word_letters(
            "LE ALTE", BUNG, (W / 2, H * 0.335, W * 0.7, H * 0.15), (W, H), 701, jitter=0.0, tracking=1.0,
            skew=-0.105)))
        nums = np.maximum.reduce(word_letters("36075", MARK, (W / 2, H * 0.64, W * 0.66, H * 0.2), (W, H), 702,
                                              jitter=0.7, tracking=0.92, skew=-0.2, arc=0.05))
        cv.layer(hexc("#111111"), roughen(nums, rng, amt=0.15) * 0.95)
        # wear: scratches revealing white
        wear = (fnoise(H, W, 6, rng, octaves=3) > 0.78).astype(np.float64) * m
        cv.layer(hexc("#f7f5ef"), blur(wear, 0.6) * 0.6)
    else:  # boombox stencil
        cx, cy = W / 2, H * 0.57

        def fn(d, ss):
            bw, bh = W * 0.8, H * 0.42
            d.rounded_rectangle([(cx - bw / 2) * ss, (cy - bh / 2) * ss, (cx + bw / 2) * ss, (cy + bh / 2) * ss],
                                radius=int(30 * ss), fill=255)
            # handle
            d.rounded_rectangle([(cx - bw * 0.3) * ss, (cy - bh / 2 - 70) * ss, (cx + bw * 0.3) * ss,
                                 (cy - bh / 2 + 20) * ss], radius=int(36 * ss), fill=255)
            d.rounded_rectangle([(cx - bw * 0.3 + 26) * ss, (cy - bh / 2 - 44) * ss, (cx + bw * 0.3 - 26) * ss,
                                 (cy - bh / 2 - 4) * ss], radius=int(20 * ss), fill=0)
            # speakers: rings with bridges
            for sx in (cx - bw * 0.3, cx + bw * 0.3):
                R = bh * 0.36
                d.ellipse([(sx - R) * ss, (cy + 10 - R) * ss, (sx + R) * ss, (cy + 10 + R) * ss], fill=0)
                d.ellipse([(sx - R * 0.72) * ss, (cy + 10 - R * 0.72) * ss, (sx + R * 0.72) * ss,
                           (cy + 10 + R * 0.72) * ss], fill=255)
                d.ellipse([(sx - R * 0.3) * ss, (cy + 10 - R * 0.3) * ss, (sx + R * 0.3) * ss,
                           (cy + 10 + R * 0.3) * ss], fill=0)
                d.rectangle([(sx - 6) * ss, (cy + 10 - R) * ss, (sx + 6) * ss, (cy + 10 - R * 0.7) * ss], fill=255)
                d.rectangle([(sx - 6) * ss, (cy + 10 + R * 0.7) * ss, (sx + 6) * ss, (cy + 10 + R) * ss], fill=255)
            # cassette window + buttons
            d.rounded_rectangle([(cx - 50) * ss, (cy - 10) * ss, (cx + 50) * ss, (cy + 50) * ss],
                                radius=int(8 * ss), fill=0)
            for k in range(4):
                bx = cx - 52 + k * 28
                d.rectangle([bx * ss, (cy - bh / 2 + 14) * ss, (bx + 18) * ss, (cy - bh / 2 + 34) * ss], fill=0)
            d.rectangle([(cx - 120) * ss, (cy - bh / 2 + 50) * ss, (cx + 120) * ss, (cy - bh / 2 + 62) * ss], fill=0)

        m = shape_mask(W, H, fn)
        stencil_paint(cv, m, "#e0249a", rng)
        # music notes sprayed above
        for nx, ny, s in ((0.18, 0.18, 1.0), (0.82, 0.14, 0.8)):
            def fnn(d, ss, nx=nx, ny=ny, s=s):
                x, y = W * nx, H * ny
                d.ellipse([(x - 16 * s) * ss, (y + 18 * s) * ss, (x + 8 * s) * ss, (y + 38 * s) * ss], fill=255)
                d.rectangle([(x + 3 * s) * ss, (y - 30 * s) * ss, (x + 9 * s) * ss, (y + 28 * s) * ss], fill=255)
                d.polygon([((x + 3 * s) * ss, (y - 30 * s) * ss), ((x + 30 * s) * ss, (y - 16 * s) * ss),
                           ((x + 30 * s) * ss, (y - 4 * s) * ss), ((x + 9 * s) * ss, (y - 16 * s) * ss)], fill=255)

            stencil_paint(cv, shape_mask(W, H, fnn), "#e0249a", rng, halo=8)
    return cv.image()


# --------------------------------------------------------------------------- marker, ui brush, grime


def make_spot_marker():
    W = H = 256
    rng = np.random.default_rng(5000)
    cv = Canvas(W, H)
    m = shape_mask(W, H, lambda d, ss: can_shape(d, ss, W * 0.58, H * 0.56, H * 0.36, label=True), ss=4)
    for _ in range(14):
        a = rng.uniform(-0.45, 0.45) + math.pi
        dd = rng.uniform(8, 62)
        cx, cy = W * 0.47 + math.cos(a) * dd, H * 0.25 + math.sin(a) * dd * 0.6
        rr = rng.uniform(2.2, 5.0) * (1 - dd / 90)
        m = np.maximum(m, shape_mask(W, H, lambda d, ss, cx=cx, cy=cy, rr=rr: d.ellipse(
            [(cx - rr) * ss, (cy - rr) * ss, (cx + rr) * ss, (cy + rr) * ss], fill=255), ss=4))
    white = hexc("#ffffff")
    cv.layer(white, np.clip(blur(m, 18) * 1.6, 0, 1) * 0.55)
    cv.layer(white, np.clip(blur(m, 6) * 1.5, 0, 1) * 0.6)
    cv.layer(hexc("#c8c8c8"), dilate(m, 3))  # slight rim so it reads on bright walls
    cv.layer(white, m)
    return cv.image()


def make_ui_brush():
    W, H = 1024, 128
    rng = np.random.default_rng(6000)
    cv = Canvas(W, H)
    m = brush_mask(W, H, rng, (W * 0.02, H * 0.14, W * 0.98, H * 0.86))
    # few spatters off the ends
    sp = (rng.random((H, W)) < 0.0025 * blur(m, 20)).astype(np.float64)
    m = np.maximum(m, np.clip(blur(sp, 0.8) * 4, 0, 1))
    cv.layer(hexc("#ffffff"), m)
    return cv.image()


def make_wall_grime():
    N = 512
    rng = np.random.default_rng(7000)
    cv = Canvas(N, N)
    # big soft stains
    big = fnoise(N, N, 70, rng, octaves=4, wrap=True)
    cv.layer(hexc("#2a2219"), sstep(0.55, 0.9, big) * 0.26)
    # vertical water streaks (tile in y because the blur wraps)
    st = rng.standard_normal((N, N))
    st = blur(st, 1.2, wrap=True)
    # stretch vertically: average many vertically-shifted copies (wraps -> tileable)
    acc = np.zeros((N, N))
    for k in range(0, 120, 4):
        acc += np.roll(st, k, axis=0)
    acc /= acc.std()
    cv.layer(hexc("#1d1812"), sstep(1.0, 2.6, acc) * 0.22)
    # torn old poster remnants: drawn on a 3x canvas then folded (tileable)
    big_c = Canvas(N * 3, N * 3)
    cols = ["#d8cfb8", "#c9b48a", "#b8c4c9", "#d9a9a0", "#e2dcc6"]
    for _ in range(6):
        x, y = rng.uniform(N, 2 * N), rng.uniform(N, 2 * N)
        w, h = rng.uniform(70, 160), rng.uniform(90, 210)
        im = Image.new("L", (int(w) + 40, int(h) + 40), 0)
        ImageDraw.Draw(im).rectangle([20, 20, 20 + w, 20 + h], fill=255)
        im = im.rotate(rng.uniform(-8, 8), resample=Image.BICUBIC)
        a = np.asarray(im, dtype=np.float64) / 255.0
        ph, pw = a.shape
        # torn: erase with noisy threshold
        tear = fnoise(ph, pw, 9, rng, octaves=4)
        a = a * sstep(0.42, 0.5, tear + rng.uniform(-0.05, 0.12))
        c = hexc(cols[rng.integers(0, len(cols))])
        # faded print: a few stripes/blocks in darker tone
        print_ = np.zeros_like(a)
        print_[int(ph * 0.3):int(ph * 0.42), :] = 1
        print_[int(ph * 0.55):int(ph * 0.6), int(pw * 0.2):int(pw * 0.8)] = 1
        full = np.zeros((N * 3, N * 3))
        fullp = np.zeros((N * 3, N * 3))
        X, Y = int(x - pw / 2), int(y - ph / 2)
        full[Y:Y + ph, X:X + pw] = a
        fullp[Y:Y + ph, X:X + pw] = print_ * a
        alpha = rng.uniform(0.25, 0.45)
        big_c.layer(c, full * alpha)
        big_c.layer(c * 0.55, fullp * alpha * 0.8)
    # fold 3x3 -> 1 (alpha over, same order)
    for by in range(3):
        for bx in range(3):
            sl = (slice(by * N, (by + 1) * N), slice(bx * N, (bx + 1) * N))
            a = big_c.a[sl]
            if a.max() <= 0:
                continue
            rgb = big_c.c[sl] / np.maximum(a[..., None], 1e-4)
            cv.layer(rgb, a)
    # fine grit
    grit = (rng.random((N, N)) < 0.02).astype(np.float64)
    cv.layer(hexc("#14110d"), blur(grit, 0.5, wrap=True) * 0.5)
    return cv.image(fit=False)


# --------------------------------------------------------------------------- output


def save(img: Image.Image, name: str):
    path = OUT / name
    img.save(path, optimize=True)
    if path.stat().st_size > 700_000:
        # palette PNG with alpha keeps the size sane; noise-heavy art survives 256 colours + dither
        q = img.quantize(256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.FLOYDSTEINBERG)
        q.save(path, optimize=True)
    print(f"{name:20s} {img.size[0]}x{img.size[1]}  {path.stat().st_size / 1024:7.0f} KB", flush=True)


def contact_sheet(names):
    imgs = [(n, Image.open(OUT / n).convert("RGBA")) for n in names]
    cell_w, pad, cols = 512, 16, 4
    rows = []
    row, rw = [], 0
    for n, im in imgs:
        s = cell_w / im.width if im.width >= im.height else 256 / im.height
        s = min(s, 1.0) if im.width <= 512 else s
        t = im.resize((max(1, int(im.width * s)), max(1, int(im.height * s))), Image.LANCZOS)
        if len(row) == cols:
            rows.append(row)
            row = []
        row.append((n, t))
    if row:
        rows.append(row)
    W = cols * (cell_w + pad) + pad
    Hs = [max(t.height for _, t in r) + pad + 18 for r in rows]
    sheet = Image.new("RGBA", (W, sum(Hs) + pad), (0, 0, 0, 255))
    # concrete-grey background with a checker hint so alpha is visible
    bg = np.full((sheet.height, W, 3), 128.0)
    yy, xx = np.mgrid[0:sheet.height, 0:W]
    bg += ((xx // 32 + yy // 32) % 2 * 18 - 9)[..., None]
    sheet = Image.fromarray(bg.astype(np.uint8), "RGB").convert("RGBA")
    d = ImageDraw.Draw(sheet)
    y = pad
    for r, hh in zip(rows, Hs):
        x = pad
        for n, t in r:
            sheet.alpha_composite(t, (x, y))
            d.text((x, y + hh - pad - 14), n, fill=(255, 255, 255, 255))
            x += cell_w + pad
        y += hh
    (OUT.parent.parent / "build").mkdir(exist_ok=True)
    sheet.convert("RGB").save(OUT.parent.parent / "build" / "graffiti_contact.png", optimize=True)


def main(argv):
    OUT.mkdir(parents=True, exist_ok=True)
    jobs = {}
    for i in range(len(TAGS)):
        jobs[f"tag_{i:02d}"] = (lambda i=i: make_tag(i))
    for i in range(4):
        jobs[f"piece_{i:02d}"] = (lambda i=i: make_piece(i))
    jobs["logo_ula"] = make_logo
    for i in range(4):
        jobs[f"stencil_{i:02d}"] = (lambda i=i: make_stencil(i))
    jobs["spot_marker"] = make_spot_marker
    jobs["ui_brush"] = make_ui_brush
    jobs["wall_grime"] = make_wall_grime
    want = [a for a in argv if not a.startswith("-")]
    for name, fn in jobs.items():
        if want and not any(name.startswith(w) or w == name for w in want):
            continue
        save(fn(), name + ".png")
    contact_sheet([n + ".png" for n in jobs if (OUT / (n + ".png")).exists()])
    total = sum(p.stat().st_size for p in OUT.glob("*.png") if not p.name.startswith("_"))
    print(f"total {total / 1e6:.2f} MB")


if __name__ == "__main__":
    main(sys.argv[1:])
