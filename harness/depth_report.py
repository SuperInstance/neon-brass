#!/usr/bin/env python3
"""Strategic-depth scorecard for a scripted-variant league (docs/depth.md section 5).

Groups the league's variants by archetype (the easy/normal/hard anchors are their own groups), builds the
group-vs-group win matrix from the batch manifests, and solves the zero-sum meta-game between the groups. A deep
game has several strategies in its equilibrium, no fixed strategy that beats the field, and a counter for every
strategy. A shallow one has a single dominant plan.

    python3 harness/depth_report.py harness/batches/league_v2a.json traces/league_v2a \
        harness/batches/league_v2b.json traces/league_v2b harness/batches/league_v2c.json traces/league_v2c \
        --matrix --out traces/depth_v1.json

Reads only manifest.json and the batch files (seconds for 9,000 games). Stdlib only.
"""
from __future__ import annotations

import argparse
import json
import math
import statistics
import sys
from collections import defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import variant_league as vl  # noqa: E402

ANCHORS = vl.ANCHORS
TICKS_PER_MIN = 1200


def load_games(pairs: list[str]) -> list[dict]:
    """One dict per finished game: names, groups and factions per seat, winner (0/1/2) and length in ticks."""
    if len(pairs) % 2:
        raise SystemExit("depth_report takes batch trace_dir pairs")
    games = []
    for bp, td in zip(pairs[::2], pairs[1::2]):
        batch = json.loads(Path(bp).read_text())
        arch = {v["name"]: v.get("archetype", "?") for v in batch.get("variants", [])}
        by_pairing = {p["name"]: p.get("v") for p in batch.get("pairings", [])}
        man = json.loads((Path(td) / "manifest.json").read_text())
        for m in man.get("matches", []):
            names = by_pairing.get(m.get("pairing")) or vl.seat_names(m)
            s = m.get("summary") or {}
            if m.get("status") != "ok" or names is None or s.get("winner") is None:
                continue
            games.append({"names": list(names), "groups": [n if n in ANCHORS else arch.get(n, "?") for n in names],
                          "factions": list(m.get("factions") or ["?", "?"]), "winner": int(s["winner"]),
                          "ticks": int(s.get("ticks", 0))})
    return games


def win_matrix(games: list[dict]) -> dict[tuple[str, str], list[float]]:
    """(a, b) -> [score of a vs b, games]; a draw scores 0.5. Mirrors (a == b) are kept but unused by the metrics."""
    m: dict[tuple[str, str], list[float]] = defaultdict(lambda: [0.0, 0.0])
    for g in games:
        a, b = g["groups"]
        s = 1.0 if g["winner"] == 0 else 0.0 if g["winner"] == 1 else 0.5
        m[(a, b)][0] += s
        m[(a, b)][1] += 1
        m[(b, a)][0] += 1.0 - s
        m[(b, a)][1] += 1
    return m


def rate(m, a: str, b: str, min_games: int) -> float | None:
    s, n = m.get((a, b), (0.0, 0.0))
    return s / n if n >= min_games else None


def solve_nash(names: list[str], m, min_games: int, iters: int = 20000, eta: float = 0.05) -> tuple[dict, float]:
    """Equilibrium of the symmetric zero-sum game with payoff win_rate - 0.5 (pairs under min_games count as even),
    by multiplicative-weights self-play; returns the average strategy and its exploitability (the best pure
    response's edge over 0.5 against it; 0 at an exact equilibrium)."""
    n = len(names)
    pay = [[(rate(m, r, c, min_games) or 0.5) - 0.5 if r != c else 0.0 for c in names] for r in names]
    x = [1.0 / n] * n
    avg = [0.0] * n
    for _ in range(iters):
        u = [sum(pay[i][j] * x[j] for j in range(n)) for i in range(n)]
        top = max(u)
        x = [x[i] * math.exp(eta * (u[i] - top)) for i in range(n)]
        z = sum(x)
        x = [v / z for v in x]
        avg = [a + v for a, v in zip(avg, x)]
    avg = [a / iters for a in avg]
    gap = max(sum(pay[i][j] * avg[j] for j in range(n)) for i in range(n))
    return {nm: avg[i] for i, nm in enumerate(names)}, gap


def report(games: list[dict], min_games: int = 20, support_min: float = 0.05, counter_min: float = 0.6) -> dict:
    m = win_matrix(games)
    groups = sorted({g for x in games for g in x["groups"]})
    strategies = [g for g in groups if g not in ANCHORS]
    anchors = [a for a in ("normal", "hard") if a in groups]
    nash_s, gap_s = solve_nash(strategies, m, min_games)
    nash_a, gap_a = solve_nash(strategies + anchors, m, min_games)
    rows = []
    for g in strategies + [a for a in ANCHORS if a in groups]:
        others = [o for o in groups if o != g]
        s = sum(m[(g, o)][0] for o in others)
        n = sum(m[(g, o)][1] for o in others)
        counters = [(o, rate(m, o, g, min_games)) for o in others]
        counters = [c for c in counters if c[1] is not None]
        best = max(counters, key=lambda c: c[1]) if counters else (None, None)
        rows.append({"group": g, "games": int(n), "vs_field": round(s / n, 3) if n else None,
                     "nash": round(nash_s.get(g, 0.0), 3), "nash_with_anchors": round(nash_a.get(g, 0.0), 3),
                     "best_counter": best[0], "counter_rate": round(best[1], 3) if best[1] is not None else None})
    ticks = sorted(g["ticks"] for g in games)
    suits = [g["factions"][g["winner"]] == "suits" for g in games
             if g["winner"] in (0, 1) and g["factions"][0] != g["factions"][1]]
    decisive = [r for r in rows if r["group"] in strategies or r["group"] in anchors]
    top = sorted(decisive, key=lambda r: -(r["vs_field"] or 0))
    return {
        "games": len(games), "min_games": min_games,
        "median_minutes": round(statistics.median(ticks) / TICKS_PER_MIN, 2) if ticks else None,
        "suits_win_share": round(sum(suits) / len(suits), 3) if suits else None,
        "nash_support": sorted([g for g in strategies if nash_s[g] >= support_min], key=lambda g: -nash_s[g]),
        "nash_gap": round(gap_s, 4),
        "anchor_share_with_anchors": round(sum(nash_a.get(a, 0.0) for a in anchors), 3),
        "nash_gap_with_anchors": round(gap_a, 4),
        "best_vs_field": {"group": top[0]["group"], "rate": top[0]["vs_field"]} if top else None,
        "uncountered": [r["group"] for r in top[:10] if (r["counter_rate"] or 0) < counter_min],
        "groups": rows,
        "matrix": {f"{a}|{b}": [round(s, 1), int(n)] for (a, b), (s, n) in sorted(m.items())},
    }


def print_report(r: dict, matrix: bool, m=None, min_games: int = 20) -> None:
    print(f"games {r['games']}  median {r['median_minutes']} min  suits win {r['suits_win_share']}")
    print(f"equilibrium support (strategies only, weight >= 5%): {', '.join(r['nash_support'])}  (gap {r['nash_gap']})")
    print(f"default scripts' share of the equilibrium when they join: {r['anchor_share_with_anchors']}  "
          f"(gap {r['nash_gap_with_anchors']})")
    print(f"best vs field: {r['best_vs_field']}   no counter >= 60% among the top 10: {r['uncountered']}")
    print(f"\n{'group':10} {'games':>6} {'vs field':>8} {'nash':>6} {'+anchors':>8}  best counter")
    for g in sorted(r["groups"], key=lambda g: -(g["vs_field"] or 0)):
        c = f"{g['best_counter']} {g['counter_rate']:.0%}" if g["best_counter"] else "-"
        print(f"{g['group']:10} {g['games']:6d} {g['vs_field'] or 0:8.0%} {g['nash']:6.2f} {g['nash_with_anchors']:8.2f}  {c}")
    if matrix and m is not None:
        names = [g["group"] for g in r["groups"]]
        print("\nrow's win rate vs column (blank: fewer than min_games)")
        print(" " * 10 + "".join(f"{n[:7]:>8}" for n in names))
        for a in names:
            cells = "".join(f"{rate(m, a, b, min_games):8.0%}" if a != b and rate(m, a, b, min_games) is not None
                            else f"{'':8}" for b in names)
            print(f"{a[:10]:10}{cells}")


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("pairs", nargs="+", help="batch.json trace_dir [batch.json trace_dir ...]")
    ap.add_argument("--min-games", type=int, default=20, help="games a pair needs before its rate counts")
    ap.add_argument("--matrix", action="store_true", help="print the group-vs-group matrix")
    ap.add_argument("--out", default="", help="write the scorecard as JSON")
    a = ap.parse_args(argv)
    games = load_games(a.pairs)
    r = report(games, a.min_games)
    print_report(r, a.matrix, win_matrix(games), a.min_games)
    if a.out:
        Path(a.out).write_text(json.dumps(r, indent=1))
        print(f"\nwrote {a.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
