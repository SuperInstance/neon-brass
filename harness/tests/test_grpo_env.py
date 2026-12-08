"""GRPO branch environment (harness/grpo_env): reward math, reply splitting, client process handling
(against a fake server), the scorer's baseline cache, and the state pool builder."""
from __future__ import annotations

import json
import os
import stat
import sys
import tempfile
import unittest
from pathlib import Path

from helpers import HARNESS, write_rows

sys.path.insert(0, str(HARNESS / "grpo_env"))
import branch_client as bc  # noqa: E402
import build_pool as bp  # noqa: E402
from common import GAME_DIR, eval_seed_range  # noqa: E402

OBS = json.loads((GAME_DIR / "ai" / "dev" / "fixtures" / "under_attack.json").read_text())

FAKE_SERVER = r'''#!/usr/bin/env python3
import json, sys, time
print("Godot Engine banner line", flush=True)
print(json.dumps({"type": "ready"}), flush=True)
for line in sys.stdin:
    line = line.strip()
    if not line:
        break
    r = json.loads(line)
    if r.get("cmd") == "quit":
        break
    if r.get("reply") == "crash":
        sys.exit(3)
    if r.get("reply") == "hang":
        time.sleep(30)
    print("WARNING: noise", flush=True)
    d = 100.0 if r.get("baseline") else float(len(r.get("native_calls", [])) * 10)
    print(json.dumps({"id": r["id"], "D": d, "parsed": bool(r.get("native_calls")), "n_calls": len(r.get("native_calls", [])),
                      "accepted_frac": 1.0, "accepted": [], "rejected": [], "echo": r}), flush=True)
'''


def fake_godot(tmp: Path) -> str:
    p = tmp / "fake_godot.py"
    p.write_text(FAKE_SERVER)
    p.chmod(p.stat().st_mode | stat.S_IEXEC)
    return str(p)


class RewardMath(unittest.TestCase):
    def test_sigmoid(self):
        self.assertAlmostEqual(bc.sigmoid(0.0), 0.5)
        self.assertAlmostEqual(bc.sigmoid(3.0) + bc.sigmoid(-3.0), 1.0)
        self.assertEqual(bc.sigmoid(-1e6), 0.0)
        self.assertEqual(bc.sigmoid(1e6), 1.0)

    def test_objective(self):
        self.assertAlmostEqual(bc.objective(True, 1.0, 50, 50, 100), 0.2 + 0.1 + 0.35)
        self.assertAlmostEqual(bc.objective(False, 0.0, 50, 50, 100), 0.35)
        hi = bc.objective(True, 1.0, 1e9, 0, 100)
        self.assertAlmostEqual(hi, 1.0)
        self.assertAlmostEqual(bc.objective(False, 0.0, -1e9, 0, 100), 0.0)
        self.assertGreater(bc.objective(True, 0.5, 200, 0, 150), bc.objective(True, 0.5, 100, 0, 150))
        self.assertAlmostEqual(bc.objective(True, 2.0, 0, 0), bc.objective(True, 1.0, 0, 0))   # clamped


class SplitReply(unittest.TestCase):
    def test_gemma_native(self):
        raw = 'PLAN: more workers.<|tool_call>call:train{building:1,count:1,unit:<|"|>worker<|"|>}<tool_call|>' \
              '<|tool_call>call:gather{node:55,units:[22,23]}<tool_call|>'
        s = bc.split_reply(raw)
        self.assertEqual(s["reply"], "PLAN: more workers.")
        self.assertEqual(s["native_calls"], [{"name": "train", "arguments": {"building": 1, "count": 1, "unit": "worker"}},
                                             {"name": "gather", "arguments": {"node": 55, "units": [22, 23]}}])
        self.assertEqual(s["bad"], 0)

    def test_gemma_bad_body(self):
        s = bc.split_reply("PLAN: x<|tool_call>call:train{building:}<tool_call|>")
        self.assertEqual(s["native_calls"], [])
        self.assertEqual(s["bad"], 1)

    def test_text_formats_left_to_the_game(self):
        raw = 'PLAN: y\n<tool_call>{"name": "wait", "arguments": {"ticks": 20}}</tool_call>'
        self.assertEqual(bc.split_reply(raw), {"reply": raw, "native_calls": [], "bad": 0})

    def test_openai_message(self):
        msg = {"content": "PLAN: z", "tool_calls": [{"function": {"name": "stop", "arguments": '{"units": [5]}'}},
                                                    {"function": {"name": "wait", "arguments": "{bad"}}]}
        s = bc.split_reply(msg)
        self.assertEqual(s["native_calls"], [{"name": "stop", "arguments": {"units": [5]}}])
        self.assertEqual(s["reply"], "PLAN: z")

    def test_resolve_match(self):
        self.assertEqual(bc.resolve_match({"match": "/abs/x.json"}, "/pool"), "/abs/x.json")
        self.assertEqual(bc.resolve_match({"match": "sources/a.source.json"}, "/pool"), str(Path("/pool/sources/a.source.json").resolve()))


class ClientProcess(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.godot = fake_godot(self.tmp)

    def test_request_skips_noise_and_matches_ids(self):
        c = bc.BranchClient(godot=self.godot, game_dir=self.tmp, timeout_s=5)
        try:
            r = c.request({"match": "m", "native_calls": [{"name": "wait", "arguments": {}}]})
            self.assertEqual(r["D"], 10.0)
            r2 = c.request({"match": "m", "baseline": True})
            self.assertEqual(r2["D"], 100.0)
            self.assertEqual(c.restarts, 0)
        finally:
            c.close()

    def test_restart_after_crash(self):
        c = bc.BranchClient(godot=self.godot, game_dir=self.tmp, timeout_s=5)
        try:
            with self.assertRaises(bc.BranchError):
                c.request({"match": "m", "reply": "crash"}, retries=1)
            self.assertGreaterEqual(c.restarts, 1)
            self.assertEqual(c.request({"match": "m", "baseline": True})["D"], 100.0)
        finally:
            c.close()

    def test_timeout_restarts(self):
        c = bc.BranchClient(godot=self.godot, game_dir=self.tmp, timeout_s=0.5)
        try:
            with self.assertRaises(bc.BranchError):
                c.request({"match": "m", "reply": "hang"}, retries=0)
            self.assertEqual(c.request({"match": "m", "baseline": True}, timeout_s=5)["D"], 100.0)
        finally:
            c.close()

    def test_pool_routes_a_match_to_one_client(self):
        p = bc.BranchPool(3, godot=self.godot, game_dir=self.tmp, timeout_s=5)
        try:
            self.assertIs(p.client_for("a/b.json"), p.client_for("a/b.json"))
            self.assertEqual(p.request({"match": "a/b.json", "baseline": True})["D"], 100.0)
        finally:
            p.close()


class FakePool:
    def __init__(self):
        self.reqs = []

    def request(self, req):
        self.reqs.append(req)
        if req.get("baseline"):
            return {"D": 100.0, "parsed": True, "accepted_frac": 1.0}
        n = len(req.get("native_calls", []))
        return {"D": 100.0 + 50 * n, "parsed": n > 0, "n_calls": n, "accepted_frac": 1.0}


class ScorerTests(unittest.TestCase):
    ITEM = {"id": "g:p0:t10", "match": "sources/g.source.json", "tick": 10, "player": 0,
            "prompt_opts": {"advisor_pick": False, "max_commands": 12}}

    def test_reward_and_baseline_cache(self):
        fp = FakePool()
        sc = bc.Scorer(fp, pool_dir="/pool", horizon=600, sigma=50.0)
        raw = "PLAN: a<|tool_call>call:wait{ticks:10}<tool_call|><|tool_call>call:bad{x:}<tool_call|>"
        r = sc.reward(self.ITEM, raw, latency_ticks=40)
        # D_model 150 vs baseline 100 -> sigmoid(1); accepted_frac 1 * 1 call / (1 + 1 bad)
        self.assertAlmostEqual(r, 0.2 + 0.1 * 0.5 + 0.7 * bc.sigmoid(1.0))
        sc.reward(self.ITEM, "PLAN: nothing", latency_ticks=40)
        self.assertEqual(sum(1 for q in fp.reqs if q.get("baseline")), 1)   # cached
        self.assertEqual(fp.reqs[0]["match"], str(Path("/pool/sources/g.source.json").resolve()))
        self.assertEqual(fp.reqs[0]["latency_ticks"], 40)
        self.assertEqual(fp.reqs[0]["horizon"], 600)
        sc.reward(self.ITEM, "PLAN: nothing", latency_ticks=60)
        self.assertEqual(sum(1 for q in fp.reqs if q.get("baseline")), 2)   # new latency, new baseline


def teacher_game(seed: int, controller=None, finished=True) -> list[dict]:
    cfg = {"seed": seed, "match_id": f"g{seed}", "players": [
        {"faction": "hackers", "controller": {"type": "scripted", "level": "hard", "record_prompt": True}},
        {"faction": "suits", "controller": controller or {"type": "scripted", "level": "normal"}}]}
    rows = [{"type": "match_start", "match_id": f"g{seed}", "seed": seed, "config": cfg, "git_sha": "abc"}]
    cmds = [[{"tool": "gather", "units": [22], "node": 55}, {"tool": "wait", "ticks": 10}],
            [{"tool": "wait", "ticks": 10}],
            [{"tool": "train", "building": 9, "unit": "infantry", "count": 1}],
            [{"tool": "attack_move", "units": [30, 31], "x": 9, "y": 9}]]
    for t, c in zip((0, 3100, 5000, 9500), cmds):
        rows.append({"type": "decision", "player": 0, "tick": t, "obs": OBS, "commands": c, "controller": "scripted",
                     "results": [{"ok": True}] * len(c),
                     "prompt_meta": {"teacher": True, "system_prompt": "SYS", "user_prompt": f"Tick {t}. STATE"}})
        rows.append({"type": "decision", "player": 1, "tick": t, "obs": OBS, "commands": c, "controller": "scripted",
                     "results": [{"ok": True}] * len(c), "prompt_meta": {"model": "scripted:normal"}})
    if finished:
        rows.append({"type": "match_end", "winner": 0, "ticks": 9999})
    return rows


class PoolBuilder(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())

    def test_build(self):
        write_rows(self.tmp / "tr" / "g1000.jsonl", teacher_game(1000))
        (self.tmp / "tr" / "replays").mkdir()
        (self.tmp / "tr" / "replays" / "g1000.replay.json").write_text(json.dumps({"checkpoints": {"1000": "00ab"}}))
        write_rows(self.tmp / "tr" / "g1001.jsonl", teacher_game(1001, finished=False))   # still running: skipped
        s = bp.build([self.tmp / "tr"], self.tmp / "pool", per_match=0)
        self.assertEqual(s["rows"], 4)
        self.assertEqual(s["skipped"], {"unfinished": 1})
        rows = [json.loads(x) for x in (self.tmp / "pool" / "pool.jsonl").read_text().splitlines()]
        self.assertEqual({r["player"] for r in rows}, {0})                 # only the recording seat
        self.assertEqual([r["phase"] for r in rows], ["early", "mid", "mid", "late"])
        r = rows[0]
        self.assertEqual(r["messages"], [{"role": "system", "content": "SYS"}, {"role": "user", "content": "Tick 0. STATE"}])
        self.assertEqual(r["match"], "sources/g1000.source.json")
        src = json.loads((self.tmp / "pool" / r["match"]).read_text())
        self.assertEqual(src["checkpoints"], {"1000": "00ab"})
        self.assertEqual(src["config"]["seed"], 1000)
        self.assertIn("state", r)
        self.assertEqual(r["reference"][0]["tool"], "gather")
        self.assertTrue(r["won"])

    def test_refuses_eval_seed(self):
        write_rows(self.tmp / "tr" / "e.jsonl", teacher_game(eval_seed_range()[0]))
        with self.assertRaises(bp.PoolError):
            bp.build([self.tmp / "tr"], self.tmp / "pool")

    def test_refuses_llm_seat(self):
        write_rows(self.tmp / "tr" / "l.jsonl", teacher_game(1002, controller={"type": "llm", "backend": "ollama"}))
        with self.assertRaises(bp.PoolError):
            bp.build([self.tmp / "tr"], self.tmp / "pool")

    def test_phase_sample_caps_waits(self):
        import random
        rows = [{"phase": p, "reference_intent": ["wait"] if i % 2 else ["gather"]} for i, p in
                enumerate(["early", "mid", "late"] * 20)]
        out = bp.phase_sample(rows, 20, random.Random(0))
        self.assertEqual(len(out), 20)
        self.assertLessEqual(sum(1 for r in out if r["reference_intent"] == ["wait"]), 3)
        self.assertEqual({r["phase"] for r in out}, {"early", "mid", "late"})


@unittest.skipIf(os.environ.get("NB_SKIP_GODOT") or not (os.environ.get("NB_GODOT") or __import__("shutil").which("godot")),
                 "needs Godot")
class RealServer(unittest.TestCase):
    def test_ping_and_error(self):
        c = bc.BranchClient(game_dir=GAME_DIR, timeout_s=60)
        try:
            r = c.request({"cmd": "ping"})
            self.assertTrue(r.get("pong"))
            r = c.request({"match": "/nonexistent.replay.json", "tick": 10, "player": 0})
            self.assertIn("no such match file", r.get("error", ""))
        finally:
            c.close()


if __name__ == "__main__":
    unittest.main()
