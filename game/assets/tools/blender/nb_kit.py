"""Small low-poly modelling kit for the Neon Brass generator scripts (Blender 5.3 bpy).

Everything is authored in Godot coordinates (x right, y up, z toward the game camera,
1 unit = 1 map tile) and converted to Blender's z-up on output, so a model exported with
+Y up lands in Godot exactly as written here. Geometry is plain Python lists turned into
one mesh per part; nothing depends on the scene state, time or unseeded randomness, so
re-running a script reproduces the same GLB.
"""
import math
import os
import random

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

SHARP_ANGLE = math.radians(38.0)


def xf(pos=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), scale=(1.0, 1.0, 1.0)):
    """Transform from a position, XYZ euler in degrees and a scale."""
    m = Matrix.Translation(Vector(pos)) @ Euler([math.radians(a) for a in rot], "XYZ").to_matrix().to_4x4()
    if scale != (1.0, 1.0, 1.0):
        m = m @ Matrix.Diagonal(Vector((scale[0], scale[1], scale[2], 1.0)))
    return m


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def hex_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


class Part:
    """One exported mesh node. `pivot` becomes the node origin (turrets, limbs)."""

    def __init__(self, name, pivot=(0.0, 0.0, 0.0)):
        self.name = name
        self.pivot = Vector(pivot)
        self.verts = []
        self.faces = []   # (vertex indices, material name, smooth)
        self.tag = ""     # current group label (bone name for skinned characters)
        self.vtags = []   # one label per vertex

    def add(self, verts, faces, mat, m=None, smooth=False):
        base = len(self.verts)
        for v in verts:
            v = Vector(v)
            self.verts.append(m @ v if m is not None else v)
            self.vtags.append(self.tag)
        for i, f in enumerate(faces):
            sm = smooth[i] if isinstance(smooth, (list, tuple)) else bool(smooth)
            self.faces.append((tuple(base + j for j in f), mat, sm))

    def tris(self):
        return sum(len(f[0]) - 2 for f in self.faces)


class Model:
    """A set of parts and named marker empties, exported as one GLB."""

    def __init__(self, name, palette):
        self.name = name
        self.palette = palette     # {material name: (hex, roughness, metallic[, emission strength])}
        self.parts = [Part(name)]
        self.cur = self.parts[0]
        self.markers = []          # (name, position)

    # ------------------------------------------------------------ structure
    def part(self, name, pivot=(0.0, 0.0, 0.0)):
        """Start a new mesh node; following primitives go into it."""
        self.cur = Part(name, pivot)
        self.parts.append(self.cur)
        return self.cur

    def use(self, name):
        for p in self.parts:
            if p.name == name:
                self.cur = p
                return p
        raise KeyError(name)

    def marker(self, name, pos):
        self.markers.append((name, Vector(pos)))

    def shift(self, offset):
        """Move everything built so far (recentre a model on its footprint)."""
        o = Vector(offset)
        for p in self.parts:
            p.verts = [v + o for v in p.verts]
            p.pivot = p.pivot + o
        self.markers = [(n, v + o) for (n, v) in self.markers]

    # ------------------------------------------------------------ primitives
    def box(self, size, pos, mat, rot=(0, 0, 0), bevel=0.0, base=False, m=None):
        """Box of `size` centred on `pos` (or standing on it with base=True)."""
        sx, sy, sz = size
        p = Vector(pos)
        if base:
            p = p + Vector((0, sy * 0.5, 0))
        t = xf(p, rot)
        if m is not None:
            t = m @ t
        if bevel > 0.0:
            bm = bmesh.new()
            bmesh.ops.create_cube(bm, size=1.0)
            bmesh.ops.scale(bm, vec=Vector((sx, sy, sz)), verts=bm.verts)
            b = min(bevel, min(sx, sy, sz) * 0.45)
            bmesh.ops.bevel(bm, geom=list(bm.edges), offset=b, segments=1, profile=0.5, affect="EDGES")
            bm.verts.index_update()
            vs = [v.co.copy() for v in bm.verts]
            fs = [[v.index for v in f.verts] for f in bm.faces]
            bm.free()
            self.cur.add(vs, fs, mat, t)
            return
        hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
        vs = [(-hx, -hy, -hz), (hx, -hy, -hz), (hx, hy, -hz), (-hx, hy, -hz),
              (-hx, -hy, hz), (hx, -hy, hz), (hx, hy, hz), (-hx, hy, hz)]
        fs = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (2, 3, 7, 6), (1, 2, 6, 5), (0, 4, 7, 3)]
        self.cur.add(vs, fs, mat, t)

    def cyl(self, r, h, pos, mat, r2=None, seg=10, rot=(0, 0, 0), smooth=True, m=None, phase=0.0):
        """Cylinder / frustum / cone along +Y standing on `pos`; r = bottom, r2 = top radius."""
        if r2 is None:
            r2 = r
        t = xf(pos, rot)
        if m is not None:
            t = m @ t
        vs, fs, sm = [], [], []
        rings = []
        for (rad, y) in ((r, 0.0), (r2, h)):
            if rad <= 1e-6:
                rings.append([len(vs)])
                vs.append((0.0, y, 0.0))
            else:
                ring = []
                for i in range(seg):
                    a = phase + math.tau * i / seg
                    ring.append(len(vs))
                    vs.append((math.cos(a) * rad, y, math.sin(a) * rad))
                rings.append(ring)
        b, tp = rings
        for i in range(seg):
            j = (i + 1) % seg
            if len(b) == 1:
                fs.append((b[0], tp[i], tp[j]))
            elif len(tp) == 1:
                fs.append((b[i], b[j], tp[0]))
            else:
                fs.append((b[i], b[j], tp[j], tp[i]))
            sm.append(smooth)
        if len(b) > 1:
            fs.append(tuple(reversed(b)))
            sm.append(False)
        if len(tp) > 1:
            fs.append(tuple(tp))
            sm.append(False)
        self.cur.add(vs, fs, mat, t, sm)

    def dome(self, r, pos, mat, seg=10, rings=3, squash=1.0, rot=(0, 0, 0), smooth=True, m=None):
        """Hemisphere standing on `pos` (flat side down)."""
        t = xf(pos, rot)
        if m is not None:
            t = m @ t
        vs, fs, sm = [], [], []
        loops = []
        for k in range(rings):
            a = (math.pi * 0.5) * k / rings
            loop = []
            for i in range(seg):
                b = math.tau * i / seg
                loop.append(len(vs))
                vs.append((math.cos(b) * math.cos(a) * r, math.sin(a) * r * squash, math.sin(b) * math.cos(a) * r))
            loops.append(loop)
        top = len(vs)
        vs.append((0.0, r * squash, 0.0))
        for k in range(rings - 1):
            for i in range(seg):
                j = (i + 1) % seg
                fs.append((loops[k][i], loops[k][j], loops[k + 1][j], loops[k + 1][i]))
                sm.append(smooth)
        for i in range(seg):
            j = (i + 1) % seg
            fs.append((loops[-1][i], loops[-1][j], top))
            sm.append(smooth)
        fs.append(tuple(reversed(loops[0])))
        sm.append(False)
        self.cur.add(vs, fs, mat, t, sm)

    def prism(self, profile, depth, pos, mat, rot=(0, 0, 0), m=None, smooth=False):
        """Polygon `profile` [(x, y), ...] extruded `depth` along z, centred on `pos` in z."""
        t = xf(pos, rot)
        if m is not None:
            t = m @ t
        n = len(profile)
        hz = depth * 0.5
        vs = [(x, y, -hz) for (x, y) in profile] + [(x, y, hz) for (x, y) in profile]
        fs = [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
        sm = [smooth] * n
        fs.append(tuple(reversed(range(n))))
        fs.append(tuple(range(n, 2 * n)))
        sm += [False, False]
        self.cur.add(vs, fs, mat, t, sm)

    def gear(self, r, thick, pos, mat, teeth=8, rot=(0, 0, 0), depth=0.22, m=None):
        """Toothed wheel in the XY plane (axis z), centred on `pos`."""
        prof = []
        ri = r * (1.0 - depth)
        for i in range(teeth):
            a0 = math.tau * i / teeth
            step = math.tau / teeth
            for (f, rad) in ((0.0, ri), (0.18, r), (0.5, r), (0.68, ri)):
                a = a0 + f * step
                prof.append((math.cos(a) * rad, math.sin(a) * rad))
        self.prism(prof, thick, pos, mat, rot, m)

    def strut(self, p0, p1, w, mat, w2=None, m=None):
        """Square bar from p0 to p1 (w across; w2 = other cross-section side)."""
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        ln = d.length
        if ln < 1e-6:
            return
        y = d / ln
        ref = Vector((0, 0, 1)) if abs(y.z) < 0.9 else Vector((1, 0, 0))
        x = y.cross(ref).normalized()
        z = x.cross(y).normalized()
        t = Matrix((
            (x.x, y.x, z.x, (p0.x + p1.x) * 0.5),
            (x.y, y.y, z.y, (p0.y + p1.y) * 0.5),
            (x.z, y.z, z.z, (p0.z + p1.z) * 0.5),
            (0, 0, 0, 1)))
        if m is not None:
            t = m @ t
        self.box((w, ln, w if w2 is None else w2), (0, 0, 0), mat, m=t)

    def rod(self, p0, p1, r, mat, seg=6, r2=None, m=None, smooth=True):
        """Round bar from p0 to p1."""
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        ln = d.length
        if ln < 1e-6:
            return
        y = d / ln
        ref = Vector((0, 0, 1)) if abs(y.z) < 0.9 else Vector((1, 0, 0))
        x = y.cross(ref).normalized()
        z = x.cross(y).normalized()
        t = Matrix((
            (x.x, y.x, z.x, p0.x),
            (x.y, y.y, z.y, p0.y),
            (x.z, y.z, z.z, p0.z),
            (0, 0, 0, 1)))
        if m is not None:
            t = m @ t
        self.cyl(r, ln, (0, 0, 0), mat, r2=r2, seg=seg, m=t, smooth=smooth)

    def tube(self, pts, r, mat, seg=4, m=None, smooth=True):
        """Bent pipe / cable through `pts`."""
        pts = [Vector(p) for p in pts]
        n = len(pts)
        vs, fs, sm = [], [], []
        for k, p in enumerate(pts):
            a = pts[max(k - 1, 0)]
            b = pts[min(k + 1, n - 1)]
            tan = (b - a).normalized()
            ref = Vector((0, 1, 0)) if abs(tan.y) < 0.9 else Vector((1, 0, 0))
            u = tan.cross(ref).normalized()
            v = u.cross(tan).normalized()
            for i in range(seg):
                ang = math.tau * i / seg + math.pi / seg
                vs.append(p + (u * math.cos(ang) + v * math.sin(ang)) * r)
        for k in range(n - 1):
            for i in range(seg):
                j = (i + 1) % seg
                fs.append((k * seg + i, k * seg + j, (k + 1) * seg + j, (k + 1) * seg + i))
                sm.append(smooth)
        fs.append(tuple(range(seg)))
        fs.append(tuple(reversed(range((n - 1) * seg, n * seg))))
        sm += [False, False]
        self.cur.add(vs, fs, mat, m, sm)

    def torus(self, R, r, pos, mat, seg=10, tseg=4, rot=(0, 0, 0), m=None, smooth=False):
        """Ring around +Y centred on `pos`."""
        t = xf(pos, rot)
        if m is not None:
            t = m @ t
        vs, fs = [], []
        for i in range(seg):
            a = math.tau * i / seg
            for k in range(tseg):
                b = math.tau * k / tseg + math.pi / tseg
                rr = R + math.cos(b) * r
                vs.append((math.cos(a) * rr, math.sin(b) * r, math.sin(a) * rr))
        for i in range(seg):
            i2 = (i + 1) % seg
            for k in range(tseg):
                k2 = (k + 1) % tseg
                fs.append((i * tseg + k, i * tseg + k2, i2 * tseg + k2, i2 * tseg + k))
        self.cur.add(vs, fs, mat, t, smooth)

    def rock(self, r, pos, mat, seed, scale=(1.0, 1.0, 1.0), jitter=0.22, subdiv=2, m=None):
        """Faceted boulder: jittered icosphere, flat base at pos.y."""
        rng = random.Random(seed)
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0)
        bm.verts.index_update()
        vs = []
        for v in bm.verts:
            k = 1.0 + (rng.random() * 2.0 - 1.0) * jitter
            p = Vector((v.co.x * scale[0], v.co.z * scale[1], v.co.y * scale[2])) * (r * k)
            p.y = max(p.y, -r * scale[1] * 0.35)
            vs.append(p + Vector((0, r * scale[1] * 0.35, 0)))
        fs = [[v.index for v in f.verts] for f in bm.faces]
        bm.free()
        t = xf(pos)
        if m is not None:
            t = m @ t
        self.cur.add(vs, fs, mat, t)

    def dish(self, r, pos, mat, aim, feed_mat=None, tip_mat=None, seg=10, m=None):
        """Satellite dish at `pos` whose bowl faces the direction `aim`."""
        aim = Vector(aim).normalized()
        ref = Vector((0, 0, 1)) if abs(aim.z) < 0.9 else Vector((1, 0, 0))
        x = aim.cross(ref).normalized()
        z = x.cross(aim).normalized()
        p = Vector(pos)
        t = Matrix((
            (x.x, aim.x, z.x, p.x),
            (x.y, aim.y, z.y, p.y),
            (x.z, aim.z, z.z, p.z),
            (0, 0, 0, 1)))
        if m is not None:
            t = m @ t
        self.cyl(r * 0.16, r * 0.3, (0, 0, 0), mat, r2=r, seg=seg, m=t)
        if feed_mat:
            self.cyl(r * 0.045, r * 0.55, (0, r * 0.28, 0), feed_mat, seg=4, m=t, smooth=False)
        if tip_mat:
            self.box((r * 0.2, r * 0.2, r * 0.2), (0, r * 0.9, 0), tip_mat, m=t)

    # ------------------------------------------------------------ output
    def tris(self):
        return sum(p.tris() for p in self.parts)

    def bounds(self):
        lo = Vector((1e9, 1e9, 1e9))
        hi = Vector((-1e9, -1e9, -1e9))
        for p in self.parts:
            for v in p.verts:
                for i in range(3):
                    lo[i] = min(lo[i], v[i])
                    hi[i] = max(hi[i], v[i])
        return lo, hi

    def materials_used(self):
        seen = []
        for p in self.parts:
            for f in p.faces:
                if f[1] not in seen:
                    seen.append(f[1])
        return seen

    def stats(self):
        lo, hi = self.bounds()
        r = lambda x: round(x, 4)
        return {
            "tris": self.tris(),
            "parts": {p.name: p.tris() for p in self.parts if p.faces},
            "materials": self.materials_used(),
            "min": [r(lo.x), r(lo.y), r(lo.z)],
            "max": [r(hi.x), r(hi.y), r(hi.z)],
            "markers": [[n, r(p.x), r(p.y), r(p.z)] for (n, p) in self.markers],
        }

    def build_scene(self, sheet_colors=None):
        """Replace the Blender scene content with this model. Returns the objects."""
        reset_scene()
        mats = {}
        for name in self.materials_used():
            mats[name] = make_material(name, self.palette[name], (sheet_colors or {}).get(name))
        objs = []
        for p in self.parts:
            if not p.faces:
                continue
            used = []
            for f in p.faces:
                if f[1] not in used:
                    used.append(f[1])
            bm = bmesh.new()
            bv = [bm.verts.new(to_blender(v - p.pivot)) for v in p.verts]
            for (idx, mat, sm) in p.faces:
                try:
                    face = bm.faces.new([bv[i] for i in idx])
                except ValueError:
                    continue
                face.material_index = used.index(mat)
                face.smooth = sm
            bm.normal_update()
            bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
            for e in bm.edges:
                if len(e.link_faces) == 2:
                    e.smooth = e.calc_face_angle(0.0) < SHARP_ANGLE
            bmesh.ops.triangulate(bm, faces=list(bm.faces), quad_method="BEAUTY", ngon_method="BEAUTY")
            me = bpy.data.meshes.new(p.name)
            bm.to_mesh(me)
            bm.free()
            for name in used:
                me.materials.append(mats[name])
            ob = bpy.data.objects.new(p.name, me)
            ob.location = to_blender(p.pivot)
            bpy.context.scene.collection.objects.link(ob)
            objs.append(ob)
        for (name, pos) in self.markers:
            em = bpy.data.objects.new(name, None)
            em.empty_display_size = 0.1
            em.location = to_blender(pos)
            bpy.context.scene.collection.objects.link(em)
            objs.append(em)
        return objs

    def export(self, out_dir):
        self.build_scene()
        path = os.path.join(out_dir, self.name + ".glb")
        export_glb(path)
        return path


def export_glb(path, animations=False):
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", export_yup=True, export_apply=False,
        export_animations=animations, export_cameras=False, export_lights=False,
        export_extras=False, export_texcoords=False, export_tangents=False,
        export_materials="EXPORT", use_selection=False)


def to_blender(v):
    return Vector((v.x, -v.z, v.y))


def reset_scene():
    for coll in (bpy.data.objects, bpy.data.meshes, bpy.data.materials, bpy.data.cameras,
                 bpy.data.lights, bpy.data.armatures, bpy.data.actions):
        for item in list(coll):
            coll.remove(item)


def make_material(name, spec, sheet_color=None):
    hexc, rough, metal = spec[0], spec[1], spec[2]
    emit = spec[3] if len(spec) > 3 else 0.0
    rgb = hex_rgb(hexc)
    lin = tuple(srgb_to_linear(c) for c in rgb)
    mat = bpy.data.materials.new(name)
    try:
        mat.use_nodes = True
    except Exception:
        pass
    bsdf = None
    for n in mat.node_tree.nodes:
        if n.type == "BSDF_PRINCIPLED":
            bsdf = n
    if bsdf is None:
        mat.node_tree.nodes.clear()
        bsdf = mat.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
        out = mat.node_tree.nodes.new("ShaderNodeOutputMaterial")
        mat.node_tree.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    bsdf.inputs["Base Color"].default_value = (lin[0], lin[1], lin[2], 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if emit > 0.0:
        bsdf.inputs["Emission Color"].default_value = (lin[0], lin[1], lin[2], 1.0)
        bsdf.inputs["Emission Strength"].default_value = emit
    sc = hex_rgb(sheet_color) if sheet_color else rgb
    mat.diffuse_color = (srgb_to_linear(sc[0]), srgb_to_linear(sc[1]), srgb_to_linear(sc[2]), 1.0)
    mat.roughness = rough
    mat.metallic = metal * 0.5
    return mat


def render_sheet(path, lo, hi, yaw_deg=28.0, pitch_deg=48.0, res=640, color_type="MATERIAL"):
    """Workbench render of the current scene from a game-like angle (contact sheets)."""
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    sh = scene.display.shading
    sh.light = "STUDIO"
    sh.color_type = color_type
    sh.show_object_outline = True
    sh.object_outline_color = (0.02, 0.02, 0.03)
    sh.show_cavity = True
    sh.cavity_type = "BOTH"
    sh.show_shadows = True
    sh.shadow_intensity = 0.35
    sh.show_specular_highlight = False
    scene.display.render_aa = "8"
    world = bpy.data.worlds.get("nb_sheet") or bpy.data.worlds.new("nb_sheet")
    world.color = (0.035, 0.04, 0.055)
    scene.world = world
    scene.render.film_transparent = False
    scene.render.resolution_x = res
    scene.render.resolution_y = res
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "Standard"
    centre = (lo + hi) * 0.5
    size = (hi - lo).length
    cam_data = bpy.data.cameras.new("sheet_cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = size * 0.95
    cam = bpy.data.objects.new("sheet_cam", cam_data)
    scene.collection.objects.link(cam)
    yaw = math.radians(yaw_deg)
    pitch = math.radians(pitch_deg)
    d = size * 3.0
    off = Vector((math.sin(yaw) * math.cos(pitch), math.sin(pitch), math.cos(yaw) * math.cos(pitch))) * d
    cam.location = to_blender(centre + off)
    look = to_blender(centre) - cam.location
    cam.rotation_euler = look.to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
