"""Noise study for the GRPO branch reward. Stdlib only.

For N pool states (phase-stratified) and each takeover delay, it scores the teacher's own move
(baseline) and a do-nothing "wait" move at horizons 600/1200/2400 ticks, each with K re-seeded
continuations (salt 0 = the source match's RNG stream, salts 1..K-1 reseed the damage jitter after T).
It also repeats one request (determinism), sends the teacher's reference commands through the reply
path, and times replay restores vs clone restores.

    python3 harness/grpo_env/noise_study.py traces/grpo_pool_v1 --n 200 --procs 8 --out traces/grpo_noise_v1.json
"""
from __future__ import annotations

import argparse
import json
import math
import random
import statistics as st
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from branch_client import BranchPool, resolve_match  # noqa: E402
from build_pool import phase_sample  # noqa: E402

HORIZONS = [600, 1200, 2400]
WAIT_CALL = [{"name": "wait", "arguments": {"ticks": 10}}]


def ref_calls(item: dict) -> list[dict]:
    return [{"name": c["tool"], "arguments": {k: v for k, v in c.items() if k != "tool"}} for c in item["reference"]]


def run_state(pool: BranchPool, item: dict, pool_dir: Path, k: int, takeovers: list[int], replay_timing: bool) -> dict:
    base = {"match": resolve_match(item, pool_dir), "tick": item["tick"], "player": item["player"],
            "horizons": HORIZONS, "latency_ticks": 0}
    out = {"id": item["id"], "phase": item["phase"], "faction": item["faction"], "tick": item["tick"],
           "intent": item["reference_intent"], "runs": {}}

    def req(**kw):
        r = pool.request(dict(base, **kw))
        if "error" in r:
            raise RuntimeError(f"{item['id']}: {r['error']}")
        return r

    for to in takeovers:
        t = req(baseline=True, k=k, takeover_ticks=to)
        w = req(native_calls=WAIT_CALL, reply="PLAN: wait.", k=k, takeover_ticks=to)
        out["runs"][str(to)] = {"teacher": t["D_hk"], "wait": w["D_hk"], "ms_teacher": t["ms"], "ms_wait": w["ms"],
                                "restore_teacher": t["restore"], "ms_restore_teacher": t["ms_restore"],
                                "win_teacher": t["winner"], "win_wait": w["winner"]}
    to0 = takeovers[0]
    rep = req(baseline=True, k=1, takeover_ticks=to0)
    out["repeat_equal"] = rep["D_hk"][str(HORIZONS[-1])][0] == out["runs"][str(to0)]["teacher"][str(HORIZONS[-1])][0]
    rc = req(native_calls=ref_calls(item), reply="PLAN: teacher.", k=1, takeover_ticks=to0)
    out["ref_via_reply"] = {"D_hk": rc["D_hk"], "accepted": len(rc["accepted"]), "rejected": len(rc["rejected"]),
                            "n_calls": rc["n_calls"], "accepted_frac": rc["accepted_frac"], "ms": rc["ms"]}
    out["ms_k1_clone"] = rep["ms"]
    out["ms_restore_clone"] = rep["ms_restore"]
    if replay_timing:
        rr = req(baseline=True, k=1, takeover_ticks=to0, restore="replay")
        out["ms_restore_replay"] = rr["ms_restore"]
        out["ms_k1_replay"] = rr["ms"]
        out["replay_equal"] = rr["D_hk"][str(HORIZONS[-1])][0] == out["runs"][str(to0)]["teacher"][str(HORIZONS[-1])][0]
    return out


def pct(xs, q):
    xs = sorted(xs)
    if not xs:
        return float("nan")
    i = min(len(xs) - 1, max(0, int(round(q * (len(xs) - 1)))))
    return xs[i]


def summarize(rows: list[dict], takeovers: list[int], k: int) -> dict:
    summ = {}
    for to in takeovers:
        for h in HORIZONS:
            hk = str(h)
            sig, deltas, d0, std_t, std_w, wins = [], [], [], [], [], 0
            for r in rows:
                run = r["runs"][str(to)]
                t, w = run["teacher"][hk], run["wait"][hk]
                std_t.append(st.stdev(t) if len(t) > 1 else 0.0)
                std_w.append(st.stdev(w) if len(w) > 1 else 0.0)
                deltas.append(st.mean(t) - st.mean(w))
                d0.append(t[0] - w[0])
                wins += any(abs(x) >= 2000 for x in t + w)
            sigma_noise = math.sqrt(st.mean([s * s for s in std_t + std_w]))   # RMS per-eval std
            absd = [abs(x) for x in deltas]
            summ[f"to{to}_h{h}"] = {
                "takeover": to, "horizon": h, "states": len(rows),
                "noise_std_rms": round(sigma_noise, 1), "noise_std_median": round(st.median(std_t + std_w), 1),
                "mean_abs_delta": round(st.mean(absd), 1), "median_abs_delta": round(st.median(absd), 1),
                "p75_abs_delta": round(pct(absd, 0.75), 1), "p90_abs_delta": round(pct(absd, 0.9), 1),
                "mean_delta_teacher_minus_wait": round(st.mean(deltas), 1),
                "share_teacher_better": round(sum(1 for x in deltas if x > 0) / len(deltas), 3),
                "share_delta0_salt0": round(sum(1 for x in d0 if x == 0) / len(d0), 3),
                # one K=1 evaluation of a difference has noise sqrt(2)*sigma
                "snr_k1": round(st.mean(absd) / (math.sqrt(2) * sigma_noise), 2) if sigma_noise > 0 else None,
                "snr_k4": round(st.mean(absd) / (math.sqrt(2) * sigma_noise / 2), 2) if sigma_noise > 0 else None,
                "states_with_decisive_win": wins,
            }
    ms = {}
    for to in takeovers:
        ms[f"to{to}_ms_per_request_k{k}"] = round(st.mean([r["runs"][str(to)]["ms_teacher"] for r in rows]
                                                         + [r["runs"][str(to)]["ms_wait"] for r in rows]), 1)
    ms["ms_k1_clone_mean"] = round(st.mean(r["ms_k1_clone"] for r in rows), 1)
    ms["ms_restore_clone_mean"] = round(st.mean(r["ms_restore_clone"] for r in rows), 1)
    rep = [r for r in rows if "ms_restore_replay" in r]
    if rep:
        ms["ms_restore_replay_mean"] = round(st.mean(r["ms_restore_replay"] for r in rep), 1)
        ms["ms_k1_replay_mean"] = round(st.mean(r["ms_k1_replay"] for r in rep), 1)
        ms["replay_states"] = len(rep)
        ms["replay_equals_clone"] = all(r["replay_equal"] for r in rep)
        ms["mean_tick_replay_states"] = round(st.mean(r["tick"] for r in rep))
    ms["repeat_identical"] = all(r["repeat_equal"] for r in rows)
    refd = [abs(r["ref_via_reply"]["D_hk"][str(HORIZONS[-1])][0] - r["runs"][str(takeovers[0])]["teacher"][str(HORIZONS[-1])][0]) for r in rows]
    ms["ref_via_reply_vs_baseline_mean_abs_diff_h%d" % HORIZONS[-1]] = round(st.mean(refd), 1)
    ms["ref_via_reply_identical_share"] = round(sum(1 for x in refd if x == 0) / len(refd), 3)
    ms["ref_via_reply_accepted_frac_mean"] = round(st.mean(r["ref_via_reply"]["accepted_frac"] for r in rows), 3)
    return {"by_setting": summ, "cost": ms}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("pool_dir")
    ap.add_argument("--n", type=int, default=200)
    ap.add_argument("--k", type=int, default=4)
    ap.add_argument("--takeovers", default="10,100")
    ap.add_argument("--procs", type=int, default=8)
    ap.add_argument("--replay-timing", type=int, default=24, help="states that also time a full replay restore")
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--out", required=True)
    a = ap.parse_args(argv)
    pool_dir = Path(a.pool_dir)
    rows = [json.loads(x) for x in open(pool_dir / "pool.jsonl") if x.strip()]
    items = phase_sample(rows, a.n, random.Random(a.seed))
    takeovers = [int(x) for x in a.takeovers.split(",")]
    t0 = time.time()
    results = []
    with BranchPool(a.procs, log_path=str(Path(a.out).with_suffix(".godot.log"))) as pool:
        with ThreadPoolExecutor(a.procs) as ex:
            futs = [ex.submit(run_state, pool, it, pool_dir, a.k, takeovers, i < a.replay_timing) for i, it in enumerate(items)]
            for i, f in enumerate(futs):
                results.append(f.result())
                if (i + 1) % 20 == 0:
                    print(f"{i + 1}/{len(futs)} states, {time.time() - t0:.0f}s", file=sys.stderr)
    s = summarize(results, takeovers, a.k)
    s["wall_s"] = round(time.time() - t0, 1)
    s["procs"] = a.procs
    s["k"] = a.k
    s["phases"] = {p: sum(1 for r in results if r["phase"] == p) for p in ("early", "mid", "late")}
    Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    Path(a.out).write_text(json.dumps({"summary": s, "states": results}, indent=1) + "\n")
    print(json.dumps(s, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
