"""Point the art manifest's model entries at the Neon Brass GLBs (#49).

    python3 game/assets/tools/blender/nb_manifest.py

Reads nb_models.stats.json and nb_characters.stats.json (written by the two generators) and rewrites the listed "model.*"
lines of game/ui/art_manifest.json: `fit` / `height` come from the generated bounds, so a
geometry change needs no hand edit. The entry that was there before (the Kenney kit
stand-in) is kept in a `legacy` field; `-- --look-off=models` switches back to it. Safe
to re-run: an existing `legacy` is carried over untouched and other lines are not changed.
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
MANIFEST = os.path.join(HERE, "..", "..", "..", "ui", "art_manifest.json")
RES = "res://assets/models/neon_brass/"
WARM = ["#ffb45a", 1.2]
# Hackers characters: thin weak rim, no flat team light, so their own colours read
HACKER_RIM = {"intensity": 0.2, "power": 5.0, "base": 0.0}
# tank panels painted in the team colour: a dim team light on a dark base, not neon
TEAM_PAINT = {"teampaint": 0.5}
WORKER = {"idle": "idle", "move": "walk", "work": "work"}
SOLDIER = {"idle": "idle", "move": "walk", "attack": "shoot"}

# id: (model name, extra fields)
ENTRIES = {
    "model.building.hq.hackers": ("hq_hackers", {
        "team": ["team"], "emit": {"glow": WARM}, "height": 2.7,
        "note": "Signal Den: brick telegraph exchange, lattice mast, dishes. Vents are marker nodes."}),
    "model.building.hq.suits": ("hq_suits", {
        "team": ["team"], "team_glow": {"glass": 0.22},
        "note": "Corporate Tower: stepped dark stone, brass inlay, gear seal, neon crown."}),
    "model.building.barracks.hackers": ("barracks_hackers", {
        "team": ["team"], "height": 1.7,
        "note": "Rig Shop: corrugated shed with a patched gable roof and neon eaves."}),
    "model.building.barracks.suits": ("barracks_suits", {
        "team": ["team"], "team_glow": {"glass": 0.22},
        "note": "Security Lobby: riveted bank block, revolving doors, searchlights, skylight."}),
    "model.building.factory.hackers": ("factory_hackers", {
        "team": ["team"], "height": 2.3,
        "note": "Boiler Garage: garage under a riveted boiler with three stacks."}),
    "model.building.factory.suits": ("factory_suits", {
        "team": ["team"], "height": 2.3,
        "note": "Armour Works: steel plinth, brass press, gantry crane, three stacks."}),
    "model.resource.brass_node": ("brass_node", {
        "emit": {"crystal": ["#ffa933", 1.6]},
        "note": "Brass ore: dark boulders, brass seams, glowing crystal clusters."}),
    "model.unit.tank.hackers": ("tank_hackers", {
        "footprint": 1.6, "team_energy": 0.9, "team": ["team"], "team_glow": TEAM_PAINT, "turret": {"node": "Turret"},
        "legs": {"nodes": ["LegL", "LegR"], "swing": 26, "stride": 0.77, "max_rate": 2.4},
        "note": "Rattletrap: boiler walker with a dish emitter. Hull + Turret nodes, faces +X."}),
    "model.unit.tank.suits": ("tank_suits", {
        "footprint": 1.9, "team_energy": 0.9, "team": ["team"], "team_glow": TEAM_PAINT, "turret": {"node": "Turret"},
        "note": "Brassback: brass tracked tank, twin guns. Hull + Turret nodes, faces +X."}),
    "model.unit.worker.hackers": ("worker_hackers", {
        "team": ["team"], "team_energy": 1.1, "vertex_color": ["paint"], "rim": HACKER_RIM, "anims": WORKER, "carry": [-0.42, 0.5, 0],
        "note": "Tinker: overalls, goggles, brass pack with a team lamp, wrench. Faces +X."}),
    "model.unit.worker.suits": ("worker_suits", {
        "team": ["team"], "team_energy": 1.1, "vertex_color": ["paint"], "anims": WORKER, "carry": [-0.36, 0.5, 0],
        "note": "Clerk-Unit: black office robot, brass mask and gears, toolbox. Faces +X."}),
    "model.unit.infantry.hackers": ("infantry_hackers", {
        "team": ["team"], "team_energy": 1.1, "vertex_color": ["paint"], "rim": HACKER_RIM, "anims": SOLDIER,
        "note": "Cutout: hooded scavenger with a long brass rifle. Faces +X."}),
    "model.unit.infantry.suits": ("infantry_suits", {
        "team": ["team"], "team_energy": 1.1, "vertex_color": ["paint"], "anims": SOLDIER,
        "note": "Enforcer: long coat, brass helmet and pauldrons, heavy rifle. Faces +X."}),
}


def main():
    stats = json.load(open(os.path.join(HERE, "nb_models.stats.json")))
    stats.update(json.load(open(os.path.join(HERE, "nb_characters.stats.json"))))
    lines = open(MANIFEST).read().split("\n")
    done = set()
    for i, line in enumerate(lines):
        key = line.strip().split('":', 1)[0].lstrip('"')
        if key not in ENTRIES:
            continue
        name, extra = ENTRIES[key]
        st = stats[name]
        body = line.strip()
        comma = body.endswith(",")
        old = json.loads(body.rstrip(",").split(":", 1)[1])
        legacy = old.get("legacy", old)
        e = {"path": RES + name + ".glb", "center": False}
        size = [st["max"][k] - st["min"][k] for k in range(3)]
        if key.startswith("model.building"):
            e["fit"] = st["fit"]
        elif key.startswith("model.resource"):
            e["fit"] = round(max(size[0], size[2]), 4)
        else:
            e["height"] = st["height"]
        for k, v in extra.items():
            e[k] = v
        if "stride" in st:
            e["stride"] = st["stride"]
            if "shoot" in st["clips"]:
                e["shot_clip"] = True
        e["legacy"] = legacy
        indent = line[:len(line) - len(line.lstrip())]
        lines[i] = "%s%s: %s%s" % (indent, json.dumps(key), json.dumps(e), "," if comma else "")
        done.add(key)
    missing = sorted(set(ENTRIES) - done)
    if missing:
        raise SystemExit("not found in the manifest: %s" % missing)
    open(MANIFEST, "w").write("\n".join(lines))
    print("[nb_manifest] updated %d entries" % len(done))


main()
