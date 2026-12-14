"""Neon Brass look-dev (#49): cut the seven signs out of docs/concept/neon_signs.jpg as RGBA PNGs.
Local processing only (Pillow, NumPy, SciPy).
Usage: python cut_signs.py <repo root> <out dir>; copy sign_*.png to game/assets/props/neon_brass_concept/.
The sign panel is the largest blob left after a morphological opening (which drops the thin
bracket bars, chains and cables); alpha is that blob with holes filled, plus the soft glow
around the neon tubes. contact.png shows the cutouts over grey to check the edges."""
import sys, numpy as np
from PIL import Image
from scipy import ndimage as ndi
R, OUT = sys.argv[1], sys.argv[2]
im = np.asarray(Image.open(f"{R}/docs/concept/neon_signs.jpg").convert("RGB")).astype(np.float32) / 255.0
# name: (x0, y0, x1, y1, neon?)  search boxes, a little larger than each panel
SIGNS = {
    "gearworks": (100, 110, 520, 310, True),
    "steam_baths": (640, 105, 975, 395, True),
    "brass_and_sons": (1080, 100, 1560, 295, False),
    "noodles": (118, 365, 545, 520, True),
    "telegraph": (1085, 385, 1550, 545, True),
    "boilers": (112, 580, 505, 805, False),
    "oil_24h": (598, 558, 1045, 795, True),
}
bg = np.median(im.reshape(-1, 3), 0)
dist = np.abs(im - bg).max(2)
sheet = []
for name, (x0, y0, x1, y1, neon) in SIGNS.items():
    c = im[y0:y1, x0:x1]; d = dist[y0:y1, x0:x1]
    solid = d > 0.055
    if not neon:
        # painted plates have dark iron edges close to the background: lower key, close gaps
        solid = ndi.binary_closing(np.pad(d > 0.022, 12), np.ones((13, 13), bool))[12:-12, 12:-12]
    core = ndi.binary_opening(solid, np.ones((23, 23), bool))
    lab, n = ndi.label(core)
    if n > 1:
        sizes = ndi.sum(core, lab, range(1, n + 1)); core = lab == (1 + int(np.argmax(sizes)))
    panel = ndi.binary_fill_holes(ndi.binary_dilation(core, iterations=3) & (solid | core))
    panel = ndi.binary_fill_holes(ndi.binary_opening(panel, np.ones((9, 9), bool)))
    if not neon:
        # drop the chain, bracket and cable stubs: nothing narrower than 61 px or flatter than 21 px
        panel = ndi.binary_opening(panel, np.ones((1, 61), bool))
        panel = ndi.binary_opening(panel, np.ones((21, 1), bool))
    a = ndi.gaussian_filter(panel.astype(np.float32), 0.8)
    if neon:
        # keep the glow that spills past the panel edge, only near the panel
        near = ndi.gaussian_filter(ndi.binary_dilation(panel, iterations=14).astype(np.float32), 4)
        sat = c.max(2) - c.min(2)
        a = np.maximum(a, np.clip((sat - 0.10) / 0.35, 0, 1) * near)
    ys, xs = np.where(a > 0.02)
    ya, yb, xa, xb = max(ys.min() - 2, 0), ys.max() + 3, max(xs.min() - 2, 0), xs.max() + 3
    rgba = np.dstack([c, a])[ya:yb, xa:xb]
    out = Image.fromarray((np.clip(rgba, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA")
    out.save(f"{OUT}/sign_{name}.png", optimize=True)
    print(name, out.size)
    sheet.append(out)
W = max(s.width for s in sheet) + 20
con = Image.new("RGB", (W * 2, sum(s.height + 20 for s in sheet[::2]) + 300), (110, 90, 120))
y = [10, 10]
for i, s in enumerate(sheet):
    k = i % 2
    con.paste(s, (10 + k * W, y[k]), s); y[k] += s.height + 20
con.save(f"{OUT}/contact.png")
