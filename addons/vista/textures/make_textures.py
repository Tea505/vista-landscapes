"""Vista Landscapes ground textures, second generation.

Each texture is built the way the ground itself is: stones, leaves, blades and clods are
laid down one over another into a height field, and the colour, shading and normal map all
come from that one surface. Everything wraps, so the textures tile.

Albedo PNG: RGB colour, A = height (for blending, the shade in the gaps, and parallax).
Normal PNG: OpenGL-style tangent normal, worked out from the height in metres.

usage: python3 gen_textures2.py <out dir> [name ...]
"""
import sys, os
import numpy as np
from PIL import Image
from scipy import ndimage as ndi

N = 1024
OUT = sys.argv[1]
ONLY = sys.argv[2:]
os.makedirs(OUT, exist_ok=True)


def spectral(beta, seed, lo=1.0, hi=None, aniso=1.0):
    r = np.random.default_rng(seed)
    fy = np.fft.fftfreq(N)[:, None] * N
    fx = np.fft.rfftfreq(N)[None, :] * N
    f = np.sqrt((fx * aniso) ** 2 + fy ** 2)
    amp = np.where(f >= lo, 1.0 / np.maximum(f, 1e-6) ** (beta / 2.0), 0.0)
    if hi is not None:
        amp = amp * np.exp(-((f / hi) ** 2))
    img = np.fft.irfft2(amp * np.exp(1j * r.uniform(0, 2 * np.pi, amp.shape)), s=(N, N))
    img -= img.mean()
    return (img / (img.std() + 1e-9)).astype(np.float32)


def n01(a):
    a = a - a.min()
    return a / (a.max() + 1e-9)


def blur(a, s):
    return ndi.gaussian_filter(a, s, mode="wrap")


def warp(a, seed, amount, scale_beta=3.0):
    """Bends an image by a smooth random field, so straight things stop being straight."""
    dx = spectral(scale_beta, seed, hi=12) * amount
    dy = spectral(scale_beta, seed + 1, hi=12) * amount
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    return ndi.map_coordinates(a, [(yy + dy) % N, (xx + dx) % N], order=1, mode="wrap")


def pal(colours, r, jitter=0.05):
    c = np.array(colours[r.integers(len(colours))], np.float32) / 255.0
    return np.clip(c * (1.0 + r.normal(0, jitter)) + r.normal(0, jitter * 0.12, 3), 0, 1)


class Surface:
    """A height field in metres with a colour for every point; things are laid on it and
    the highest wins."""

    def __init__(self, tile_m, base_h, base_rgb):
        self.tile = tile_m
        self.px = tile_m / N                       # metres per pixel
        self.h = base_h.astype(np.float32).copy()
        self.c = base_rgb.astype(np.float32).copy()

    def lay(self, cx, cy, rx, ry, ang, z, colour, kind="stone", rise=None, shade=0.0, seed=0):
        """One object: centre and radii in pixels, base height z and rise in metres."""
        R = int(np.ceil(max(rx, ry))) + 2
        ys = np.arange(int(cy) - R, int(cy) + R + 1)
        xs = np.arange(int(cx) - R, int(cx) + R + 1)
        X, Y = np.meshgrid(xs - cx, ys - cy)
        ca, sa = np.cos(ang), np.sin(ang)
        u = (X * ca + Y * sa) / rx
        v = (-X * sa + Y * ca) / ry
        if rise is None:
            rise = min(rx, ry) * self.px * 0.9
        if kind == "stone":
            d2 = u * u + v * v
            m = d2 < 1.0
            prof = np.sqrt(np.clip(1.0 - d2, 0, 1)) ** 0.75
            hh = z + rise * prof
            tone = 1.0 + shade * (prof - 0.6)
        elif kind == "leaf":
            w = np.sin(np.pi * np.clip((u + 1.0) * 0.5, 0, 1)) ** 0.75
            m = (np.abs(v) < w) & (np.abs(u) < 1.0)
            hh = z + rise * (0.35 + 0.65 * np.clip(1.0 - (v / np.maximum(w, 1e-3)) ** 2, 0, 1) * (0.6 + 0.4 * u))
            rib = np.exp(-(v * ry / 0.9) ** 2)
            vein = np.exp(-((np.abs(v) * ry - np.abs((u * rx) % 5.0 - 2.5) * 0.9) / 0.8) ** 2) * 0.35
            tone = 1.0 - 0.22 * rib - 0.1 * vein + shade * u * 0.5
        else:   # blade / stick: thin, tapering to the tip
            t = np.clip((u + 1.0) * 0.5, 0, 1)
            w = (1.0 - t) ** 0.6 if kind == "blade" else np.ones_like(t)
            m = (np.abs(v) < w) & (np.abs(u) < 1.0)
            hh = z + rise * (0.3 + 0.7 * t if kind == "blade" else np.sqrt(np.clip(1.0 - v * v, 0, 1)))
            tone = 1.0 + shade * (t - 0.5) - 0.15 * np.abs(v)
        iy = ys % N
        ix = xs % N
        cur = self.h[np.ix_(iy, ix)]
        upd = m & (hh > cur)
        if not upd.any():
            return
        self.h[np.ix_(iy, ix)] = np.where(upd, hh, cur)
        cc = self.c[np.ix_(iy, ix)]
        self.c[np.ix_(iy, ix)] = np.where(upd[..., None], np.clip(colour[None, None, :] * tone[..., None], 0, 1), cc)

    def finish(self, name, mean, spread, gap_shade=0.45, grain=0.035, seed=1, normal_gain=1.0):
        h = self.h
        # shade gathered in the gaps: darker where the surface lies below its surroundings
        wide = blur(h, 0.012 / self.px)
        low = np.clip((wide - h) / (h.std() + 1e-6), 0, 2.5) / 2.5
        rgb = self.c * (1.0 - gap_shade * low[..., None])
        rgb *= (1.0 + spectral(0.6, seed + 77)[..., None] * grain)          # fine grain
        rgb *= (1.0 + spectral(3.0, seed + 78, hi=6)[..., None] * 0.05)       # broad drift of tone
        a = np.clip(mean + (h - h.mean()) / (h.std() + 1e-9) * spread, 0, 1)
        out = np.dstack([np.clip(rgb, 0, 1), a[..., None]])
        Image.fromarray((out * 255 + 0.5).astype(np.uint8), "RGBA").save(f"{OUT}/{name}_albedo.webp", lossless=True, quality=100, method=6, exact=True)
        gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / (2 * self.px) * normal_gain
        gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / (2 * self.px) * normal_gain
        l = np.sqrt(gx * gx + gy * gy + 1.0)
        nrm = np.dstack([-gx / l, gy / l, 1.0 / l]) * 0.5 + 0.5
        nrm[..., 2] = 1.0     # (the ground shader reads only x and y: a flat blue channel packs to nothing)
        Image.fromarray((nrm * 255 + 0.5).astype(np.uint8), "RGB").save(f"{OUT}/{name}_normal.webp", lossless=True, quality=100, method=6, exact=True)
        print("saved", name, "mean colour", (rgb.reshape(-1, 3).mean(0) * 255).round(), "height alpha mean %.2f" % a.mean())


def flat(c):
    return np.ones((N, N, 3), np.float32) * (np.array(c, np.float32) / 255.0)[None, None, :]


def soil(seed, dark, light, tile):
    """Bare earth: crumbs and clods at every size."""
    px = tile / N
    h = spectral(2.6, seed, hi=40) * 0.006 + spectral(1.6, seed + 1, lo=12) * 0.0025 + spectral(0.8, seed + 2, lo=60) * 0.0012
    t = n01(spectral(2.2, seed + 3, hi=30))
    rgb = flat(dark) * (1 - t[..., None]) + flat(light) * t[..., None]
    return h.astype(np.float32), rgb


# ----------------------------------------------------------------------------- gravel
def gravel():
    tile = 2.6
    r = np.random.default_rng(11)
    h0, c0 = soil(100, (58, 48, 40), (92, 80, 66), tile)
    s = Surface(tile, h0, c0)
    stones = [(128, 126, 122), (150, 146, 138), (104, 100, 96), (134, 118, 100), (112, 96, 82), (168, 162, 150), (88, 86, 86), (146, 128, 112)]
    px = s.px
    # big ones first and low, then smaller ones filling in over them
    for size_m, count, z in [(0.055, 420, 0.0), (0.032, 1500, 0.004), (0.018, 5200, 0.007), (0.009, 9000, 0.008)]:
        for i in range(count):
            rad = size_m * r.uniform(0.6, 1.25) / px
            asp = r.uniform(0.55, 1.0)
            s.lay(r.uniform(0, N), r.uniform(0, N), rad, rad * asp, r.uniform(0, np.pi), z + r.uniform(0, 0.004),
                  pal(stones, r, 0.07), "stone", rise=rad * asp * px * r.uniform(0.55, 0.95), shade=0.35)
    s.c *= (1.0 + spectral(1.0, 12, lo=40)[..., None] * 0.07)      # mineral speckle on the stones
    s.finish("gravel", 0.72, 0.19, gap_shade=0.55, seed=11)


# ----------------------------------------------------------------------------- forest floor
def forest_floor():
    tile = 3.2
    r = np.random.default_rng(21)
    h0, c0 = soil(200, (38, 28, 20), (62, 46, 32), tile)
    s = Surface(tile, h0, c0)
    px = s.px
    leaves = [(92, 66, 42), (80, 58, 38), (102, 78, 48), (72, 54, 40), (112, 90, 58), (88, 74, 52), (62, 48, 38), (98, 76, 56), (78, 62, 46)]
    # needles and crumbs of bark between the leaves
    for i in range(9000):
        ln = r.uniform(0.012, 0.03) / px
        s.lay(r.uniform(0, N), r.uniform(0, N), ln, 0.0012 / px + 0.6, r.uniform(0, np.pi), r.uniform(0.002, 0.006),
              pal([(96, 70, 44), (70, 52, 34), (120, 92, 58)], r, 0.08), "stick", rise=0.0015)
    for layer in range(3):
        for i in range(2300):
            ln = r.uniform(0.03, 0.062) / px
            s.lay(r.uniform(0, N), r.uniform(0, N), ln, ln * r.uniform(0.42, 0.62), r.uniform(0, 2 * np.pi), 0.004 + layer * 0.004 + r.uniform(0, 0.004),
                  pal(leaves, r, 0.1), "leaf", rise=r.uniform(0.003, 0.008), shade=r.uniform(-0.2, 0.2))
    # twigs lying over everything
    for i in range(170):
        ln = r.uniform(0.07, 0.24) / px
        s.lay(r.uniform(0, N), r.uniform(0, N), ln, r.uniform(0.003, 0.008) / px, r.uniform(0, np.pi), 0.014 + r.uniform(0, 0.006),
              pal([(74, 56, 40), (98, 80, 62), (58, 44, 34)], r, 0.06), "stick", rise=0.008)
    # a little moss in patches
    moss = np.clip(spectral(2.6, 23, hi=10) - 1.15, 0, 1)[..., None] * 0.55
    s.c = s.c * (1 - moss) + flat((62, 84, 34)) * moss * (0.8 + 0.4 * n01(spectral(1.0, 24, lo=30))[..., None])
    s.finish("forest_floor", 0.58, 0.2, gap_shade=0.5, seed=21)


# ----------------------------------------------------------------------------- grass ground
def grass():
    tile = 3.0
    r = np.random.default_rng(31)
    h0, c0 = soil(300, (42, 38, 22), (66, 58, 34), tile)
    s = Surface(tile, h0, c0)
    px = s.px
    greens = [(62, 92, 30), (74, 104, 34), (52, 80, 26), (86, 112, 42), (68, 96, 36), (96, 116, 50), (58, 86, 34)]
    straw = [(132, 124, 70), (116, 108, 60), (150, 138, 84)]
    # a turf of short blades, lying every way, some dead
    patch = n01(spectral(2.4, 32, hi=14))
    for i in range(52000):
        x, y = r.uniform(0, N), r.uniform(0, N)
        dead = r.uniform() < 0.07 + 0.1 * patch[int(y) % N, int(x) % N]
        ln = r.uniform(0.018, 0.05) / px
        s.lay(x, y, ln, r.uniform(0.0014, 0.0032) / px, r.uniform(0, 2 * np.pi), r.uniform(0.0, 0.012),
              pal(straw if dead else greens, r, 0.1), "blade", rise=r.uniform(0.004, 0.014), shade=0.5)
    # small leaves of clover and plantain among the blades
    for i in range(1500):
        ln = r.uniform(0.008, 0.016) / px
        s.lay(r.uniform(0, N), r.uniform(0, N), ln, ln * r.uniform(0.7, 1.0), r.uniform(0, 2 * np.pi), r.uniform(0.008, 0.016),
              pal([(58, 100, 38), (70, 112, 46)], r, 0.08), "stone", rise=0.002, shade=0.2)
    s.finish("grass", 0.47, 0.13, gap_shade=0.5, grain=0.03, seed=31)


# ----------------------------------------------------------------------------- dirt
def dirt():
    tile = 3.5
    r = np.random.default_rng(41)
    h0, c0 = soil(400, (74, 54, 38), (116, 90, 64), tile)
    # clods: lumps where two noises agree
    lumps = np.clip(spectral(1.9, 42, lo=8, hi=60), -1, 2.5) * 0.007 + np.clip(spectral(1.5, 44, lo=25, hi=110), -0.5, 2.5) * 0.003
    h0 = h0 + lumps.astype(np.float32)
    damp = np.clip(spectral(2.8, 43, hi=8) * 0.5 + 0.4, 0, 1)[..., None]
    c0 = c0 * (0.82 + 0.18 * damp)
    s = Surface(tile, h0, c0)
    px = s.px
    for size_m, count in [(0.02, 60), (0.01, 380), (0.005, 1500)]:
        for i in range(count):
            rad = size_m * r.uniform(0.6, 1.3) / px
            s.lay(r.uniform(0, N), r.uniform(0, N), rad, rad * r.uniform(0.6, 1.0), r.uniform(0, np.pi), r.uniform(-0.004, 0.003),
                  pal([(118, 104, 88), (100, 86, 72), (132, 116, 98), (88, 72, 58)], r, 0.07), "stone", rise=rad * px * 0.8, shade=0.3)
    # bits of root and dead stem
    for i in range(260):
        ln = r.uniform(0.02, 0.07) / px
        s.lay(r.uniform(0, N), r.uniform(0, N), ln, 0.002 / px, r.uniform(0, np.pi), 0.004, pal([(150, 128, 92), (96, 74, 52)], r), "stick", rise=0.002)
    s.finish("dirt", 0.3, 0.1, gap_shade=0.45, grain=0.05, seed=41)


# ----------------------------------------------------------------------------- sand
def sand():
    tile = 4.5
    r = np.random.default_rng(51)
    h = spectral(3.0, 500, hi=10) * 0.006 + spectral(1.4, 501, lo=30) * 0.0009 + spectral(0.4, 502, lo=120) * 0.0005
    t = n01(spectral(2.4, 503, hi=20))[..., None]
    c = flat((196, 176, 136)) * (1 - t) + flat((214, 196, 158)) * t
    # grains of other minerals, light and dark
    g = spectral(0.2, 504, lo=150)
    c = c * (1.0 + np.clip(g, -2.5, 2.5)[..., None] * 0.045)
    dark = (g > 2.2)[..., None]
    c = np.where(dark, c * 0.62, c)
    s = Surface(tile, h, c)
    px = s.px
    for i in range(420):
        rad = r.uniform(0.003, 0.009) / px
        s.lay(r.uniform(0, N), r.uniform(0, N), rad, rad * r.uniform(0.6, 1.0), r.uniform(0, np.pi), -0.001,
              pal([(226, 214, 196), (150, 136, 118), (120, 104, 92), (236, 228, 212)], r, 0.05), "stone", rise=rad * px * 0.7, shade=0.25)
    s.finish("sand", 0.54, 0.11, gap_shade=0.22, grain=0.02, seed=51)


# ----------------------------------------------------------------------------- snow
def snow():
    tile = 7.0
    h = spectral(3.4, 600, hi=7) * 0.03 + spectral(2.2, 601, lo=6, hi=40) * 0.006 + spectral(0.6, 602, lo=90) * 0.0008
    # wind crust: fine ridges running one way
    crust = spectral(2.0, 603, lo=10, aniso=5.0)
    h = h + np.clip(crust, 0, 3) * 0.0025
    low = n01(-blur(h, 14))[..., None]
    c = flat((238, 242, 248)) * (1 - low * 0.5) + flat((214, 226, 242)) * low * 0.5
    spark = (spectral(0.1, 604, lo=200) > 2.6)[..., None]
    c = np.where(spark, np.minimum(c * 1.06, 1.0), c)
    s = Surface(tile, h.astype(np.float32), c)
    s.finish("snow", 0.5, 0.12, gap_shade=0.12, grain=0.012, seed=61, normal_gain=0.8)


# ----------------------------------------------------------------------------- dry soil
def dry_soil():
    tile = 5.0
    r = np.random.default_rng(71)
    px = tile / N
    # plates of dried mud: cells of scattered points, their edges bent by a slow warp
    pts = r.uniform(0, N, (260, 2))
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    xx = xx + spectral(3.0, 700, hi=14) * 9.0
    yy = yy + spectral(3.0, 701, hi=14) * 9.0
    d1 = np.full((N, N), 1e9, np.float32)
    d2 = np.full((N, N), 1e9, np.float32)
    idx = np.zeros((N, N), np.int32)
    for i, (px_, py_) in enumerate(pts):
        dx = np.abs(xx - px_); dx = np.minimum(dx, N - dx)
        dy = np.abs(yy - py_); dy = np.minimum(dy, N - dy)
        d = np.sqrt(dx * dx + dy * dy)
        closer = d < d1
        d2 = np.where(closer, d1, np.minimum(d2, d))
        idx = np.where(closer, i, idx)
        d1 = np.where(closer, d, d1)
    edge = (d2 - d1) * px                                   # metres from the nearest crack
    wide = 0.004 + 0.006 * n01(spectral(2.0, 702, hi=20))   # cracks open more in places
    crack = np.clip(1.0 - edge / wide, 0, 1)
    # second, finer set of hairline cracks inside the plates
    fine = np.abs(spectral(2.0, 703, lo=6, hi=50))
    hair = np.clip(1.0 - fine / 0.06, 0, 1) * (edge > 0.03)
    lip = np.exp(-((edge - 0.012) / 0.012) ** 2)            # plate edges curl up as they dry
    tilt = (r.normal(0, 1, 260)[idx] * 0.0015).astype(np.float32)
    h = -crack ** 0.7 * 0.022 - hair * 0.003 + lip * 0.0035 + tilt + spectral(2.4, 704, hi=40) * 0.0018 + spectral(0.8, 705, lo=50) * 0.0006
    tone = (r.normal(0, 1, 260)[idx] * 0.035).astype(np.float32)
    t = n01(spectral(2.6, 706, hi=10))[..., None]
    c = (flat((170, 119, 79)) * (1 - t) + flat((194, 143, 97)) * t) * (1.0 + tone[..., None])
    c = c * (1.0 - 0.5 * crack[..., None] ** 0.6) * (1.0 - 0.18 * hair[..., None]) * (1.0 + 0.06 * lip[..., None])
    s = Surface(tile, h.astype(np.float32), c)
    for i in range(500):
        rad = r.uniform(0.003, 0.012) / s.px
        s.lay(r.uniform(0, N), r.uniform(0, N), rad, rad * r.uniform(0.6, 1.0), r.uniform(0, np.pi), -0.001,
              pal([(150, 120, 96), (120, 98, 82), (176, 150, 124)], r, 0.06), "stone", rise=rad * s.px * 0.8, shade=0.3)
    s.finish("dry_soil", 0.76, 0.13, gap_shade=0.2, grain=0.03, seed=71)


# ----------------------------------------------------------------------------- rock
def ridged(seed, lo, hi, beta=2.0):
    return (1.0 - np.abs(spectral(beta, seed, lo=lo, hi=hi)) / 1.6).clip(0, 1) ** 2


def joint_set(seed, kx, ky, crossings, width_px, bend, broken=0.45):
    """A family of fractures running one way across the face: nearly parallel, unevenly
    spaced, gently bent, each one starting and stopping. kx, ky are whole numbers so the
    set wraps with the tile."""
    r = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    sgn = (kx * xx + ky * yy) / N + spectral(3.0, seed + 1, hi=7) * bend / N
    g = np.zeros((N, N), np.float32)
    for f in range(1, crossings + 1):
        g += r.normal(0, 1.0) * np.sin(2 * np.pi * f * sgn + r.uniform(0, 2 * np.pi)).astype(np.float32)
    gy, gx = np.gradient(g)
    dist = np.abs(g) / (np.sqrt(gx * gx + gy * gy) + 1e-4)
    keep = n01(spectral(2.4, seed + 2, hi=9)) > broken
    return np.clip(1.0 - dist / width_px, 0, 1) * blur(keep.astype(np.float32), 6.0)


def rock():
    tile = 9.0
    # a weathered face: broad swells, sharp-edged crags at every size, ledges where beds
    # break away, joints that run across it, pits
    swell = spectral(3.0, 800, hi=8) * 0.1
    crag = ridged(820, 2, 12) * 0.09 + ridged(821, 8, 40) * 0.035 + ridged(822, 30, 140) * 0.012
    block = spectral(2.2, 801, lo=3, hi=30)
    ledge = np.round(warp(block, 802, 10.0) * 2.4) / 2.4 * 0.035
    rough = spectral(1.5, 803, lo=14) * 0.008 + spectral(0.8, 804, lo=70) * 0.003
    # three families of joints: the bedding nearly level, and two sets cutting across it
    joint = np.maximum(joint_set(805, 0, 1, 3, 2.6, 70.0, 0.3), joint_set(830, 1, 0, 2, 2.2, 110.0, 0.42))
    joint2 = np.maximum(joint_set(807, 1, 1, 2, 1.3, 60.0, 0.6), joint_set(840, 1, -2, 1, 1.2, 80.0, 0.62))
    pits = np.clip(spectral(1.2, 810, lo=40) - 1.6, 0, 2) * 0.006
    h = swell + crag + ledge + rough - joint * 0.06 - joint2 * 0.02 - pits
    # colour: a grey body in beds of slightly different stone, drifts of warm stain, flecks
    t = n01(spectral(2.6, 811, hi=10))[..., None]
    u = n01(spectral(2.0, 812, lo=4, hi=50))[..., None]
    c = flat((112, 108, 102)) * (1 - t) + flat((150, 143, 131)) * t
    c = c * (0.87 + 0.26 * u)
    beds = n01(np.round(warp(block, 802, 10.0) * 2.4))[..., None]
    c = c * (0.9 + 0.2 * beds)
    warm = np.clip(spectral(2.8, 813, hi=9) - 0.5, 0, 1.5)[..., None] / 1.5
    c = c * (1 - warm * 0.32) + flat((152, 124, 94)) * warm * 0.32
    fleck = spectral(0.3, 814, lo=120)
    c = c * (1.0 + np.clip(fleck, -2.5, 2.5)[..., None] * 0.06)
    c = np.where((fleck > 2.3)[..., None], c * 1.2, c)
    c = np.where((fleck < -2.3)[..., None], c * 0.68, c)
    # the faces of crags catch more weather than their hollows
    exposed = n01(crag)[..., None]
    c = c * (0.9 + 0.18 * exposed)
    dark = np.clip(joint * 0.8 + joint2 * 0.5, 0, 1)[..., None]
    c = c * (1.0 - 0.5 * dark)
    seep = blur(joint, 6.0)[..., None]
    c = c * (1.0 - 0.25 * np.clip(seep * 2.5, 0, 1))
    lichen = np.clip(warp(spectral(1.8, 815, lo=6, hi=70), 816, 5.0) - 1.75, 0, 1)[..., None]
    c = c * (1 - lichen * 0.6) + flat((164, 166, 138)) * lichen * 0.6
    s = Surface(tile, h.astype(np.float32), c)
    s.finish("rock", 0.74, 0.15, gap_shade=0.5, grain=0.04, seed=81, normal_gain=0.6)


ALL = {"gravel": gravel, "forest_floor": forest_floor, "grass": grass, "dirt": dirt, "sand": sand, "snow": snow,
       "dry_soil": dry_soil, "rock": rock}
for name, fn in ALL.items():
    if not ONLY or name in ONLY:
        fn()
