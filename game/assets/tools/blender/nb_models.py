"""Neon Brass bespoke models (#49): faction buildings, the brass node and the two tanks.

Run from the repo root:
    blender -b --python game/assets/tools/blender/nb_models.py -- [--only=a,b] [--out=<dir>]
                                                                  [--sheet=<dir>] [--no-export]
Writes game/assets/models/neon_brass/<name>.glb and prints / saves per-model stats
(triangles, bounds, markers, the manifest `fit` value) to nb_models.stats.json next to this
script. --sheet also renders two Workbench views of every model (contact sheets).

Conventions (see nb_kit.py): Godot coordinates, 1 unit = 1 tile, base at y = 0, the street
side of a building is +z (toward the camera), vehicles face +x. Models are authored about
their own origin; the manifest entries use "center": false so the origin is kept.

Material names are the contract with render/models.gd (`team`, `team_glow`, `emit` in
art_manifest.json): `team` = team-colour neon, `glass` = dark glass lit in the team colour,
`glow` / `crystal` = fixed warm light. Every other material keeps the colour set here.
Marker empties: `Vent*` = steam vents on buildings, `Muzzle` = tank barrel tip.
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

import nb_kit  # noqa: E402
from nb_kit import Model, xf  # noqa: E402

# name: (sRGB hex, roughness, metallic[, emission strength])
PALETTE = {
    # shared
    "iron": ("#2c2e35", 0.6, 0.3),
    "team": ("#26f2ff", 0.3, 0.0, 1.3),
    "glow": ("#ffb45a", 0.3, 0.0, 1.4),
    "glass": ("#0c1018", 0.2, 0.1),
    # hackers: scavenged copper, patched plate, brick
    "brick": ("#93583f", 0.85, 0.0),
    "copper": ("#e08a40", 0.45, 0.2),
    "plate": ("#737c80", 0.6, 0.25),
    "rust": ("#8c5a3c", 0.75, 0.2),
    "tin": ("#b0b8ba", 0.5, 0.3),
    # suits: dark stone, steel, brass inlay
    "marble": ("#363946", 0.4, 0.2),
    "steel": ("#8b93a2", 0.4, 0.4),
    "gold": ("#ffb040", 0.4, 0.2),
    # brass node
    "rock": ("#5e5248", 0.85, 0.0),
    "ore": ("#d39c40", 0.35, 0.5),
    "teampaint": ("#1b8f9c", 0.6, 0.0),
    "crystal": ("#ffa933", 0.3, 0.0, 1.6),
}
# Workbench has no emission: brighter viewport colours for the contact sheets only.
SHEET = {"team": "#26f2ff", "glow": "#ffc070", "glass": "#17485a", "crystal": "#ffc24a"}

FOOTPRINT = {"hq": 4.0, "barracks": 3.0, "factory": 3.0}


# ====================================================================== hackers
def hq_hackers():
    """Signal Den: a squatted brick telegraph exchange under a lattice mast and dishes."""
    m = Model("hq_hackers", PALETTE)
    W, D, H = 2.7, 2.4, 1.15
    cz = -0.15
    m.box((W, H, D), (0, 0, cz), "brick", base=True, bevel=0.04)
    m.box((W + 0.1, 0.14, D + 0.1), (0, 0, cz), "iron", base=True)                  # footing
    m.box((W + 0.16, 0.1, D + 0.16), (0, H, cz), "copper", base=True, bevel=0.025)  # cornice
    m.box((W - 0.12, 0.05, D - 0.12), (0, H + 0.1, cz), "iron", base=True)          # roof deck
    ry = H + 0.15
    fz = cz + D * 0.5
    # neon under the cornice: front and both sides
    m.box((W + 0.1, 0.06, 0.06), (0, H + 0.12, fz + 0.03), "team")
    for sx in (-1, 1):
        m.box((0.06, 0.06, D + 0.1), (sx * (W * 0.5 + 0.03), H + 0.12, cz), "team")
    # front: door, warm windows, steps
    m.box((0.46, 0.7, 0.06), (-0.2, 0.14, fz + 0.02), "iron", base=True)
    m.box((0.34, 0.2, 0.07), (-0.2, 0.6, fz + 0.03), "glow", base=True)
    m.box((0.7, 0.1, 0.3), (-0.2, 0.0, fz + 0.15), "iron", base=True)
    for x in (-1.0, 0.5, 1.0):
        m.box((0.3, 0.42, 0.06), (x, 0.5, fz + 0.01), "glow", base=True)
        m.box((0.38, 0.05, 0.1), (x, 0.44, fz + 0.03), "copper", base=True)
    for z in (cz - 0.55, cz + 0.45):
        m.box((0.06, 0.4, 0.3), (W * 0.5 + 0.01, 0.5, z), "glow", base=True)
    # lean-to on the left with a patched tin roof
    lx = -W * 0.5
    m.box((0.62, 0.05, 1.5), (lx - 0.29, 0.8, cz + 0.2), "tin", rot=(0, 0, 14))
    m.box((0.3, 0.02, 0.5), (lx - 0.33, 0.82, cz + 0.45), "copper", rot=(0, 0, 14))
    for z in (cz - 0.5, cz + 0.9):
        m.strut((lx - 0.55, 0, z), (lx - 0.55, 0.72, z), 0.05, "iron")
    m.cyl(0.14, 0.34, (lx - 0.22, 0, cz + 0.6), "copper", seg=8)
    m.cyl(0.12, 0.3, (lx - 0.4, 0, cz + 0.3), "iron", seg=8)
    # small awning on the right
    m.box((0.5, 0.04, 0.9), (W * 0.5 + 0.22, 0.72, cz + 0.55), "tin", rot=(0, 0, -16))
    # roof clutter
    m.box((0.55, 0.26, 0.4), (-0.95, ry, cz - 0.7), "tin", base=True, bevel=0.02)
    m.box((0.4, 0.03, 0.25), (-0.95, ry + 0.26, cz - 0.7), "copper", base=True)
    m.cyl(0.08, 0.55, (-1.1, ry, cz + 0.1), "iron", seg=6)
    m.cyl(0.11, 0.06, (-1.1, ry + 0.55, cz + 0.1), "copper", seg=6)
    m.marker("Vent", (-1.1, ry + 0.7, cz + 0.1))
    # lattice mast
    tx, tz = 0.35, cz - 0.3
    base_h, top_h = 0.55, 0.1
    th = 2.3
    def corner(k, t):
        hw = base_h + (top_h - base_h) * t
        sx = (-1, 1, 1, -1)[k]
        sz = (-1, -1, 1, 1)[k]
        return Vector((tx + sx * hw, ry + th * t, tz + sz * hw))
    for k in range(4):
        m.strut(corner(k, 0), corner(k, 1), 0.06, "copper")
    for t in (0.3, 0.6, 0.86):
        for k in range(4):
            m.strut(corner(k, t), corner((k + 1) % 4, t), 0.04, "copper")
    for (t0, t1) in ((0.0, 0.3), (0.3, 0.6), (0.6, 0.86)):
        for k in (2, 1):   # front and right faces: the ones the camera sees
            m.strut(corner(k, t0), corner((k + 1) % 4, t1), 0.03, "copper")
            m.strut(corner((k + 1) % 4, t0), corner(k, t1), 0.03, "copper")
    m.cyl(0.035, 0.7, (tx, ry + th, tz), "iron", seg=5)
    m.box((0.1, 0.1, 0.1), (tx, ry + th + 0.72, tz), "team")
    m.box((0.5, 0.03, 0.03), (tx, ry + th + 0.3, tz), "iron")
    # dishes
    m.strut((-0.85, ry, cz + 0.65), (-0.85, ry + 0.3, cz + 0.65), 0.07, "iron")
    m.dish(0.46, (-0.85, ry + 0.3, cz + 0.65), "tin", (-0.45, 0.75, 0.5), "iron", "team")
    m.dish(0.32, (tx + 0.3, ry + 1.05, tz + 0.3), "tin", (0.7, 0.35, 0.6), "iron", "team")
    m.dish(0.27, (tx - 0.22, ry + 1.6, tz + 0.1), "tin", (-0.8, 0.4, 0.45), "iron", "team")
    m.strut((1.0, ry, cz - 0.75), (1.0, ry + 0.22, cz - 0.75), 0.06, "iron")
    m.dish(0.36, (1.0, ry + 0.22, cz - 0.75), "tin", (0.5, 0.8, -0.2), "iron", "team")
    # gear sign on the roof edge
    sx0 = 0.55
    m.box((1.25, 0.6, 0.06), (sx0, ry, fz - 0.2), "iron", base=True)
    for (dx, r) in ((-0.38, 0.2), (0.4, 0.17)):
        m.gear(r, 0.05, (sx0 + dx, ry + 0.3, fz - 0.15), "copper", teeth=7)
    m.torus(0.17, 0.03, (sx0, ry + 0.3, fz - 0.15), "team", seg=10, tseg=3, rot=(90, 0, 0))
    # cables sagging from the mast
    c0 = Vector((tx, ry + th * 0.62, tz))
    for end in ((-0.85, ry + 0.34, cz + 0.6), (1.25, ry + 0.02, cz + 0.9), (-1.2, ry + 0.02, cz - 0.9)):
        e = Vector(end)
        pts = []
        for i in range(5):
            t = i / 4.0
            p = c0.lerp(e, t)
            p.y -= math.sin(t * math.pi) * 0.3
            pts.append(p)
        m.tube(pts, 0.022, "iron", seg=3)
    # neon risers on the front corners
    for sx in (-1, 1):
        m.box((0.05, 0.6, 0.05), (sx * (W * 0.5 - 0.02), 0.3, fz + 0.03), "team", base=True)
    m.shift((0.07, 0, 0))
    return m


def barracks_hackers():
    """Rig Shop: corrugated shed, patched gable roof, roller doors, neon along the eaves."""
    m = Model("barracks_hackers", PALETTE)
    D = 2.0
    ridge = (0.3, 1.5)
    le = (-1.12, 0.82)
    re = (1.12, 1.0)
    m.prism([(-1.12, 0), (1.12, 0), re, ridge, le], D, (0, 0, -0.1), "plate")
    fz = -0.1 + D * 0.5

    def slab(a, b, mat, over=0.14):
        ax, ay = a
        bx, by = b
        ln = math.hypot(bx - ax, by - ay) + over
        ang = math.degrees(math.atan2(by - ay, bx - ax))
        if bx < ax:
            ang += 180.0   # keep the slab's local +y pointing up
        ux, uy = (bx - ax) / (ln - over), (by - ay) / (ln - over)
        cx = ax + ux * (ln * 0.5)
        cy = ay + uy * (ln * 0.5)
        t = xf((cx, cy + 0.03, -0.1), (0, 0, ang))
        m.box((ln, 0.06, D + 0.24), (0, 0, 0), mat, m=t)
        return t, ln

    tl, ll = slab(ridge, le, "rust")
    tr, lr = slab(ridge, re, "rust")
    # corrugation ribs and patch plates in the slab frames
    for (t, ln, n) in ((tl, ll, 6), (tr, lr, 4)):
        for i in range(n):
            x = -ln * 0.5 + ln * (i + 0.5) / n
            m.box((0.04, 0.035, D + 0.2), (x, 0.045, 0), "rust", m=t)
    m.box((0.6, 0.03, 0.7), (-0.1, 0.06, 0.5), "copper", m=tl)
    m.box((0.5, 0.03, 0.5), (0.35, 0.06, -0.55), "plate", m=tl)
    m.box((0.45, 0.03, 0.6), (-0.4, 0.06, -0.3), "iron", m=tl)
    m.box((0.4, 0.03, 0.6), (0.05, 0.06, 0.3), "plate", m=tr)
    m.box((0.35, 0.03, 0.45), (-0.1, 0.06, -0.6), "copper", m=tr)
    m.box((0.12, 0.07, D + 0.3), (ridge[0], ridge[1] + 0.05, -0.1), "copper")      # ridge cap
    m.box((0.05, 0.05, D + 0.2), (-ll * 0.5 + 0.04, 0.06, 0), "team", m=tl)
    m.box((0.05, 0.05, D + 0.2), (lr * 0.5 - 0.04, 0.06, 0), "team", m=tr)
    # neon along the gable edges, on the front face
    for (a, b) in ((ridge, le), (ridge, re)):
        m.strut((a[0], a[1] - 0.1, fz + 0.04), (b[0], b[1] - 0.1, fz + 0.04), 0.05, "team")
    # roller doors: left shut, right half open on a lit bay
    m.box((0.66, 0.66, 0.05), (-0.62, 0, fz + 0.01), "iron", base=True)
    for y in (0.2, 0.4):
        m.box((0.66, 0.03, 0.07), (-0.62, y, fz + 0.01), "plate")
    m.cyl(0.07, 0.72, (-0.98, 0.7, fz + 0.06), "copper", seg=6, rot=(0, 0, -90))
    m.box((0.7, 0.42, 0.05), (0.42, 0, fz + 0.005), "team", base=True)
    m.box((0.7, 0.3, 0.07), (0.42, 0.42, fz + 0.01), "iron", base=True)
    m.cyl(0.07, 0.76, (0.04, 0.76, fz + 0.06), "copper", seg=6, rot=(0, 0, -90))
    # blade sign on the right corner
    m.box((0.07, 0.6, 0.2), (1.16, 0.3, fz + 0.12), "team", base=True)
    m.box((0.1, 0.66, 0.05), (1.16, 0.27, fz + 0.0), "iron", base=True)
    # generator on the right, workbench in front
    m.box((0.3, 0.34, 0.6), (1.27, 0, -0.45), "copper", base=True, bevel=0.03)
    m.box((0.32, 0.05, 0.3), (1.27, 0.2, -0.45), "team")
    m.tube([(1.27, 0.34, -0.6), (1.27, 0.6, -0.6), (1.1, 0.7, -0.6)], 0.04, "iron", seg=4)
    m.box((0.6, 0.05, 0.28), (-0.75, 0.26, fz + 0.3), "copper")
    m.box((0.5, 0.24, 0.2), (-0.75, 0, fz + 0.3), "iron", base=True)
    # stove pipe and antenna
    m.cyl(0.07, 0.6, (-0.6, 1.02, -0.75), "iron", seg=6)
    m.cyl(0.1, 0.05, (-0.6, 1.62, -0.75), "copper", seg=6)
    m.marker("Vent", (-0.6, 1.78, -0.75))
    m.strut((0.3, 1.5, 0.55), (0.3, 2.2, 0.55), 0.03, "iron")
    m.box((0.36, 0.025, 0.025), (0.3, 2.0, 0.55), "iron")
    m.box((0.24, 0.025, 0.025), (0.3, 1.85, 0.55), "iron")
    m.box((0.07, 0.07, 0.07), (0.3, 2.22, 0.55), "team")
    return m


def factory_hackers():
    """Boiler Garage: patched garage under a riveted boiler with three stacks."""
    m = Model("factory_hackers", PALETTE)
    W, D, H = 2.0, 1.9, 0.85
    cx, cz = -0.28, -0.1
    m.box((W, H, D), (cx, 0, cz), "plate", base=True, bevel=0.03)
    m.box((W + 0.22, 0.07, D + 0.22), (cx, H, cz), "rust", base=True, rot=(0, 0, 0))
    ry = H + 0.07
    fz = cz + D * 0.5
    for i in range(7):   # roof ribs, front to back
        m.box((0.04, 0.03, D + 0.2), (cx - W * 0.5 + 0.1 + i * (W - 0.2) / 6.0, ry + 0.015, cz), "rust")
    m.box((0.55, 0.03, 0.5), (cx - 0.7, ry + 0.035, cz + 0.6), "copper")
    m.box((0.45, 0.03, 0.4), (cx + 0.75, ry + 0.035, cz + 0.65), "plate")
    # neon along the front and right roof edges
    m.box((W + 0.2, 0.05, 0.05), (cx, ry + 0.02, fz + 0.08), "team")
    m.box((0.05, 0.05, D + 0.2), (cx - W * 0.5 - 0.08, ry + 0.02, cz), "team")
    # open doors on a furnace-lit bay
    m.box((1.0, 0.66, 0.05), (cx - 0.2, 0, fz + 0.005), "team", base=True)
    m.box((1.1, 0.08, 0.08), (cx - 0.2, 0.66, fz + 0.02), "iron", base=True)
    for (sx, ang) in ((-1, 62), (1, -62)):
        hinge = (cx - 0.2 + sx * 0.5, 0, fz + 0.03)
        t = xf(hinge, (0, ang, 0))
        m.box((0.5, 0.66, 0.04), (sx * 0.25, 0.33, 0), "plate", m=t)
        m.box((0.24, 0.24, 0.05), (sx * 0.28, 0.4, 0.005), "copper", m=t)
    # boiler on saddles
    br, bl = 0.5, 1.4
    bx, by, bz = cx + 0.05, ry + 0.08 + br, cz - 0.3
    for dx in (-0.45, 0.45):
        m.box((0.16, 0.3, 0.8), (bx + dx, ry, bz), "iron", base=True)
    m.cyl(br, bl, (bx - bl * 0.5, by, bz), "copper", seg=12, rot=(0, 0, -90))
    for sx in (-1, 1):
        m.cyl(br, 0.16, (bx + sx * bl * 0.5, by, bz), "copper", r2=br * 0.55, seg=12, rot=(0, 0, -90 * sx))
    for dx in (-0.5, 0.0, 0.5):
        m.cyl(br + 0.03, 0.07, (bx + dx - 0.035, by, bz), "rust", seg=12, rot=(0, 0, -90))
    m.cyl(0.11, 0.05, (bx - 0.25, by, bz + br - 0.02), "team", seg=8, rot=(90, 0, 0))   # gauge glass
    # stacks
    for (dx, r, h) in ((-0.45, 0.1, 0.5), (0.0, 0.1, 0.62), (0.45, 0.13, 1.0)):
        m.cyl(r, h, (bx + dx, by + br - 0.06, bz), "iron", seg=8)
        m.cyl(r + 0.03, 0.06, (bx + dx, by + br - 0.06 + h, bz), "copper", seg=8)
        m.marker("Vent", (bx + dx, by + br + h + 0.1, bz))
    # pipes from the boiler down to the roof
    for dx in (-0.5, 0.2, 0.55):
        m.tube([(bx + dx, by - 0.05, bz + br * 0.9), (bx + dx, by - 0.05, bz + br + 0.16),
                (bx + dx, ry, bz + br + 0.16)], 0.06, "copper", seg=5)
    # flywheel on the right end
    m.gear(0.34, 0.07, (bx + bl * 0.5 + 0.22, by, bz), "rust", teeth=8, rot=(0, 90, 0))
    # side platform with a donkey engine
    px = cx + W * 0.5 + 0.36
    m.box((0.62, 0.05, 1.1), (px, 0.5, cz + 0.3), "rust")
    for (dx, dz) in ((0.26, -0.2), (0.26, 0.8), (-0.2, 0.8)):
        m.strut((px + dx, 0, cz + dz), (px + dx, 0.5, cz + dz), 0.05, "iron")
    m.box((0.05, 0.04, 1.1), (px + 0.3, 0.55, cz + 0.3), "team")
    m.cyl(0.17, 0.55, (px, 0.2, cz + 0.05), "copper", seg=8, rot=(90, 0, 0))
    m.cyl(0.06, 0.4, (px, 0.52, cz + 0.55), "iron", seg=6)
    return m


def tank_hackers():
    """Rattletrap: a boiler on two legs with a dish emitter. Hull = hips, LegL / LegR pivot
    at the hip (swung in code while it walks), Turret = boiler."""
    m = Model("tank_hackers", PALETTE)
    m.parts[0].name = "Hull"
    hip_y = 0.5
    m.box((0.46, 0.16, 0.62), (0, hip_y - 0.08, 0), "iron", bevel=0.03)
    m.cyl(0.2, 0.08, (0, hip_y, 0), "copper", seg=10)
    for sz in (-1, 1):
        z = sz * 0.34
        hip = Vector((0.0, hip_y - 0.06, z))
        m.part("LegL" if sz < 0 else "LegR", hip)
        knee = Vector((-0.2, 0.3, z))
        ankle = Vector((0.06, 0.08, z))
        m.strut(hip, knee, 0.13, "copper", w2=0.16)
        m.strut(knee, ankle, 0.1, "iron", w2=0.12)
        m.cyl(0.08, 0.2, (knee.x, knee.y, z - 0.1), "iron", seg=6, rot=(90, 0, 0))
        m.box((0.42, 0.08, 0.24), (0.1, 0, z), "iron", base=True, bevel=0.02)
        m.box((0.13, 0.07, 0.26), (0.255, 0.05, z), "teampaint", base=True)       # toe cap
        m.box((0.16, 0.05, 0.19), (-0.2, 0.36, z), "teampaint", base=True)      # knee pad, seen from above
    m.part("Turret", (0, hip_y + 0.08, 0))
    ty = hip_y + 0.08
    r = 0.31
    m.cyl(r, 0.3, (0, ty, 0), "copper", seg=10)
    m.dome(r, (0, ty + 0.3, 0), "copper", seg=10, rings=3, squash=0.8)
    m.cyl(r + 0.02, 0.05, (0, ty + 0.27, 0), "rust", seg=10)
    # team paint: a band round the boiler and a painted crown on the dome
    m.cyl(r + 0.012, 0.1, (0, ty + 0.0, 0), "teampaint", seg=10)
    m.cyl(0.18, 0.06, (0, ty + 0.3 + 0.195, 0), "teampaint", r2=0.11, seg=10)
    m.cyl(0.07, 0.08, (0, ty + 0.3 + r * 0.8 - 0.02, 0), "rust", seg=6)
    # dish emitter facing +x
    m.cyl(0.09, 0.14, (r - 0.06, ty + 0.2, 0), "rust", seg=6, rot=(0, 0, -90))
    de = xf((r + 0.06, ty + 0.2, 0), (0, 0, -62))          # dish axis: forward, tipped up
    m.cyl(0.07, 0.13, (0, 0, 0), "copper", r2=0.33, seg=10, m=de)
    m.cyl(0.24, 0.02, (0, 0.11, 0), "team", seg=10, m=de)
    m.cyl(0.03, 0.2, (0, 0.12, 0), "rust", seg=4, m=de, smooth=False)
    m.box((0.08, 0.08, 0.08), (0, 0.34, 0), "team", m=de)
    m.torus(r + 0.015, 0.03, (0, ty + 0.12, 0), "team", seg=10, tseg=3)
    m.marker("Muzzle", (r + 0.42, ty + 0.38, 0))
    # exhausts and a porthole
    for (sz, h) in ((-1, 0.5), (1, 0.38)):
        m.tube([(-r + 0.05, ty + 0.12, sz * 0.14), (-r - 0.1, ty + 0.12, sz * 0.14),
                (-r - 0.1, ty + 0.12 + h, sz * 0.14)], 0.045, "rust", seg=5)
    m.cyl(0.07, 0.03, (0.05, ty + 0.2, r - 0.01), "team", seg=8, rot=(90, 0, 0))
    m.cyl(0.07, 0.03, (0.05, ty + 0.2, -r + 0.01), "team", seg=8, rot=(-90, 0, 0))
    return m


# ====================================================================== suits
def hq_suits():
    """Corporate Tower: stepped dark stone, brass inlay, a gear seal and a neon crown."""
    m = Model("hq_suits", PALETTE)
    y = 0.0
    m.box((3.1, 0.55, 3.1), (0, y, 0), "marble", base=True, bevel=0.05)
    y += 0.55
    m.box((3.18, 0.08, 3.18), (0, y, 0), "gold", base=True)
    m.box((3.0, 0.1, 3.0), (0, y, 0), "marble", base=True)
    y += 0.08
    t1 = 1.75
    m.box((2.2, t1, 2.2), (0, y, 0), "marble", base=True, bevel=0.04)
    for sx in (-1, 1):
        for sz in (-1, 1):
            h = 1.15 if sz > 0 else 1.4
            m.box((0.56, h, 0.56), (sx * 0.98, y, sz * 0.98), "marble", base=True, bevel=0.03)
            m.box((0.6, 0.06, 0.6), (sx * 0.98, y + h, sz * 0.98), "gold", base=True)
            m.box((0.5, 0.08, 0.5), (sx * 0.98, y + h, sz * 0.98), "marble", base=True)
    # glass bays and brass fins on the four faces of tier 1
    for k in range(4):
        t = xf((0, 0, 0), (0, 90 * k, 0))
        for x in (-0.44, 0.44):
            m.box((0.3, t1 - 0.35, 0.05), (x, y + 0.1 + (t1 - 0.35) * 0.5, 1.11), "glass", m=t)
        m.box((0.3, t1 - 0.1, 0.07), (0, y + (t1 - 0.1) * 0.5, 1.12), "gold", m=t)
    # door
    m.box((0.62, 0.5, 0.08), (0, 0, 1.56), "gold", base=True)
    m.box((0.4, 0.4, 0.1), (0, 0, 1.56), "glass", base=True)
    y += t1
    m.box((2.28, 0.08, 2.28), (0, y, 0), "gold", base=True)
    m.box((2.12, 0.1, 2.12), (0, y, 0), "marble", base=True)
    y += 0.08
    t2 = 1.3
    m.box((1.55, t2, 1.55), (0, y, 0), "marble", base=True, bevel=0.04)
    for k in range(4):
        t = xf((0, 0, 0), (0, 90 * k, 0))
        for x in (-0.5, 0.5):
            m.box((0.2, t2 - 0.2, 0.05), (x, y + t2 * 0.5, 0.78), "glass", m=t)
    # gear seal on the front
    m.gear(0.5, 0.1, (0, y + 0.6, 0.84), "gold", teeth=10, depth=0.2)
    m.cyl(0.2, 0.04, (0, y + 0.6, 0.88), "marble", seg=10, rot=(90, 0, 0))
    m.cyl(0.11, 0.03, (0, y + 0.6, 0.92), "team", seg=8, rot=(90, 0, 0))
    y += t2
    m.box((1.63, 0.08, 1.63), (0, y, 0), "gold", base=True)
    m.box((1.49, 0.1, 1.49), (0, y, 0), "marble", base=True)
    y += 0.08
    m.box((1.0, 0.6, 1.0), (0, y, 0), "marble", base=True, bevel=0.03)
    for sx in (-1, 1):
        for sz in (-1, 1):
            m.box((0.22, 0.3, 0.22), (sx * 0.6, y, sz * 0.6), "gold", base=True)
    y += 0.6
    m.box((1.08, 0.07, 1.08), (0, y, 0), "gold", base=True)
    m.box((0.96, 0.09, 0.96), (0, y, 0), "marble", base=True)
    y += 0.07
    # crown: brass band and neon points
    m.cyl(0.44, 0.1, (0, y, 0), "gold", seg=8, phase=math.pi / 8)
    m.cyl(0.34, 0.12, (0, y, 0), "marble", seg=8, phase=math.pi / 8)
    n = 8
    for i in range(n):
        a = math.tau * i / n
        t = xf((math.cos(a) * 0.4, y + 0.1, math.sin(a) * 0.4), (0, -math.degrees(a) + 90, 0))
        m.prism([(-0.16, 0), (0.16, 0), (0, 0.42 if i % 2 == 0 else 0.3)], 0.05, (0, 0, 0), "team", m=t)
    m.torus(0.42, 0.025, (0, y + 0.11, 0), "team", seg=8, tseg=3)
    return m


def barracks_suits():
    """Security Lobby: riveted bank block, revolving doors, searchlights on the roof."""
    m = Model("barracks_suits", PALETTE)
    W, H = 2.2, 1.15
    m.box((W + 0.14, 0.16, W + 0.14), (0, 0, 0), "steel", base=True)
    m.box((W, H, W), (0, 0, 0), "marble", base=True, bevel=0.03)
    for sx in (-1, 1):
        for sz in (-1, 1):
            m.box((0.36, H + 0.08, 0.36), (sx * (W * 0.5 - 0.1), 0, sz * (W * 0.5 - 0.1)), "steel", base=True, bevel=0.03)
    m.box((W + 0.2, 0.1, W + 0.2), (0, H, 0), "gold", base=True, bevel=0.02)
    m.box((W + 0.06, 0.14, W + 0.06), (0, H + 0.1, 0), "steel", base=True)
    ry = H + 0.24
    m.box((W - 0.3, 0.02, W - 0.3), (0, ry, 0), "marble", base=True)
    fz = W * 0.5
    # windows with brass frames: front upper row and the sides
    for x in (-0.5, 0.0, 0.5):
        m.box((0.34, 0.44, 0.05), (x, 0.62, fz + 0.005), "gold", base=True)
        m.box((0.26, 0.36, 0.07), (x, 0.66, fz + 0.005), "glass", base=True)
    for sx in (-1, 1):
        for z in (-0.4, 0.4):
            m.box((0.05, 0.5, 0.36), (sx * (fz + 0.005), 0.45, z), "gold", base=True)
            m.box((0.07, 0.42, 0.28), (sx * (fz + 0.005), 0.49, z), "glass", base=True)
    # revolving doors
    for x in (-0.36, 0.36):
        m.cyl(0.3, 0.5, (x, 0, fz), "gold", seg=10)
        m.cyl(0.33, 0.05, (x, 0.5, fz), "gold", seg=10)
        m.box((0.3, 0.36, 0.05), (x, 0.06, fz + 0.28), "glass", base=True)
    m.box((1.5, 0.05, 0.06), (0, 0.6, fz + 0.03), "team")
    # searchlights
    for (x, z, aim) in ((-0.8, 0.8, (-0.5, 0.75, 0.45)), (0.8, 0.8, (0.5, 0.75, 0.45)), (0.0, -0.8, (0.0, 0.8, -0.6))):
        m.cyl(0.035, 0.2, (x, ry, z), "steel", seg=5)
        a = Vector(aim).normalized()
        p0 = Vector((x, ry + 0.24, z)) - a * 0.1
        m.rod(p0, p0 + a * 0.22, 0.12, "steel", seg=8)
        m.rod(p0 + a * 0.22, p0 + a * 0.25, 0.1, "team", seg=8)
    # roof hatch and a vent
    m.box((1.0, 0.07, 1.0), (0.0, ry, 0.0), "gold", base=True)
    m.cyl(0.62, 0.22, (0.0, ry + 0.07, 0.0), "glass", r2=0.2, seg=4, phase=math.pi / 4, smooth=False)
    m.box((0.3, 0.03, 0.3), (0.0, ry + 0.29, 0.0), "gold", base=True)
    m.cyl(0.13, 0.18, (-0.72, ry, -0.72), "steel", seg=8)
    m.cyl(0.15, 0.04, (-0.72, ry + 0.18, -0.72), "gold", seg=8)
    m.box((0.4, 0.14, 0.3), (0.7, ry, -0.72), "steel", base=True, bevel=0.02)
    return m


def factory_suits():
    """Armour Works: steel plinth with a brass press, a gantry crane and three stacks."""
    m = Model("factory_suits", PALETTE)
    W, D, H = 2.4, 2.2, 0.8
    m.box((W, H, D), (0, 0, 0), "marble", base=True, bevel=0.04)
    m.box((W + 0.08, 0.07, D + 0.08), (0, H, 0), "gold", base=True)
    dy = H + 0.07
    m.box((W - 0.14, 0.03, D - 0.14), (0, dy, 0), "marble", base=True)
    dy += 0.03
    m.box((0.5, 0.02, D - 0.3), (0.3, dy, 0), "steel", base=True)
    fz = D * 0.5
    for x in (-1.05, -0.2, 1.05):
        m.box((0.16, H - 0.06, 0.12), (x, 0, fz + 0.03), "steel", base=True, bevel=0.02)
    # vault door with team lamps
    vx = 0.45
    m.box((0.86, 0.74, 0.06), (vx, 0, fz + 0.02), "steel", base=True)
    m.cyl(0.3, 0.07, (vx, 0.38, fz + 0.04), "marble", seg=10, rot=(90, 0, 0))
    m.torus(0.12, 0.025, (vx, 0.38, fz + 0.12), "gold", seg=8, tseg=3, rot=(90, 0, 0))
    for sx in (-1, 1):
        m.box((0.09, 0.16, 0.09), (vx + sx * 0.52, 0.42, fz + 0.08), "team", base=True)
    # press
    px, pz = -0.55, 0.15
    m.box((0.8, 0.16, 0.6), (px, dy, pz), "gold", base=True, bevel=0.02)
    for sx in (-1, 1):
        m.box((0.26, 1.05, 0.5), (px + sx * 0.42, dy, pz), "gold", base=True, bevel=0.03)
    m.box((1.14, 0.3, 0.58), (px, dy + 1.05, pz), "gold", base=True, bevel=0.06)
    m.cyl(0.2, 0.4, (px, dy + 0.65, pz), "steel", seg=10)
    m.cyl(0.12, 0.14, (px, dy + 1.35, pz), "steel", seg=8)
    m.box((0.5, 0.1, 0.44), (px, dy + 0.55, pz), "steel", base=True)
    m.box((0.36, 0.05, 0.3), (px, dy + 0.16, pz), "team", base=True)   # hot plate on the anvil
    # gantry crane on the right
    gx = 0.95
    gh = 1.55
    for sz in (-1, 1):
        z = sz * 0.9
        m.box((0.12, gh, 0.12), (gx, dy, z), "steel", base=True)
        m.strut((gx, dy + gh - 0.5, z), (gx, dy + gh - 0.02, z - sz * 0.5), 0.06, "steel")
    m.box((0.2, 0.18, 2.1), (gx, dy + gh, 0), "gold", base=True, bevel=0.02)
    m.box((0.3, 0.1, 0.28), (gx, dy + gh - 0.08, 0.1), "steel", base=True)
    m.strut((gx, dy + gh - 0.5, 0.1), (gx, dy + gh - 0.08, 0.1), 0.03, "steel")
    m.gear(0.26, 0.07, (gx, dy + gh - 0.72, 0.1), "steel", teeth=8, rot=(0, 90, 0))
    # stacks at the back left
    for (i, h) in enumerate((1.3, 1.5, 1.3)):
        x = -1.0 + i * 0.28
        m.cyl(0.1, h, (x, dy, -0.85), "steel", seg=8)
        m.cyl(0.12, 0.06, (x, dy + h * 0.55, -0.85), "marble", seg=8)
        m.marker("Vent", (x, dy + h + 0.1, -0.85))
    m.box((1.0, 0.3, 0.3), (-0.72, dy, -0.85), "marble", base=True, bevel=0.02)
    return m


def tank_suits():
    """Brassback: riveted brass tracked tank with a twin-gun turret."""
    m = Model("tank_suits", PALETTE)
    m.parts[0].name = "Hull"
    for sz in (-1, 1):
        z = sz * 0.4
        m.prism([(-0.78, 0.1), (-0.66, 0.0), (0.66, 0.0), (0.8, 0.12), (0.72, 0.3), (-0.72, 0.3)], 0.24, (0, 0, z), "iron")
        m.box((1.5, 0.05, 0.16), (0.0, 0.3, sz * 0.36), "gold", base=True)     # fender
        m.box((1.3, 0.012, 0.13), (0.0, 0.35, sz * 0.36), "teampaint", base=True)  # painted fender top
        m.box((1.0, 0.025, 0.04), (-0.05, 0.36, sz * 0.37), "team", base=True)
        for x in (-0.5, -0.17, 0.17, 0.5):
            m.box((0.08, 0.03, 0.1), (x, 0.3, sz * 0.49), "gold", base=True)    # track guards
        m.box((1.1, 0.06, 0.03), (0.0, 0.2, z + sz * 0.125), "team")
    m.prism([(-0.74, 0.14), (0.6, 0.14), (0.8, 0.3), (0.5, 0.5), (-0.74, 0.5)], 0.6, (0, 0, 0), "gold")
    m.box((0.3, 0.03, 0.4), (-0.52, 0.5, 0), "iron", base=True)                 # engine grille
    m.box((0.3, 0.02, 0.5), (0.657, 0.412, 0), "teampaint", rot=(0, 0, -33.7))   # painted glacis
    m.cyl(0.07, 0.26, (-0.62, 0.5, 0.2), "gold", seg=6)
    m.cyl(0.09, 0.05, (-0.62, 0.74, 0.2), "iron", seg=6)
    m.part("Turret", (0.0, 0.5, 0.0))
    ty = 0.5
    m.prism([(-0.36, -0.28), (0.2, -0.28), (0.36, -0.14), (0.36, 0.14), (0.2, 0.28), (-0.36, 0.28)], 0.26,
            (0, ty + 0.13, 0), "gold", rot=(90, 0, 0))
    m.prism([(-0.3, -0.22), (0.17, -0.22), (0.3, -0.1), (0.3, 0.1), (0.17, 0.22), (-0.3, 0.22)], 0.02,
            (0, ty + 0.265, 0), "teampaint", rot=(90, 0, 0))                    # painted turret roof
    m.cyl(0.14, 0.07, (-0.1, ty + 0.26, 0.04), "iron", seg=8)
    m.cyl(0.09, 0.025, (-0.1, ty + 0.33, 0.04), "team", seg=8)
    m.box((0.3, 0.025, 0.07), (-0.1, ty + 0.26, -0.2), "team", base=True)
    m.box((0.12, 0.2, 0.5), (-0.4, ty + 0.03, 0), "iron", base=True)            # bustle
    m.box((0.14, 0.2, 0.36), (0.38, ty + 0.03, 0), "iron", base=True)           # mantlet
    for sz in (-1, 1):
        m.cyl(0.05, 0.66, (0.42, ty + 0.13, sz * 0.1), "gold", seg=6, rot=(0, 0, -90))
        m.cyl(0.065, 0.1, (1.0, ty + 0.13, sz * 0.1), "iron", seg=6, rot=(0, 0, -90))
    m.marker("Muzzle", (1.12, ty + 0.13, 0))
    return m


# ====================================================================== neutral
def brass_node():
    """Brass ore: dark boulders split by brass seams, with glowing crystal clusters."""
    m = Model("brass_node", PALETTE)
    m.rock(0.36, (0.0, 0, -0.05), "rock", seed=11, scale=(1.0, 1.25, 0.9))
    m.rock(0.26, (-0.3, 0, 0.14), "rock", seed=23, scale=(1.0, 0.95, 1.0))
    m.rock(0.22, (0.3, 0, 0.16), "rock", seed=37, scale=(1.1, 0.8, 1.0))
    m.rock(0.12, (0.05, 0, 0.36), "ore", seed=5, scale=(1.2, 0.7, 1.0), subdiv=1)
    m.rock(0.1, (-0.4, 0, -0.22), "ore", seed=7, scale=(1.0, 0.8, 1.0), subdiv=1)
    # brass seams: thin wedges lying on the big boulder
    m.strut((-0.16, 0.16, 0.25), (-0.04, 0.5, 0.2), 0.04, "ore", w2=0.07)
    m.strut((-0.04, 0.5, 0.2), (0.1, 0.62, 0.12), 0.035, "ore", w2=0.06)
    m.strut((0.14, 0.3, 0.25), (0.24, 0.5, 0.14), 0.03, "ore", w2=0.06)

    def crystals(c, specs):
        for (dx, dz, h, r, lx, lz) in specs:
            t = xf((c[0] + dx, c[1], c[2] + dz), (lz, 0, lx))
            m.cyl(r, h * 0.7, (0, 0, 0), "crystal", seg=5, m=t, smooth=False)
            m.cyl(r, h * 0.3, (0, h * 0.7, 0), "crystal", r2=0.0, seg=5, m=t, smooth=False)

    crystals((0.3, 0.1, 0.28), [(0, 0, 0.55, 0.1, -12, 14), (0.14, 0.02, 0.4, 0.08, -34, 6), (-0.12, 0.06, 0.34, 0.07, 20, 24)])
    crystals((-0.32, 0.12, 0.24), [(0, 0, 0.46, 0.09, 16, 12), (-0.12, 0.04, 0.3, 0.07, 36, 20)])
    crystals((0.05, 0.62, -0.1), [(0, 0, 0.4, 0.085, -8, -10), (0.12, 0, 0.28, 0.065, -30, 4)])
    return m


BUILDERS = {
    "hq_hackers": (hq_hackers, "hq"),
    "barracks_hackers": (barracks_hackers, "barracks"),
    "factory_hackers": (factory_hackers, "factory"),
    "hq_suits": (hq_suits, "hq"),
    "barracks_suits": (barracks_suits, "barracks"),
    "factory_suits": (factory_suits, "factory"),
    "brass_node": (brass_node, ""),
    "tank_hackers": (tank_hackers, ""),
    "tank_suits": (tank_suits, ""),
}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    opts = {}
    for a in argv:
        if a.startswith("--"):
            k, _, v = a[2:].partition("=")
            opts[k] = v or "true"
    out_dir = os.path.abspath(opts.get("out", os.path.join(HERE, "..", "..", "models", "neon_brass")))
    os.makedirs(out_dir, exist_ok=True)
    only = [s for s in opts.get("only", "").split(",") if s]
    sheet_dir = opts.get("sheet", "")
    stats = {}
    for name, (fn, kind) in BUILDERS.items():
        if only and name not in only:
            continue
        model = fn()
        st = model.stats()
        size = [st["max"][i] - st["min"][i] for i in range(3)]
        if kind:
            fp = FOOTPRINT[kind]
            reach = max(abs(st["min"][0]), abs(st["max"][0]), abs(st["min"][2]), abs(st["max"][2]))
            st["footprint"] = fp
            st["fit"] = round(max(size[0], size[2]) / fp, 4)
            st["reach"] = round(reach * 2.0 / fp, 4)   # 1.0 = touches the footprint edge
        st["height"] = round(size[1], 4)
        stats[name] = st
        if "no-export" not in opts:
            model.export(out_dir)
        if sheet_dir:
            os.makedirs(sheet_dir, exist_ok=True)
            lo, hi = model.bounds()
            for (tag, yaw) in (("a", 24.0), ("b", 204.0)):
                model.build_scene(SHEET)
                nb_kit.render_sheet(os.path.join(sheet_dir, "%s_%s.png" % (name, tag)), lo, hi, yaw_deg=yaw)
        print("[nb_models] %s: %d tris, %d materials, size %.2f x %.2f x %.2f" % (
            name, st["tris"], len(st["materials"]), size[0], size[1], size[2]))
    if not only and "no-export" not in opts:
        with open(os.path.join(HERE, "nb_models.stats.json"), "w") as f:
            json.dump(stats, f, indent=1, sort_keys=True)
            f.write("\n")
    print("[nb_models] done: " + json.dumps({k: v["tris"] for k, v in stats.items()}))


main()
