"""Neon Brass look-dev (#49): turn docs/concept/ground_cobble.jpg and ground_road.jpg into tiling
detail maps. Local processing only (Pillow, NumPy, SciPy).
Usage: python ground_tiles.py <repo root> <out dir>; copy ground_*.jpg to
game/assets/terrain/neon_brass_concept/. The *_mosaic.png files are 3x3 repeats to check the loop."""
import sys, numpy as np
from PIL import Image
from scipy import ndimage as ndi
R, OUT = sys.argv[1], sys.argv[2]
def load(n): return np.asarray(Image.open(f"{R}/docs/concept/{n}").convert("RGB")).astype(np.float32) / 255.0
def save(a, p, size=None, q=90):
    im = Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8))
    if size: im = im.resize((size, size), Image.LANCZOS)
    im.save(p, quality=q)
def feather(mask, r): return np.clip(ndi.gaussian_filter(mask.astype(np.float32), r), 0, 1)[..., None]
def period(g, axis, lo=180, hi=330):
    p = g.mean(axis=1 - axis); p = p - ndi.uniform_filter1d(p, 400)
    ac = np.correlate(p, p, "full")[len(p) - 1:]
    return lo + int(np.argmax(ac[lo:hi]))
def seamless(a, L):
    """crop to LxL, cross-fading the (size-L) overlap back over the start on both axes"""
    for ax in (0, 1):
        n = a.shape[ax]; ov = n - L
        w = np.linspace(0, 1, ov, dtype=np.float32)
        w = w * w * (3 - 2 * w)
        sh = [1, 1, 1]; sh[ax] = ov; w = w.reshape(sh)
        a = np.moveaxis(a, ax, 0); wm = np.moveaxis(w, ax, 0)
        head = a[:ov] * wm + a[L:L + ov] * (1 - wm)
        a = np.concatenate([head, a[ov:L]], 0)
        a = np.moveaxis(a, 0, ax)
    return a
def flatten(a, sigma, k=1.0):
    """remove the low-frequency lighting so the repeat has no bright or dark spot (wraps)"""
    lum = a.mean(2)
    low = ndi.gaussian_filter(lum, sigma, mode="wrap")
    g = (lum.mean() / np.maximum(low, 1e-3)) ** k
    return a * g[..., None]
def detail_map(a, contrast, hi=1.0, lo=1.0):
    """The shader uses these as a multiplier around the street colour, so store them as a
    mid-grey detail map: per-channel mean removed (in linear light), contrast eased."""
    lin = np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)
    ratio = (lin / lin.reshape(-1, 3).mean(0)) ** contrast
    # hi / lo < 1 flatten what is above / below the mean: no domed highlight, shallower grout
    ratio = np.where(ratio > 1, 1 + (ratio - 1) * hi, 1 - (1 - ratio) * lo)
    lin = np.clip(ratio * 0.18, 0, 1)
    return np.where(lin <= 0.0031308, lin * 12.92, 1.055 * lin ** (1 / 2.4) - 0.055)
def mosaic(a, p):
    s = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).resize((512, 512), Image.LANCZOS)
    m = Image.new("RGB", (1536, 1536))
    for y in range(3):
        for x in range(3): m.paste(s, (x * 512, y * 512))
    m.save(p)

# ---- cobble: replace the brass grate with setts from two rows below, then loop on the sett grid
c = load("ground_cobble.jpg")
g = c.mean(2)
px, py = period(g, 1), period(g, 0)
print("cobble period", px, py)
m = np.zeros(g.shape, bool); m[300:930, 1110:2048] = True
f = feather(m, 14)
src = np.roll(c, (-2 * py, 3 * px), (0, 1))   # setts from 2 rows down, 3 columns left
c = c * (1 - f) + src * f
save(c, f"{OUT}/cobble_healed.png")
L = 7 * round((px + py) / 2)
c = seamless(c, L) if L < 2048 else c
c = flatten(c, 220, 0.8)
# worn setts, not a studded mat: soften, ease the contrast, take the dome highlights down
# to a quarter and the grout to two thirds of its depth
c = ndi.gaussian_filter(c, (1.6, 1.6, 0))
c = detail_map(c, 0.6, hi=0.25, lo=0.65)
save(c, f"{OUT}/ground_cobble.jpg", 1024)
mosaic(c, f"{OUT}/cobble_mosaic.png")

# ---- road: drop the painted lane marks, tram rails and manhole (the shader draws its own),
# keep the wet streaked asphalt and its cracks
r = load("ground_road.jpg")
def heal_cols(a, x0, x1, shift, fr=10):
    m = np.zeros(a.shape[:2], bool); m[:, x0:x1] = True
    f = feather(m, fr)
    return a * (1 - f) + np.roll(a, shift, 1) * f
r = r[:, 48:2000]                       # edge lane marks
W = r.shape[1]
for x0, x1, sh in ((930, 1040, 170),):  # centre dashes
    r = heal_cols(r, x0, x1, sh)
for cx in (285, 688, 1250, 1655):       # rails (after the 48 px crop)
    r = heal_cols(r, cx - 52, cx + 52, 130 if cx < 1000 else -130, 8)
yy, xx = np.mgrid[0:r.shape[0], 0:W]
# even out the exposure first so the patch that replaces the manhole matches its surround
lum = r.mean(2); low = ndi.gaussian_filter(lum, 90)
r = r * (lum.mean() / np.maximum(low, 1e-3))[..., None]
m = (xx - 975) ** 2 + (yy - 1035) ** 2 < 255 ** 2
f = feather(m, 30)
r = r * (1 - f) + np.roll(r, (0, 520), (0, 1)) * f
save(r, f"{OUT}/road_healed.png")
r = r[:1952]
r = seamless(r, 1952 - 256)
r = flatten(r, 200, 0.9)
r = detail_map(r, 0.55)
save(r, f"{OUT}/ground_road.jpg", 1024)
mosaic(r, f"{OUT}/road_mosaic.png")
