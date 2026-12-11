"""Offline decision eval (harness/halo_task) on ruleset v2, and v1 left as it was.

tests/fixtures/halo_v2_training_decisions.json holds ten recorded decisions of scripted v2 players from TRAINING
games (league_v2r_g1, training seeds; observations trimmed, system prompt replaced by a placeholder). It is test
data only, never eval items. Rule facts are read from game/data/v2 here too, so balance changes do not break these
tests; no cost or effect is asserted.
"""
from __future__ import annotations

import contextlib
import copy
import gzip
import importlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

from helpers import HARNESS, write_rows

sys.path.insert(0, str(HARNESS / "halo_task"))
import items as it_mod  # noqa: E402
import run_batch  # noqa: E402
import score  # noqa: E402
import sync_to_halo  # noqa: E402
from common import GAME_DIR, eval_seed_range, is_eval_seed  # noqa: E402
from test_halo_task import teacher_trace  # noqa: E402

eval_mod = importlib.import_module("eval")   # halo_task/eval.py

FIXTURE = json.loads((Path(__file__).resolve().parent / "fixtures" / "halo_v2_training_decisions.json").read_text())
TOOLS_V1 = score.tools_by_name(json.loads((HARNESS / "halo_task" / "tools.json").read_text()))
TOOLS_V2 = score.tools_by_name(json.loads((HARNESS / "halo_task" / "tools_v2.json").read_text()))
RULES = it_mod.load_rules_v2()
TECH = {k: v for k, v in RULES["tech"].items() if not k.startswith("_")}
METRICS = ("agreement", "valid_call_rate", "clean_rate", "parse_rate", "plan_rate")
V1_STATE_KEYS = {"map", "own_start", "enemy_start", "brass", "units", "idle_workers", "buildings", "trainable",
                 "build_types", "build_spots", "enemies", "enemy_buildings", "nodes", "threats_near_hq"}


def reply(*calls, plan="PLAN: hold."):
    return {"content": plan, "tool_calls": [{"function": {"name": n, "arguments": a}} for n, a in calls]}


def ref_reply(item):
    return reply(*[(c["tool"], {k: v for k, v in c.items() if k != "tool"}) for c in item["reference"]])


def v2_items():
    return [it_mod.item_from_decision(r["match_start"], r["decision"]) for r in FIXTURE["rows"]]


def item_for(cover: str) -> dict:
    row = next(r for r in FIXTURE["rows"] if cover in r["covers"])
    return it_mod.item_from_decision(row["match_start"], row["decision"])


def check(state, name, args, tools=TOOLS_V2):
    ok, err, _ = score.validate({"name": name, "arguments": args}, state, tools)
    return err if not ok else "ok"


def doctrines_of(faction: str) -> list[str]:
    return sorted(t for t, v in TECH.items() if v.get("doctrine") and v.get("faction", faction) == faction)


class ItemsV2Test(unittest.TestCase):
    def test_items_carry_ruleset_and_data_facts(self):
        bdata = {k: v for k, v in RULES["buildings"].items() if not k.startswith("_")}
        for it, row in zip(v2_items(), FIXTURE["rows"]):
            self.assertFalse(is_eval_seed(it["seed"]), "the fixture must hold training games only")
            self.assertEqual((it["ruleset"], it["state"]["ruleset"]), ("v2", "v2"))
            self.assertEqual(it["map"], row["decision"]["obs"]["map"]["name"])
            st = it["state"]
            self.assertTrue(V1_STATE_KEYS <= set(st))
            self.assertEqual(st["doctrines"], sorted(t for t, v in TECH.items() if v.get("doctrine")))
            self.assertEqual(st["footprints"], {k: [v["w"], v["h"]] for k, v in sorted(bdata.items()) if v.get("buildable")})
            self.assertEqual(set(st["anchors"]), {k for k, v in bdata.items() if v.get("buildable") and v.get("anchor_radius", 0) > 0})
            self.assertTrue(st["armed_types"] and all(
                any(isinstance(fe, dict) and fe.get("dmg", 0) > 0 for fe in bdata[t].values()) for t in st["armed_types"]))
        # the decisions' observations say v2 too, so callers of state_index (relabel.py) get the v2 index
        self.assertEqual(it_mod.state_index(FIXTURE["rows"][0]["decision"]["obs"])["ruleset"], "v2")

    def test_reference_scores_full(self):
        items = v2_items()
        rows = [score.score_item(it, ref_reply(it), TOOLS_V2) for it in items]
        for it, r in zip(items, rows):
            self.assertEqual((r["agreement"], r["n_valid"], r["errors"]), (1.0, r["n_calls"], []), it["reference"])
        agg = score.aggregate(rows)
        self.assertEqual({m: agg[m] for m in METRICS}, {m: 1.0 for m in METRICS})
        self.assertEqual(agg["errors"], {})
        cats = {c for it in items for c in it["reference_intent"]}
        for want in ("ability:jam", "ability:hijack", "ability:sweep", "build:sensor", "build:turret", "build:depot",
                     "build:factory"):
            self.assertIn(want, cats)
        self.assertTrue(any(c.startswith("research:") for c in cats))
        self.assertEqual(item_for("research_doctrine")["reference_intent"],
                         sorted(["research:" + item_for("research_doctrine")["reference"][0]["tech"], "army:engage:home"]))

    def test_build_pool_reads_gz_traces_and_guards(self):
        tmp = Path(tempfile.mkdtemp())
        (tmp / "v2").mkdir()
        by_match = {}
        for r in FIXTURE["rows"]:
            by_match.setdefault(r["match_start"]["match_id"], [r["match_start"]]).append(r["decision"])
        for mid, rows in by_match.items():
            with gzip.open(tmp / "v2" / f"{mid}.jsonl.gz", "wt") as f:
                for row in rows:
                    f.write(json.dumps(row) + "\n")
        pool = it_mod.build_pool([tmp / "v2"], None)
        self.assertEqual(len(pool), len(FIXTURE["rows"]))
        self.assertEqual(it_mod.items_ruleset(pool), "v2")
        with self.assertRaises(ValueError):   # training seeds: never eval items
            it_mod.build_pool([tmp / "v2"], eval_seed_range())
        write_rows(tmp / "v1" / "g.jsonl", teacher_trace(eval_seed_range()[0]))
        with self.assertRaises(ValueError):   # one item file never mixes rulesets
            it_mod.build_pool([tmp / "v1", tmp / "v2"], None)
        with self.assertRaises(ValueError):   # the trace and the decision disagree on the ruleset
            it_mod.ruleset_of({"config": {"ruleset": "v1"}}, FIXTURE["rows"][0]["decision"])


class ScoreV2Test(unittest.TestCase):
    def test_invalid_research(self):
        it = item_for("research_doctrine")
        st, fac = it["state"], it["faction"]
        lab = next(k for k in st["research"])
        mine, theirs = doctrines_of(fac), [t for t in TECH if TECH[t].get("doctrine") and TECH[t].get("faction") not in (None, fac)]
        hq = next(k for k, v in st["buildings"].items() if v["type"] == "hq")
        cases = [
            ({"building": int(lab), "tech": "laser_beams"}, "bad_type:tech"),          # unknown tech
            ({"building": int(lab), "tech": theirs[0]}, "cannot_research"),           # the other faction's doctrine
            ({"building": int(hq), "tech": mine[0]}, "cannot_research"),              # not a lab
            ({"building": 4242, "tech": mine[0]}, "unknown_building"),
            ({"building": int(lab)}, "missing:tech"),
        ]
        for args, err in cases:
            self.assertEqual(check(st, "research", args), err, args)
        self.assertEqual(check(st, "research", {"building": int(lab), "tech": mine[0]}), "ok")
        # no finished lab: the lab is still under construction
        un = item_for("unfinished_lab")["state"]
        ulab = next(k for k, v in un["buildings"].items() if not v["done"] and k not in un["research"])
        self.assertEqual(check(un, "research", {"building": int(ulab), "tech": mine[0]}), "unfinished")
        # a second doctrine once one is chosen (done here), and a tech already done
        after = item_for("research_after_doctrine")["state"]
        chosen = after["tech"]["doctrine"]
        lab2 = next(k for k in after["research"])
        other = next(t for t in mine if t != chosen)
        self.assertEqual(check(after, "research", {"building": int(lab2), "tech": other}), "doctrine_taken")
        self.assertEqual(check(after, "research", {"building": int(lab2), "tech": chosen}), "tech_done")
        # in one reply: the game applies calls in order (one research per lab, one doctrine, each tech once)
        two = copy.deepcopy(st)
        two["buildings"]["999"] = {"type": "lab", "done": True}
        two["research"]["999"] = list(st["research"][lab])
        item2 = dict(it, state=two)
        cases = [
            ([("research", {"building": int(lab), "tech": mine[0]}), ("research", {"building": 999, "tech": mine[1]})], "doctrine_taken"),
            ([("research", {"building": int(lab), "tech": mine[0]}), ("research", {"building": int(lab), "tech": mine[1]})], "busy"),
            ([("research", {"building": int(lab), "tech": mine[0]}), ("research", {"building": 999, "tech": mine[0]})], "tech_busy"),
        ]
        for calls, err in cases:
            r = score.score_item(item2, reply(*calls), TOOLS_V2)
            self.assertEqual((r["n_calls"], r["n_valid"], r["errors"]), (2, 1, [err]), calls)
            agg = score.aggregate([r])
            self.assertEqual((agg["valid_call_rate"], agg["clean_rate"]), (0.5, 0.0))
        self.assertEqual(it["state"]["research"], st["research"])   # scoring never changes the item

    def test_abilities(self):
        st = item_for("ability_hijack")["state"]
        hij = next(k for k, v in st["abilities"].items() if v["ability"] == "hijack" and v["ready"])
        jam_wait = next(k for k, v in st["abilities"].items() if v["ability"] == "jam" and not v["ready"])
        worker = next(k for k, v in st["enemy_types"].items() if v == "worker")
        armed = next(k for k, v in st["enemy_types"].items() if v in st["armed_types"])
        u = int(hij)
        cases = [
            ({"unit": u, "ability": "hijack", "target": int(worker)}, "ok"),
            ({"unit": u, "ability": "hijack", "target": int(armed)}, "bad_target"),
            ({"unit": u, "ability": "hijack", "target": 4242}, "unknown_target"),
            ({"unit": u, "ability": "hijack"}, "missing:target"),
            ({"unit": u, "ability": "hijack", "target": int(worker), "x": 3}, "missing:y"),
            ({"unit": u, "ability": "jam", "target": int(armed)}, "no_ability"),
            ({"unit": u, "ability": "sweep", "x": 3, "y": 3}, "no_ability"),
            ({"unit": u, "ability": "emp", "target": int(worker)}, "bad_type:ability"),
            ({"unit": int(jam_wait), "ability": "jam", "target": int(armed)}, "not_ready"),
            ({"unit": 4242, "ability": "hijack", "target": int(worker)}, "unknown_unit"),
        ]
        for args, err in cases:
            self.assertEqual(check(st, "use_ability", args), err, args)
        jam = item_for("ability_jam")["state"]
        tank = next(k for k, v in jam["abilities"].items() if v["ability"] == "jam" and v["ready"])
        unarmed = next(k for k, v in jam["enemy_types"].items() if v not in jam["armed_types"])
        self.assertEqual(check(jam, "use_ability", {"unit": int(tank), "ability": "jam", "target": int(unarmed)}), "bad_target")
        sw = item_for("ability_sweep")["state"]
        hq = next(k for k, v in sw["abilities"].items() if v["ability"] == "sweep")
        w, h = sw["map"]
        self.assertEqual(check(sw, "use_ability", {"unit": int(hq), "ability": "sweep", "x": w - 1, "y": 0}), "ok")
        self.assertEqual(check(sw, "use_ability", {"unit": int(hq), "ability": "sweep"}), "missing:x")
        self.assertEqual(check(sw, "use_ability", {"unit": int(hq), "ability": "sweep", "x": w, "y": 1}), "off_map")

    def test_build(self):
        # resume: an unattended own site of that type is free to any worker; a site with a builder is not
        res = item_for("build_resume")["state"]
        workers = [int(k) for k, v in res["units"].items() if v == "worker"]
        free = next(v for v in res["buildings"].values() if not v["done"] and v["builder"] is None)
        busy = next(v for v in res["buildings"].values() if not v["done"] and v["builder"] is not None)
        bare = dict(res, accepted_builds=[])
        other = next(w for w in workers if w != busy["builder"])
        self.assertEqual(check(bare, "build", {"unit": other, "building": free["type"], "x": free["tile"][0], "y": free["tile"][1]}), "ok")
        self.assertEqual(check(bare, "build", {"unit": other, "building": busy["type"], "x": busy["tile"][0], "y": busy["tile"][1]}), "site_busy")
        soldier = next(int(k) for k, v in res["units"].items() if v != "worker")
        self.assertEqual(check(bare, "build", {"unit": soldier, "building": free["type"], "x": 1, "y": 1}), "not_a_worker")
        # sensor (1x1): any listed spot fits it; the reference's unlisted tile is valid only because the game accepted it
        sen = item_for("build_sensor")
        ref = next(c for c in sen["reference"] if c["tool"] == "build")
        bare = dict(sen["state"], accepted_builds=[])
        args = {k: v for k, v in ref.items() if k != "tool"}
        self.assertEqual(check(sen["state"], "build", args), "ok")
        self.assertEqual(check(bare, "build", args), "bad_spot")
        for pts in bare["spots"].values():
            self.assertEqual(check(bare, "build", dict(args, x=pts[0][0], y=pts[0][1])), "ok")
        # turret: a listed 2x2 spot, or a bigger listed spot near an anchor; never far from every anchor
        tur = item_for("build_turret")
        bare = dict(tur["state"], accepted_builds=[])
        w = next(c["unit"] for c in tur["reference"] if c["tool"] == "build")
        fw, fh = bare["footprints"]["turret"]
        small = next(k for k in bare["spots"] if score._size(k) == (fw, fh))
        x, y = bare["spots"][small][0]
        self.assertEqual(check(bare, "build", {"unit": w, "building": "turret", "x": x, "y": y}), "ok")
        anchor = bare["anchors"]["turret"]
        far = next(s for s in bare["expansions"]["sites"] if all(
            (px - s[0] - fw / 2) ** 2 + (py - s[1] - fh / 2) ** 2 > anchor["radius"] ** 2 for px, py in anchor["points"]))
        self.assertEqual(check(bare, "build", {"unit": w, "building": "turret", "x": far[0], "y": far[1]}), "bad_spot")
        big = next(t for t, f in bare["footprints"].items() if f[0] > fw and t in bare["build_types"])
        self.assertEqual(check(bare, "build", {"unit": w, "building": big, "x": x, "y": y}), "bad_spot")
        # depot at a free expansion site; a type the faction cannot build
        exp = item_for("build_expansion")
        bare = dict(exp["state"], accepted_builds=[])
        c = next(c for c in exp["reference"] if c["tool"] == "build")
        self.assertIn([c["x"], c["y"]], bare["expansions"]["sites"])
        self.assertEqual(check(bare, "build", {k: v for k, v in c.items() if k != "tool"}), "ok")
        missing = next(t for t in bare["footprints"] if t not in bare["build_types"])
        self.assertEqual(check(bare, "build", dict({k: v for k, v in c.items() if k != "tool"}, building=missing)), "cannot_build")

    def test_v1_tools_and_index_unchanged(self):
        start, decs = {"match_id": "g", "seed": eval_seed_range()[0]}, teacher_trace(eval_seed_range()[0])[1:]
        v1 = [it_mod.item_from_decision(start, d) for d in decs]
        for it in v1:
            self.assertNotIn("ruleset", it)
            self.assertNotIn("map", it)
            self.assertEqual(set(it["state"]), V1_STATE_KEYS)
        st = v1[0]["state"]
        self.assertEqual(check(st, "research", {"building": 9, "tech": "weapons"}, TOOLS_V1), "unknown_tool")
        self.assertEqual(check(st, "build", {"unit": 22, "building": "turret", "x": 1, "y": 1}, TOOLS_V1), "bad_type:building")
        r = score.score_item(v1[2], reply(("train", {"building": 9, "unit": "infantry"}), ("gather", {"units": [22], "node": 55})), TOOLS_V1)
        self.assertEqual(r, {"id": v1[2]["id"], "parsed": True, "n_calls": 2, "n_valid": 2, "errors": [], "plan": True,
                             "intent": ["gather", "train:infantry"], "agreement": 2 / 3})


class EvalV2Test(unittest.TestCase):
    class Echo:
        """Backend stub: answers every prompt with its item's reference decision."""

        def __init__(self, items):
            self.items, self.tools = items, None

        def generate(self, prompts, tools, seed):
            self.tools = tools
            return [ref_reply(it) for it in self.items[: len(prompts)]]

    def run_eval(self, items):
        tmp = Path(tempfile.mkdtemp())
        it_mod.write_jsonl(tmp / "eval.jsonl", items)
        echo = self.Echo(items)
        orig = eval_mod.build_backend
        eval_mod.build_backend = lambda a: echo
        try:
            buf = io.StringIO()
            with contextlib.redirect_stdout(buf), contextlib.redirect_stderr(io.StringIO()):
                eval_mod.main(["--items", str(tmp / "eval.jsonl"), "--seeds", "0", "--backend", "openai"])
        finally:
            eval_mod.build_backend = orig
        return json.loads(buf.getvalue()), echo.tools

    def test_eval_picks_tools_by_ruleset_and_refuses_mixed(self):
        v2 = v2_items()
        out, tools = self.run_eval(v2)
        self.assertEqual(out["ruleset"], "v2")
        self.assertEqual(tools, json.loads((HARNESS / "halo_task" / "tools_v2.json").read_text()))
        self.assertEqual({m: out["mean"][m] for m in METRICS}, {m: 1.0 for m in METRICS})
        start, decs = {"match_id": "g", "seed": eval_seed_range()[0]}, teacher_trace(eval_seed_range()[0])[1:]
        v1 = [it_mod.item_from_decision(start, d) for d in decs]
        out, tools = self.run_eval(v1)
        self.assertNotIn("ruleset", out)
        self.assertEqual(tools, json.loads((HARNESS / "halo_task" / "tools.json").read_text()))
        self.assertEqual(out["agreement"], 1.0)
        with self.assertRaises(SystemExit):
            self.run_eval(v1 + v2)
        bad = copy.deepcopy(v2[0])
        bad["state"].pop("ruleset")
        with self.assertRaises(ValueError):   # item and state index disagree
            score.score_item(bad, ref_reply(bad), TOOLS_V2)

    def test_tools_v2_copy_matches_game(self):
        self.assertEqual(json.loads((HARNESS / "halo_task" / "tools_v2.json").read_text()),
                         json.loads((GAME_DIR / "ai" / "tools_v2.json").read_text()))
        self.assertIn("research", TOOLS_V2)


class BatchAndSyncTest(unittest.TestCase):
    def test_eval_items_v2_batch(self):
        v1 = json.loads((HARNESS / "batches" / "eval_items.json").read_text())
        b = json.loads((HARNESS / "batches" / "eval_items_v2.json").read_text())
        self.assertEqual(b["purpose"], "eval")
        self.assertEqual((b["base_config"]["ruleset"], b["base_config"]["map"]), ("v2", "pool"))
        jobs = run_batch.expand_jobs(b, Path("/tmp/x"))
        seeds = sorted({j["seed"] for j in jobs})
        self.assertTrue(all(is_eval_seed(s) for s in seeds))
        v1_seeds = set(run_batch.expand_seeds(v1["seeds"]))
        self.assertFalse(v1_seeds & set(seeds))
        # same reference-player design as v1: same pairings and levels, every seat records the v2 rules-only prompt
        self.assertEqual([(p["name"], p["p0"]["level"], p["p1"]["level"]) for p in b["pairings"]],
                         [(p["name"], p["p0"]["level"], p["p1"]["level"]) for p in v1["pairings"]])
        self.assertEqual(b["factions"], v1["factions"])
        for j in jobs:
            self.assertEqual((j["config"]["ruleset"], j["config"]["map"]), ("v2", "pool"))
            for pl in j["config"]["players"]:
                rp = pl["controller"]["record_prompt"]
                self.assertEqual((pl["controller"]["type"], rp["ruleset"], rp["advisor"]), ("scripted", "v2", False))
        pool = json.loads((GAME_DIR / "data" / "v2" / "rules.json").read_text())["map_pool"]
        per_map = [sum(1 for s in seeds if s % len(pool) == i) for i in range(len(pool))]
        self.assertEqual(len(set(per_map)), 1, per_map)   # every pool map gets the same number of seeds

    def test_sync_lists_v2_files(self):
        for f in ("halo_task/tools_v2.json", "batches/eval_items_v2.json"):
            self.assertIn(f, sync_to_halo.FILES)
        for f in sync_to_halo.FILES:
            self.assertTrue((HARNESS / f).exists(), f)


if __name__ == "__main__":
    unittest.main()
