"""Neon Brass infantry and workers (#49): blocky rigid-skinned characters with clips.

    blender -b --python game/assets/tools/blender/nb_characters.py -- [--only=a,b] [--out=<dir>]
                                                                      [--sheet=<dir>]  (preview renders: two views and one frame per clip)
Writes game/assets/models/neon_brass/<name>.glb and nb_characters.stats.json.

Each character is one armature ("Rig": root, torso, head, arm.L, arm.R, leg.L, leg.R) and
two meshes: "Body" (one material, colours in vertex colours) and "Team" (material `team`,
replaced by the owner's colour in game). Every vertex is weighted to exactly one bone, so
the GL Compatibility path can split it into rigid parts (Models.rigidify). Clips, exported
from NLA tracks: idle, walk, work (workers), shoot (infantry). Characters face +x.

Vertex colours hold the sRGB palette values as they are: the game shows material colours
without the sRGB decode (Mats.col), and vertex colours reach the shader unconverted, so the
two match on both renderers.
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bmesh  # noqa: E402
import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

import nb_kit  # noqa: E402
from nb_kit import Model, hex_rgb, to_blender, xf  # noqa: E402

PALETTE = {"paint": ("#ffffff", 0.7, 0.0), "team": ("#26f2ff", 0.3, 0.0, 1.3)}
FPS = 24

# colours
SKIN = "#d9a47a"
HAIR = "#4a3426"
HAT = "#f0b23c"
CANVAS = "#a8763f"
CANVAS_D = "#6e4c2c"
SHIRT = "#ead7a4"
LEATHER = "#7d5230"
COPPER = "#e08a40"
TIN = "#b0b8ba"
IRON = "#33363e"
OLIVE = "#ecb66a"     # hood: sand, red enough to stay khaki under the blue night light
OLIVE_D = "#b5874e"   # shoulder cape: darker khaki
COATB = "#8a5c34"
TROUSER = "#5e4630"
BLACK = "#24262e"
COAT = "#2e3039"
GOLD = "#ffb040"
GOLD_D = "#c98a34"
STEEL = "#8b93a2"


class Char(Model):
    """Model whose primitives are tagged with the bone that carries them."""

    def __init__(self, name, scale, hip, shoulder, neck, hip_w, shoulder_w):
        super().__init__(name, PALETTE)
        self.k = scale
        self.joints = {
            "root": (0, 0, 0),
            "torso": (0, hip, 0),
            "head": (0, neck, 0),
            "arm.L": (0, shoulder, -shoulder_w),
            "arm.R": (0, shoulder, shoulder_w),
            "leg.L": (0, hip, -hip_w),
            "leg.R": (0, hip, hip_w),
        }
        self.clips = {}

    def bone(self, name):
        self.cur.tag = name


def _legs(m, hip, hip_w, w, d, col, boot, team_band=False):
    for (b, sz) in (("leg.L", -1), ("leg.R", 1)):
        m.bone(b)
        m.box((w, hip - 0.1, d), (0, 0.1, sz * hip_w), col, base=True)
        m.box((w + 0.07, 0.1, d + 0.02), (0.03, 0, sz * hip_w), boot, base=True)
        if team_band:
            m.box((w + 0.02, 0.04, d + 0.02), (0, hip * 0.5, sz * hip_w), "team", base=True)


def tinker():
    """Hackers worker: overalls, goggles, brass pack with a team lamp, wrench."""
    m = Char("worker_hackers", 1.0, 0.34, 0.66, 0.7, 0.09, 0.2)
    _legs(m, 0.34, 0.09, 0.13, 0.14, CANVAS_D, LEATHER)
    m.bone("torso")
    m.box((0.24, 0.36, 0.34), (0, 0.34, 0), CANVAS, base=True, bevel=0.02)
    m.box((0.26, 0.1, 0.36), (0, 0.6, 0), SHIRT, base=True)
    m.box((0.25, 0.05, 0.35), (0, 0.4, 0), LEATHER, base=True)              # belt
    m.box((0.2, 0.36, 0.3), (-0.21, 0.36, 0), COPPER, base=True, bevel=0.03)  # pack
    m.box((0.21, 0.05, 0.31), (-0.21, 0.5, 0), LEATHER, base=True)
    m.cyl(0.025, 0.2, (-0.24, 0.72, -0.1), IRON, seg=5)
    m.box((0.1, 0.12, 0.1), (-0.24, 0.9, -0.1), "team", base=True)           # lamp
    m.bone("head")
    m.box((0.24, 0.22, 0.26), (0.01, 0.7, 0), SKIN, base=True, bevel=0.03)
    m.box((0.27, 0.035, 0.29), (0.0, 0.89, 0), HAT, base=True)                 # hard hat: brim
    m.box((0.2, 0.07, 0.22), (-0.01, 0.92, 0), HAT, base=True, bevel=0.03)
    m.box((0.06, 0.08, 0.24), (0.12, 0.79, 0), IRON, base=True)              # goggles
    m.box((0.03, 0.06, 0.2), (0.15, 0.8, 0), "team", base=True)
    for (b, sz) in (("arm.L", -1), ("arm.R", 1)):
        m.bone(b)
        m.box((0.11, 0.16, 0.1), (0, 0.5, sz * 0.22), SHIRT, base=True)
        m.box((0.12, 0.16, 0.11), (0, 0.34, sz * 0.22), LEATHER, base=True)  # glove
    m.bone("arm.R")
    m.box((0.05, 0.05, 0.05), (0.05, 0.3, 0.22), TIN)
    m.box((0.3, 0.05, 0.05), (0.18, 0.3, 0.22), TIN)                         # wrench
    m.box((0.08, 0.05, 0.12), (0.34, 0.3, 0.22), TIN)
    m.clips = worker_clips()
    return m


def clerk():
    """Suits worker: black office robot, brass mask and joints, toolbox."""
    m = Char("worker_suits", 1.0, 0.34, 0.66, 0.7, 0.09, 0.19)
    _legs(m, 0.34, 0.09, 0.1, 0.11, BLACK, GOLD, team_band=True)
    m.bone("torso")
    m.box((0.2, 0.34, 0.3), (0, 0.34, 0), BLACK, base=True, bevel=0.03)
    m.box((0.22, 0.07, 0.32), (0, 0.44, 0), GOLD, base=True)
    m.box((0.03, 0.05, 0.12), (0.1, 0.58, 0), "team", base=True)             # chest light
    m.gear(0.11, 0.05, (-0.12, 0.54, -0.07), GOLD, teeth=6, rot=(0, 90, 0))
    m.gear(0.08, 0.05, (-0.12, 0.48, 0.09), GOLD_D, teeth=6, rot=(0, 90, 0))
    m.bone("head")
    m.cyl(0.05, 0.04, (0, 0.68, 0), GOLD, seg=6)
    m.cyl(0.15, 0.14, (0, 0.71, 0), BLACK, seg=8)
    m.dome(0.15, (0, 0.85, 0), BLACK, seg=8, rings=2, squash=0.8)
    m.box((0.05, 0.17, 0.2), (0.13, 0.71, 0), GOLD, base=True)               # mask
    for sz in (-1, 1):
        m.box((0.03, 0.05, 0.05), (0.16, 0.8, sz * 0.05), "team", base=True)
        m.cyl(0.04, 0.03, (0, 0.78, sz * 0.15), GOLD, seg=6, rot=(90 * sz, 0, 0))
    m.torus(0.1, 0.022, (0, 0.95, 0), "team", seg=8, tseg=3)                 # halo band, seen from above
    for (b, sz) in (("arm.L", -1), ("arm.R", 1)):
        m.bone(b)
        m.cyl(0.06, 0.06, (0, 0.63, sz * 0.2), GOLD, seg=6)
        m.box((0.08, 0.3, 0.08), (0, 0.34, sz * 0.2), BLACK, base=True)
        m.box((0.1, 0.04, 0.1), (0, 0.4, sz * 0.2), "team", base=True)
        m.box((0.09, 0.06, 0.09), (0, 0.3, sz * 0.2), GOLD, base=True)
    m.bone("arm.R")
    m.box((0.2, 0.13, 0.11), (0.02, 0.14, 0.2), GOLD, base=True, bevel=0.02)  # toolbox
    m.box((0.1, 0.03, 0.03), (0.02, 0.28, 0.2), GOLD_D)
    # office robot at the node: toolbox held low, the free hand tapping at waist height
    m.clips = worker_clips(work=[
        (0, {"torso": (0, 0, 12), "head": (0, 0, 10), "arm.R": (0, 0, 8), "arm.L": (0, 0, 52)}),
        (3, {"torso": (0, 0, 14), "head": (0, 0, 14), "arm.R": (0, 0, 10), "arm.L": (0, 0, 80)}),
        (6, {"torso": (0, 0, 12), "head": (0, 0, 10), "arm.R": (0, 0, 8), "arm.L": (0, 0, 52)}),
        (9, {"torso": (0, 0, 14), "head": (0, -8, 14), "arm.R": (0, 0, 10), "arm.L": (0, 0, 80)}),
        (12, {"torso": (0, 0, 12), "head": (0, 0, 10), "arm.R": (0, 0, 8), "arm.L": (0, 0, 52)})])
    return m


def cutout():
    """Hackers infantry: hooded scavenger, team seams, long brass rifle."""
    m = Char("infantry_hackers", 1.0, 0.42, 0.8, 0.84, 0.1, 0.23)
    _legs(m, 0.42, 0.1, 0.13, 0.14, TROUSER, LEATHER, team_band=True)
    m.bone("torso")
    m.box((0.24, 0.4, 0.36), (0, 0.42, 0), COATB, base=True, bevel=0.02)
    m.cyl(0.3, 0.2, (-0.01, 0.68, 0), OLIVE_D, r2=0.2, seg=8)                  # shoulder cape
    m.box((0.04, 0.3, 0.04), (-0.13, 0.42, 0), "team", base=True)           # spine seam
    m.bone("head")
    m.cyl(0.2, 0.16, (0, 0.84, 0), OLIVE, r2=0.17, seg=8)                    # hood
    m.dome(0.17, (0, 1.0, 0), OLIVE, seg=8, rings=2, squash=0.9)
    m.box((0.06, 0.13, 0.2), (0.13, 0.86, 0), "#16181d", base=True)          # face shadow
    m.box((0.03, 0.03, 0.16), (0.165, 0.93, 0), "team", base=True)           # visor slit
    # arms forward on the rifle (rest pose = aiming); the rifle rides the torso
    m.bone("arm.R")
    m.strut((0, 0.78, 0.23), (0.2, 0.62, 0.16), 0.11, COATB)
    m.strut((0.06, 0.745, 0.21), (0.14, 0.675, 0.18), 0.125, "team", w2=0.125)
    m.bone("arm.L")
    m.strut((0, 0.78, -0.23), (0.34, 0.64, -0.02), 0.11, COATB)
    m.strut((0.12, 0.735, -0.155), (0.2, 0.7, -0.105), 0.125, "team", w2=0.125)
    m.bone("torso")
    m.box((0.5, 0.07, 0.06), (0.36, 0.63, 0.1), COPPER)                      # rifle body
    m.box((0.2, 0.1, 0.07), (0.16, 0.6, 0.1), LEATHER)                       # stock
    m.box((0.26, 0.04, 0.04), (0.72, 0.64, 0.1), IRON)                       # barrel
    m.box((0.16, 0.05, 0.05), (0.38, 0.7, 0.1), TIN)                         # scope
    m.box((0.05, 0.05, 0.05), (0.84, 0.64, 0.1), "team")
    m.clips = infantry_clips()
    return m


def enforcer():
    """Suits infantry: long black coat, brass helmet and pauldrons, heavy rifle."""
    m = Char("infantry_suits", 1.0, 0.42, 0.8, 0.84, 0.1, 0.25)
    _legs(m, 0.42, 0.1, 0.14, 0.15, BLACK, GOLD_D)
    m.bone("torso")
    m.box((0.26, 0.4, 0.4), (0, 0.42, 0), COAT, base=True, bevel=0.02)
    m.cyl(0.3, 0.3, (-0.02, 0.2, 0), COAT, r2=0.2, seg=8)                    # coat skirt
    m.box((0.27, 0.05, 0.41), (0, 0.46, 0), GOLD_D, base=True)               # belt
    m.box((0.04, 0.16, 0.2), (0.13, 0.6, 0), IRON, base=True)                # chest plate
    for sz in (-1, 1):
        m.box((0.22, 0.1, 0.18), (0, 0.76, sz * 0.26), GOLD, base=True, bevel=0.03)  # pauldrons
    m.bone("head")
    m.box((0.22, 0.2, 0.22), (0, 0.84, 0), GOLD, base=True, bevel=0.04)      # helmet
    m.box((0.14, 0.05, 0.24), (-0.01, 1.03, 0), GOLD_D, base=True)           # crest
    m.box((0.04, 0.05, 0.2), (0.11, 0.93, 0), "team", base=True)             # visor
    m.box((0.1, 0.03, 0.06), (-0.02, 1.08, 0), "team", base=True)            # crest light, seen from above
    m.bone("arm.R")
    m.strut((0, 0.78, 0.25), (0.22, 0.62, 0.17), 0.12, COAT)
    m.bone("arm.L")
    m.strut((0, 0.78, -0.25), (0.36, 0.64, -0.02), 0.12, COAT)
    m.bone("torso")
    m.box((0.5, 0.1, 0.08), (0.38, 0.62, 0.1), IRON)                         # rifle body
    m.box((0.2, 0.12, 0.08), (0.14, 0.6, 0.1), BLACK)
    m.box((0.24, 0.05, 0.05), (0.74, 0.63, 0.1), STEEL)                      # barrel
    m.box((0.34, 0.025, 0.04), (0.4, 0.685, 0.1), "team")                    # top rail light
    m.box((0.06, 0.14, 0.06), (0.4, 0.52, 0.1), BLACK)                       # magazine
    m.clips = infantry_clips()
    return m


# ---------------------------------------------------------------- clips
STEP = 42.0   # leg swing each way in the walk, degrees


def stride(hip):
    """Tiles one walk cycle covers: two steps, each the chord of the leg swing."""
    return round(4.0 * hip * math.sin(math.radians(STEP)), 3)


# pose: {bone: (rx, ry, rz) degrees in bone space, optional 4th = (x, y, z) offset}.
# Bones point up with roll 0, so +z swings a hanging limb forward (+x).
def worker_clips(work=None):
    walk = []
    for (f, a) in ((0, 1.0), (4, 0.0), (8, -1.0), (12, 0.0), (16, 1.0)):
        walk.append((f, {"leg.L": (0, 0, STEP * a), "leg.R": (0, 0, -STEP * a),
                         "arm.L": (0, 0, -30 * a), "arm.R": (0, 0, 30 * a),
                         "torso": (0, 0, 5, (0, 0.02 * (1 - abs(a)), 0))}))
    idle = [(0, {"torso": (0, 0, 0), "head": (0, 0, 0)}),
            (24, {"torso": (0, 0, 2), "head": (0, 10, 0), "arm.L": (0, 0, 4), "arm.R": (0, 0, -3)}),
            (48, {"torso": (0, 0, 0), "head": (0, 0, 0)})]
    work = work or [(0, {"torso": (0, 0, 8), "arm.R": (0, 0, 115), "arm.L": (0, 0, 20), "head": (0, 0, 8)}),
            (6, {"torso": (0, 0, 16), "arm.R": (0, 0, 40), "arm.L": (0, 0, 28), "head": (0, 0, 14)}),
            (12, {"torso": (0, 0, 8), "arm.R": (0, 0, 115), "arm.L": (0, 0, 20), "head": (0, 0, 8)})]
    return {"idle": idle, "walk": walk, "work": work}


def infantry_clips():
    walk = []
    for (f, a) in ((0, 1.0), (4, 0.0), (8, -1.0), (12, 0.0), (16, 1.0)):
        walk.append((f, {"leg.L": (0, 0, STEP * a), "leg.R": (0, 0, -STEP * a),
                         "torso": (0, 5 * a, 4, (0, 0.02 * (1 - abs(a)), 0)), "head": (0, -5 * a, 0)}))
    idle = [(0, {"torso": (0, 0, 0), "head": (0, 0, 0)}),
            (24, {"torso": (0, 3, 1), "head": (0, -14, 0)}),
            (48, {"torso": (0, 0, 0), "head": (0, 0, 0)})]
    # one shot: kick back, settle (plays once per shot, see `shot_clip` in the manifest)
    shoot = [(0, {"torso": (0, 0, 0)}),
             (2, {"torso": (0, 0, -12, (-0.07, 0, 0)), "head": (0, 0, 6)}),
             (7, {"torso": (0, 0, 2)}),
             (10, {"torso": (0, 0, 0)})]
    return {"idle": idle, "walk": walk, "shoot": shoot}


BONES = ["root", "torso", "head", "arm.L", "arm.R", "leg.L", "leg.R"]
PARENT = {"torso": "root", "head": "torso", "arm.L": "torso", "arm.R": "torso", "leg.L": "root", "leg.R": "root"}


def build(m, sheet=False):
    """Armature + Body / Team meshes + NLA clips in the Blender scene."""
    nb_kit.reset_scene()
    scene = bpy.context.scene
    scene.render.fps = FPS
    arm = bpy.data.armatures.new("Rig")
    rig = bpy.data.objects.new("Rig", arm)
    scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for b in BONES:
        eb = arm.edit_bones.new(b)
        head = to_blender(Vector(m.joints[b]))
        eb.head = head
        eb.tail = head + Vector((0, 0, 0.12))
        eb.roll = 0.0
    for b, p in PARENT.items():
        arm.edit_bones[b].parent = arm.edit_bones[p]
    bpy.ops.object.mode_set(mode="OBJECT")

    part = m.parts[0]
    mats = {
        "Body": nb_kit.make_material("paint", PALETTE["paint"]),
        "Team": nb_kit.make_material("team", PALETTE["team"], "#26f2ff"),
    }
    for obj_name in ("Body", "Team"):
        bm = bmesh.new()
        col = bm.loops.layers.float_color.new("Col") if obj_name == "Body" else None
        remap = {}
        tags = []
        for (idx, mat, sm) in part.faces:
            if (mat == "team") != (obj_name == "Team"):
                continue
            vs = []
            for i in idx:
                if i not in remap:
                    remap[i] = bm.verts.new(to_blender(part.verts[i]))
                    tags.append(part.vtags[i])
                vs.append(remap[i])
            try:
                face = bm.faces.new(vs)
            except ValueError:
                continue
            face.smooth = sm
            if col is not None:
                c = hex_rgb(mat)
                for loop in face.loops:
                    loop[col] = (c[0], c[1], c[2], 1.0)
        bm.normal_update()
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        for e in bm.edges:
            if len(e.link_faces) == 2:
                e.smooth = e.calc_face_angle(0.0) < nb_kit.SHARP_ANGLE
        bmesh.ops.triangulate(bm, faces=list(bm.faces), quad_method="BEAUTY", ngon_method="BEAUTY")
        me = bpy.data.meshes.new(obj_name)
        bm.to_mesh(me)
        bm.free()
        me.materials.append(mats[obj_name])
        if obj_name == "Body":
            me.color_attributes.active_color = me.color_attributes["Col"]
            me.color_attributes.render_color_index = 0
            if sheet:
                me.materials[0].diffuse_color = (1, 1, 1, 1)
        ob = bpy.data.objects.new(obj_name, me)
        scene.collection.objects.link(ob)
        groups = {}
        for vi, tag in enumerate(tags):
            if tag not in groups:
                groups[tag] = ob.vertex_groups.new(name=tag)
            groups[tag].add([vi], 1.0, "REPLACE")
        ob.parent = rig
        mod = ob.modifiers.new("Armature", "ARMATURE")
        mod.object = rig

    ad = rig.animation_data_create()
    last = 0
    for pb in rig.pose.bones:
        pb.rotation_mode = "XYZ"
    for name, keys in m.clips.items():
        act = bpy.data.actions.new(name)
        ad.action = act
        for (frame, pose) in keys:
            last = max(last, frame)
            for pb in rig.pose.bones:
                spec = pose.get(pb.name, (0, 0, 0))
                pb.rotation_euler = [math.radians(a) for a in spec[:3]]
                off = spec[3] if len(spec) > 3 else (0, 0, 0)
                # offsets are given in Godot axes; bones point up: bone x = x, y = up, z = -(-z)
                pb.location = (off[0], off[1], off[2])
                pb.keyframe_insert("rotation_euler", frame=frame)
                pb.keyframe_insert("location", frame=frame)
        slot = ad.action_slot if hasattr(ad, "action_slot") else None
        ad.action = None
        track = ad.nla_tracks.new()
        track.name = name
        strip = track.strips.new(name, 0, act)
        if slot is not None and hasattr(strip, "action_slot"):
            try:
                strip.action_slot = slot
            except Exception:
                pass
    for pb in rig.pose.bones:
        pb.rotation_euler = (0, 0, 0)
        pb.location = (0, 0, 0)
    scene.frame_start = 0
    scene.frame_end = last
    return rig


def export(path):
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", export_yup=True, export_apply=False,
        export_animations=True, export_animation_mode="NLA_TRACKS", export_skins=True,
        export_cameras=False, export_lights=False, export_extras=False,
        export_texcoords=False, export_tangents=False, export_materials="EXPORT",
        export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True,
        export_all_vertex_colors=False, use_selection=False)


BUILDERS = {"worker_hackers": tinker, "worker_suits": clerk, "infantry_hackers": cutout, "infantry_suits": enforcer}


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
    for name, fn in BUILDERS.items():
        if only and name not in only:
            continue
        m = fn()
        st = m.stats()
        st["height"] = round(st["max"][1] - st["min"][1], 4)
        st["clips"] = sorted(m.clips)
        st["stride"] = stride(m.joints["torso"][1])
        st["materials"] = ["paint", "team"]
        stats[name] = st
        build(m)
        export(os.path.join(out_dir, name + ".glb"))
        if sheet_dir:
            os.makedirs(sheet_dir, exist_ok=True)
            lo, hi = m.bounds()
            for (tag, yaw) in (("a", 60.0), ("b", 240.0)):
                build(m, sheet=True)
                nb_kit.render_sheet(os.path.join(sheet_dir, "%s_%s.png" % (name, tag)), lo, hi, yaw_deg=yaw, color_type="VERTEX")
            # one frame of every clip (its second key), to check the poses
            for clip, keys in m.clips.items():
                rig = build(m, sheet=True)
                for tr in rig.animation_data.nla_tracks:
                    tr.mute = tr.name != clip
                bpy.context.scene.frame_set(keys[1][0] if clip != "walk" else keys[0][0])
                nb_kit.render_sheet(os.path.join(sheet_dir, "%s_clip_%s.png" % (name, clip)), lo - Vector((0.2, 0, 0.2)),
                                    hi + Vector((0.2, 0.2, 0.2)), yaw_deg=20.0, pitch_deg=25.0, color_type="VERTEX")
        print("[nb_characters] %s: %d tris, height %.2f" % (name, st["tris"], st["height"]))
    if not only:
        with open(os.path.join(HERE, "nb_characters.stats.json"), "w") as f:
            json.dump(stats, f, indent=1, sort_keys=True)
            f.write("\n")
    print("[nb_characters] done: " + json.dumps({k: v["tris"] for k, v in stats.items()}))


main()
