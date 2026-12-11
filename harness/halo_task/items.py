"""Neon Brass decision-eval items: build them from held-out game traces, sample fresh ones from a pool.

An item is one decision state of a game played on a reserved eval seed: the exact prompt the student
model gets (system + user), an index of the ids, spots and options that are valid in that state, and
the commands a reference player issued there. Stdlib only.

    python items.py build TRACE_DIR... --out-dir DIR [--n-eval 300] [--seed 0]
    python items.py generate --pool pool.jsonl --exclude eval.jsonl --n 300 --seed 7 --out fresh.jsonl

Ruleset v2 (docs/spec-v2.md): an item from a v2 game carries "ruleset": "v2" and "map", and its state index
carries "ruleset": "v2" plus the v2 options (research, abilities, build sites; state_index_v2). The rule facts
the scorer needs (footprints, turret anchors, doctrines, which buildings fire) are read from the game data
(game/data/v2, --data-dir) when the item is built and stored in the item, so score.py needs no game data. Build
v2 items from the same commit the games were played on. A v1 item has no ruleset key and is built exactly as
before. One item file never mixes rulesets.
"""
from __future__ import annotations

import argparse
import gzip
import json
import random
import sys
from collections import defaultdict
from pathlib import Path

SKIP_TOOLS = ("note", "group")
WAIT_SHARE = 0.15          # at most this share of sampled items has a wait-only reference
PHASE_TICKS = (3000, 9000)  # early < 2:30 <= mid < 7:30 <= late (20 ticks per second)
RULESETS = ("v1", "v2")
MT = 1000.0               # game data lengths are in milli-tiles
HERE = Path(__file__).resolve().parent
# game/data/v2 in the repo (harness/halo_task/..) and in the Halo submission copy (halo_task/ beside game/)
DATA_DIRS_V2 = (HERE.parent.parent / "game" / "data" / "v2", HERE.parent / "game" / "data" / "v2")
_RULES_V2: dict[str, dict] = {}


def load_rules_v2(data_dir: str | Path | None = None) -> dict:
    """{"buildings", "tech"} from game/data/v2 (the first of DATA_DIRS_V2 that exists, or data_dir)."""
    dirs = [Path(data_dir)] if data_dir else list(DATA_DIRS_V2)
    for d in dirs:
        if (d / "buildings.json").exists() and (d / "tech.json").exists():
            key = str(d.resolve())
            if key not in _RULES_V2:
                _RULES_V2[key] = {"buildings": json.loads((d / "buildings.json").read_text()),
                                  "tech": json.loads((d / "tech.json").read_text())}
            return _RULES_V2[key]
    raise FileNotFoundError(f"v2 game data (buildings.json, tech.json) not found in {[str(d) for d in dirs]}; pass --data-dir")


def _entries(table: dict) -> dict:
    return {k: v for k, v in table.items() if not k.startswith("_") and isinstance(v, dict)}


def own_units(obs: dict) -> list[dict]:
    """Own units one row per unit; groups (spec §9: {type, count, ids, states}) expand per id."""
    out = []
    for u in obs.get("own", {}).get("units", []):
        if "ids" not in u:
            out.append(u)
            continue
        states = [k for k, n in (u.get("states") or {}).items() for _ in range(int(n))]
        for i, uid in enumerate(u["ids"]):
            out.append({"id": int(uid), "type": u.get("type", ""), "state": states[i] if i < len(states) else "unknown"})
    return out


def state_index(obs: dict) -> dict:
    """What a command may reference in this state. A v2 observation (it carries "ruleset": "v2"; a v1 one has
    no such key) gets state_index_v2."""
    if obs.get("ruleset") == "v2":
        return state_index_v2(obs)
    own = obs.get("own", {})
    units = own_units(obs)
    buildings = {}
    hq = own.get("hq") or {}
    if hq:
        buildings[str(int(hq["id"]))] = {"type": "hq", "done": True}
    for b in own.get("buildings", []):
        buildings[str(int(b["id"]))] = {"type": b.get("type", ""), "done": bool(b.get("done", True))}
    av = obs.get("available", {})
    spots = [list(map(int, s)) for ss in (av.get("build_spots") or {}).values() for s in ss]
    mp = obs.get("map", {})
    return {
        "map": [int(mp.get("w", 64)), int(mp.get("h", 64))],
        "own_start": mp.get("your_start"), "enemy_start": mp.get("enemy_start"),
        "brass": int(obs.get("resources", {}).get("brass", 0)),
        "units": {str(int(u["id"])): u.get("type", "") for u in units},
        "idle_workers": [int(u["id"]) for u in units if u.get("type") == "worker" and u.get("state") == "idle"],
        "buildings": buildings,
        "trainable": {str(k): list(v) for k, v in (av.get("train") or {}).items()},
        "build_types": list(av.get("build") or []),
        "build_spots": spots,
        "enemies": [int(e["id"]) for e in obs.get("visible_enemies", []) if "id" in e],
        "enemy_buildings": [int(e["id"]) for e in obs.get("known_enemy_buildings", [])],
        "nodes": [int(r["id"]) for r in obs.get("visible_resources", []) if int(r.get("amount", 1)) > 0],
        "threats_near_hq": int(obs.get("summary", {}).get("threats_near_hq", 0)),
    }


def state_index_v2(obs: dict, rules: dict | None = None, enemy_faction: str | None = None) -> dict:
    """The v1 index plus what v2 commands may reference (docs/spec-v2.md §5, §7, §8). From the observation:
    - buildings: also the top-left tile and builder of an unfinished one (resume) and a lab's running research;
    - spots: available.build_spots by footprint ("3x3", "2x2"); build_spots stays the flat list as in v1;
    - expansions: {"size": footprint of the buildable drop-off type, "sites": top-left x,y of free expansion sites};
    - research: available.research, {lab id: techs startable now (every rule but brass, as the sim lists it)};
    - tech: done, researching and the chosen doctrine;
    - abilities: {id: {ability, ready}} for own units and buildings (the hq for sweep) that have one now;
    - enemy_types: {id: type} of visible enemies.
    From the game data (rules = load_rules_v2() when not given):
    - footprints: {building type: [w, h]} of every buildable type;
    - anchors: {type: {"radius" (tiles), "points": centres of own finished anchor buildings}} for types that must
      stand near one (turret: hq or depot);
    - doctrines: the exclusive techs;
    - armed_types: building types of the enemy's faction that fire (jam targets; both factions when not known)."""
    rules = rules or load_rules_v2()
    bdata, tdata = _entries(rules["buildings"]), _entries(rules["tech"])
    obs1 = {k: v for k, v in obs.items() if k != "ruleset"}
    st = {"ruleset": "v2"}
    st.update(state_index(obs1))
    own = obs.get("own", {})
    hq = own.get("hq") or {}
    for b in own.get("buildings", []):
        e = st["buildings"][str(int(b["id"]))]
        if not e["done"] and isinstance(b.get("tile"), list) and len(b["tile"]) == 2:
            e["tile"] = [int(b["tile"][0]), int(b["tile"][1])]
            e["builder"] = int(b["builder"]) if b.get("builder") is not None else None
        if isinstance(b.get("researching"), dict):
            e["researching"] = str(b["researching"].get("tech", ""))
    av = obs.get("available", {})
    st["spots"] = {str(k): [list(map(int, s)) for s in ss] for k, ss in (av.get("build_spots") or {}).items()}
    buildable = {k: v for k, v in bdata.items() if v.get("buildable")}
    st["footprints"] = {k: [int(v["w"]), int(v["h"])] for k, v in sorted(buildable.items())}
    drop = sorted(st["footprints"][k] for k, v in buildable.items() if v.get("dropoff"))
    st["expansions"] = {"size": drop[0] if drop else None,
                        "sites": [[int(e["x"]), int(e["y"])] for e in av.get("expansions") or [] if e.get("taken") is None]}
    mine = ([hq] if hq else []) + [b for b in own.get("buildings", []) if b.get("done", True)]
    st["anchors"] = {k: {"radius": float(v["anchor_radius"]) / MT,
                         "points": [[float(b["x"]), float(b["y"])] for b in mine if b.get("type") in v.get("anchor_types", [])]}
                     for k, v in sorted(buildable.items()) if float(v.get("anchor_radius", 0)) > 0}
    st["research"] = {str(k): list(v) for k, v in (av.get("research") or {}).items()}
    tech = obs.get("tech") or {}
    st["tech"] = {"done": list(tech.get("done") or []),
                  "researching": [str(r.get("tech", "")) for r in tech.get("researching") or []],
                  "doctrine": tech.get("doctrine")}
    st["doctrines"] = sorted(k for k, v in tdata.items() if v.get("doctrine"))
    abil = {}
    for e in ([hq] if hq else []) + list(own.get("buildings", [])) + own_units(obs):
        if e.get("ability"):
            abil[str(int(e["id"]))] = {"ability": str(e["ability"]), "ready": int(e.get("ability_ready_in", 0)) <= 0}
    st["abilities"] = abil
    st["enemy_types"] = {str(int(e["id"])): str(e.get("type", "")) for e in obs.get("visible_enemies", []) if "id" in e}
    st["armed_types"] = sorted(k for k, v in bdata.items() if any(
        float(fe.get("dmg", v.get("dmg", 0)) or 0) > 0 for f, fe in v.items()
        if isinstance(fe, dict) and (enemy_faction is None or f == enemy_faction)))
    return st


def _near_home(state: dict, x: float, y: float) -> bool:
    home, away = state.get("own_start"), state.get("enemy_start")
    if not home or not away:
        return True
    dh = (x - home[0]) ** 2 + (y - home[1]) ** 2
    da = (x - away[0]) ** 2 + (y - away[1]) ** 2
    return dh <= da


def category(cmd: dict, state: dict) -> str | None:
    """Coarse intent of a command, the unit of agreement: gather, train:<unit>, build:<type>,
    army:<engage|move>:<home|away>, workers:<...>, set_rally, cancel, ability:<name>, wait;
    v2 adds research:<tech> (an upgrade or the doctrine, like train:<unit>) and ability:jam / ability:sweep."""
    t = cmd.get("tool", "")
    if t in SKIP_TOOLS:
        return None
    if t == "train":
        return f"train:{cmd.get('unit', '')}"
    if t == "build":
        return f"build:{cmd.get('building', '')}"
    if t == "research":
        return f"research:{cmd.get('tech', '')}"
    if t == "use_ability":
        return f"ability:{cmd.get('ability', '')}"
    if t in ("attack", "attack_move", "move", "stop"):
        types = {state["units"].get(str(u), "") for u in cmd.get("units", [])}
        who = "workers" if types == {"worker"} else "army"
        if t == "stop":
            return f"{who}:stop"
        if "x" in cmd and "y" in cmd:
            side = "home" if _near_home(state, float(cmd["x"]), float(cmd["y"])) else "away"
        else:
            side = "target"
        return f"{who}:{'move' if t == 'move' else 'engage'}:{side}"
    return t


def intent(cmds: list[dict], state: dict) -> set[str]:
    """Set of categories of a decision; {"wait"} when it issues nothing else."""
    cats = {c for c in (category(x, state) for x in cmds) if c}
    rest = cats - {"wait"}
    return rest if rest else ({"wait"} if "wait" in cats else set())


def without_advisor(messages: list[dict]) -> list[dict]:
    """The prompt as an LLM with advisor off gets it: the user message without its ADVISOR block
    (the game's system prompt does not change with the advisor)."""
    out = [dict(m) for m in messages]
    lines = out[-1]["content"].split("\n")
    keep, skipping = [], False
    for ln in lines:
        if ln.startswith("ADVISOR ("):
            skipping = True
        elif skipping and ln.startswith("Your move:"):
            skipping = False
        if not skipping:
            keep.append(ln)
    out[-1]["content"] = "\n".join(keep)
    return out


def phase(tick: int) -> str:
    return "early" if tick < PHASE_TICKS[0] else ("mid" if tick < PHASE_TICKS[1] else "late")


def _decisions(path: Path):
    start, rows = None, []
    with (gzip.open(path, "rt") if path.name.endswith(".gz") else open(path)) as f:
        for line in f:
            if not line.strip():
                continue
            r = json.loads(line)
            if r.get("type") == "match_start":
                start = r
            elif r.get("type") == "decision":
                rows.append(r)
    return start, rows


def ruleset_of(start: dict, d: dict | None = None) -> str:
    """The game's ruleset: match_start config, the decision's observation and prompt_meta must agree; none says
    it means v1."""
    d = d or {}
    said = {str(r) for r in ((start.get("config") or {}).get("ruleset"), (d.get("obs") or {}).get("ruleset"),
                             (d.get("prompt_meta") or {}).get("ruleset")) if r}
    if len(said) > 1 or not said <= set(RULESETS):
        raise ValueError(f"{start.get('match_id', '?')}: conflicting or unknown ruleset {sorted(said)}")
    return said.pop() if said else "v1"


def enemy_faction_of(start: dict, player: int) -> str | None:
    facs = start.get("factions") or [(p or {}).get("faction") for p in (start.get("config") or {}).get("players") or []]
    return str(facs[1 - player]) if len(facs) == 2 and player in (0, 1) and facs[1 - player] else None


def item_from_decision(start: dict, d: dict, rules: dict | None = None) -> dict | None:
    """rules: the v2 game data (load_rules_v2), read from the default data folder when None."""
    pm = d.get("prompt_meta") or {}
    if not pm.get("user_prompt") or not pm.get("system_prompt"):
        return None
    ruleset = ruleset_of(start, d)
    if ruleset == "v2":
        state = state_index_v2(d["obs"], rules, enemy_faction_of(start, int(d["player"])))
    else:
        state = state_index(d["obs"])
    ok = d.get("results") or [{}] * len(d.get("commands", []))
    ref = [c for c, r in zip(d.get("commands", []), ok) if c.get("tool") not in SKIP_TOOLS and r.get("ok", True)]
    if not ref:
        return None
    if ruleset == "v2":
        # The game accepted these builds in this very state (results ok), so their tiles are valid placements even
        # where the state lists no spot: in v2 a worker may build on any explored open tile that meets the type's
        # placement rules, and the reference player often does.
        state["accepted_builds"] = [[c["building"], int(c["x"]), int(c["y"])] for c, r in zip(d.get("commands", []), ok)
                                    if c.get("tool") == "build" and r.get("ok") is True]
    item = {
        "id": f"{start.get('match_id', '?')}:p{d['player']}:t{d['tick']}",
        "seed": int(start.get("seed", 0)), "match_id": start.get("match_id", ""), "player": int(d["player"]),
        "tick": int(d["tick"]), "phase": phase(int(d["tick"])), "faction": d["obs"].get("faction", ""),
        "messages": [{"role": "system", "content": pm["system_prompt"]}, {"role": "user", "content": pm["user_prompt"]}],
        "prompt_opts": pm.get("prompt_opts", {}),
        "state": state,
        "reference": ref,
        "reference_intent": sorted(intent(ref, state)),
        "reference_source": str(d.get("controller", "")) + (":teacher" if pm.get("teacher") else ""),
    }
    if ruleset != "v1":
        item["ruleset"] = ruleset
        item["map"] = str((d["obs"].get("map") or {}).get("name") or (start.get("config") or {}).get("map") or "")
    return item


def item_ruleset(item: dict) -> str:
    """An item's ruleset (no key: v1). Its state index must say the same."""
    rs = item.get("ruleset", "v1")
    if (item.get("state") or {}).get("ruleset", "v1") != rs:
        raise ValueError(f"item {item.get('id')}: ruleset {rs} but its state index says {item['state'].get('ruleset', 'v1')}")
    return rs


def items_ruleset(items: list[dict]) -> str:
    """The one ruleset of a list of items; a mixed list is refused."""
    rs = sorted({item_ruleset(it) for it in items})
    if len(rs) > 1:
        raise ValueError(f"items mix rulesets {rs}; build and score one ruleset per item file")
    return rs[0] if rs else "v1"


def trace_files(p: Path) -> list[Path]:
    """A trace file, or every trace under a folder (.jsonl, and .jsonl.gz as in compressed folders such as
    traces/league_v2r_g1)."""
    return [p] if p.is_file() else sorted(list(p.rglob("*.jsonl")) + list(p.rglob("*.jsonl.gz")))


def build_pool(paths: list[Path], eval_seeds: tuple[int, int] | None, data_dir: str | Path | None = None) -> list[dict]:
    """Items from every recorded decision of the traces. data_dir: the v2 game data (default: game/data/v2)."""
    files = [q for p in paths for q in trace_files(p)]
    pool, rules = [], (load_rules_v2(data_dir) if data_dir else None)
    for f in files:
        start, decs = _decisions(f)
        if start is None:
            continue
        seed = int(start.get("seed", 0))
        if eval_seeds and not (eval_seeds[0] <= seed <= eval_seeds[1]):
            raise ValueError(f"{f}: seed {seed} is not a reserved eval seed {eval_seeds}; items must come from held-out games")
        if rules is None and ruleset_of(start) == "v2":
            rules = load_rules_v2()
        for d in decs:
            it = item_from_decision(start, d, rules)
            if it:
                pool.append(it)
    items_ruleset(pool)
    return pool


def sample(pool: list[dict], n: int, seed: int, exclude: set[str] = frozenset()) -> list[dict]:
    """n items drawn round-robin over (phase, main intent) strata; wait-only items capped at WAIT_SHARE."""
    rng = random.Random(seed)
    strata = defaultdict(list)
    for it in pool:
        if it["id"] in exclude:
            continue
        main = sorted(it["reference_intent"])[0] if it["reference_intent"] else "none"
        strata[(it["phase"], main.split(":")[0])].append(it)
    for v in strata.values():
        rng.shuffle(v)
    keys = sorted(strata)
    rng.shuffle(keys)
    out, n_wait, max_wait = [], 0, int(n * WAIT_SHARE)
    while len(out) < n and any(strata[k] for k in keys):
        for k in keys:
            if len(out) >= n:
                break
            while strata[k]:
                it = strata[k].pop()
                if it["reference_intent"] == ["wait"]:
                    if n_wait >= max_wait:
                        continue
                    n_wait += 1
                out.append(it)
                break
    return out


def read_jsonl(path: str | Path) -> list[dict]:
    with open(path) as f:
        return [json.loads(x) for x in f if x.strip()]


def write_jsonl(path: str | Path, rows: list[dict]) -> int:
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w") as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False, separators=(",", ":")) + "\n")
    return len(rows)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build", help="traces of held-out games -> pool.jsonl + eval.jsonl")
    b.add_argument("paths", nargs="+")
    b.add_argument("--out-dir", required=True)
    b.add_argument("--n-eval", type=int, default=300)
    b.add_argument("--seed", type=int, default=0)
    b.add_argument("--eval-seeds", default="900000-909999", help="reserved seed range the games must use ('' = any)")
    b.add_argument("--data-dir", default=None, help="v2 game data folder (default: game/data/v2 of this checkout); "
                                                    "use the commit the games were played on")
    g = sub.add_parser("generate", help="fresh items from the pool, disjoint from --exclude")
    g.add_argument("--pool", required=True)
    g.add_argument("--exclude", nargs="*", default=[])
    g.add_argument("--n", type=int, default=300)
    g.add_argument("--seed", type=int, required=True)
    g.add_argument("--out", required=True)
    a = ap.parse_args(argv)
    if a.cmd == "build":
        rng = tuple(int(x) for x in a.eval_seeds.split("-")) if a.eval_seeds else None
        pool = build_pool([Path(p) for p in a.paths], rng, a.data_dir)
        out = Path(a.out_dir)
        write_jsonl(out / "pool.jsonl", pool)
        n = write_jsonl(out / "eval.jsonl", sample(pool, a.n_eval, a.seed))
        info = {"pool": len(pool), "eval": n, "games": len({i["match_id"] for i in pool}), "out_dir": str(out)}
        ruleset = items_ruleset(pool)
        if ruleset != "v1":
            info["ruleset"] = ruleset
        print(json.dumps(info))
    else:
        excl = {r["id"] for p in a.exclude for r in read_jsonl(p)}
        pool = read_jsonl(a.pool)
        items_ruleset(pool)
        rows = sample(pool, a.n, a.seed, excl)
        n = write_jsonl(a.out, rows)
        print(json.dumps({"fresh": n, "excluded": len(excl), "out": a.out}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
