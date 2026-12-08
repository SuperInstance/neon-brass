# GRPO branch environment

*2026-12-08. Code: `game/runner/branch_{server,core,runner,selftest}.gd`, `game/runner/state_clone.gd`, `harness/grpo_env/`.*

The environment scores one LLM move in online GRPO:
1. Restore a scripted-vs-scripted match to the decision at tick T.
2. Apply the reply for seat p at T + latency, using the in-game LLM path (`LlmController.commands_from_reply`: extract, then repair, then `validate_batch`, then the runner's scheduler).
3. Play on H ticks with the source match's scripted bots. Seat p's bot takes over again `takeover_ticks` after T.
4. Return the position score D.

The reward compares D with the seat's own scripted move at the same state.

## Run it

```sh
godot --headless --path game --import                                   # once per checkout
godot --headless --path game -s res://runner/branch_selftest.gd         # determinism checks (25)
godot --headless --path game -s res://runner/branch_server.gd           # the server (JSON lines)
python3 harness/grpo_env/build_pool.py <traces...> --out-dir traces/grpo_pool_v2 --per-match 30
python3 harness/grpo_env/noise_study.py traces/grpo_pool_v2 --n 200 --procs 8 --out traces/grpo_noise_v1.json [--bad-moves]
python3 -m unittest discover -s harness/tests -t harness/tests -p test_grpo_env.py
```

Python usage (stdlib only, so it runs in a Ray actor):

```python
from branch_client import BranchPool, Scorer          # harness/grpo_env on sys.path
pool = BranchPool(n=8)                                 # $NB_GODOT (or godot on PATH), $NB_GAME_DIR (default ../../game)
sc = Scorer(pool, pool_dir="traces/grpo_pool_v2")      # horizon 600, takeover 100, sigma 150 by default
r = sc.reward(item, completion_text, latency_ticks=40) # float in [0, 1]; details in sc.last
```

The reward is `0.2*parsed_ok + 0.1*accepted_frac + 0.7*sigmoid((D_model - D_baseline)/sigma)`.
- `D_baseline` is the teacher's move at the same latency, horizon and takeover. It is cached per state.
- Gemma 4 native `<|tool_call>call:…<tool_call|>` calls are split out the way llama-server / `backend_hf` do it.
- Unparsable native calls count against `accepted_frac`.
- `BranchPool` keeps each source match on one process, so that process's snapshot cache gets the hits.

## Request / response

Request: one JSON object per line.

```json
{"id": 1, "match": "<pool>/sources/X.source.json | trace .jsonl | .replay.json", "tick": T, "player": p,
 "reply": "PLAN: … <tool_call>{…}</tool_call>", "native_calls": [{"name", "arguments"}],
 "latency_ticks": 40, "horizon": 600, "horizons": [600, 1200], "k": 1, "salt": 0,
 "takeover_ticks": 100, "baseline": false, "advisor_pick": false, "max_commands": 12, "restore": "clone|replay"}
```

`calls` is an alias for `native_calls`. Control requests:
- `{"cmd": "ping"}` returns stats.
- `{"cmd": "clear"}` drops the snapshot cache.
- `{"cmd": "quit"}` stops the server.

Response:

```json
{"id", "D", "D_k": [per continuation], "D_h": {"600": mean}, "D_hk": {"600": [per k]}, "D_std", "horizon",
 "D_parts": {"me": {"V", "brass", "units", "buildings", "queued", "n_units", "hq_hp_pct"}, "enemy": {…}, "win_bonus"},
 "winner": -1|0|1|2, "end_tick", "parsed", "n_calls", "accepted": [cmds the sim took],
 "rejected": [{"stage": "validate"|"sim", "error", …}], "dropped", "accepted_frac", "repairs", "parser",
 "forced_decision", "restore": "cache_hit|advance|replay", "verified_ticks", "ms_restore", "ms"}
```

On failure the response is `{"id", "error"}`.

Godot prints a banner and warnings on stdout. The first protocol line is `{"type":"ready"}`, and a blank line or EOF stops the server.

**Score.**
- D = V(me) − V(enemy) ± 3000 if someone has won by `end_tick`.
- V = 0.75 × banked brass + cost of living units + cost of buildings (finished or under construction) + cost of queued production.
- HQ damage is not in D. It is reported in `D_parts.*.hq_hp_pct`.

**Rules the server applies.**
- **Restore.** The source is re-run from its config. Both seats must be scripted. `record_prompt` is dropped; it does not change play.
- **Hash checks.** The source replay's checkpoints are compared every 1000 ticks up to T. A mismatch means the game code differs from the code that recorded the source, and it is returned as an error.
- **Eval seeds** (900000–909999) are refused. `NB_ALLOW_EVAL_SEEDS=1` overrides this.
- **Snapshot cache.** The default restore method is `clone`. The server keeps a snapshot at every restored T, up to 24, evicting the least recently used (`NB_BRANCH_SNAPSHOTS` changes the limit). A request at a cached T costs one in-memory fork. A request at a later T advances from the nearest earlier snapshot of the same match.
- **Randomness.** The sim's only RNG is the ±25% damage jitter. `salt` 0 keeps the source's RNG stream, so with latency 0 and takeover 10, baseline reproduces the source match exactly (the selftest checks the hash). Continuation k uses salt + k, and a non-zero salt reseeds the RNG at T.
- **Takeover.** Seat p's bot next decides at max(the runner's next-ready tick = T + latency + wait, T + `takeover_ticks`). The server's default is 10, the bot's own interval; the client uses 100. The opponent bot plays on unchanged.
- **Forced decisions.** If T is not a decision tick of seat p in the source, a decision is forced and `forced_decision` is set. Pool states are always real decision ticks.

## Numbers

All numbers are from an Apple M4, one Godot process per request stream.

**Pool (current).** `traces/grpo_pool_v2` is built from `traces/scripted_teacher_v2`, which has the final prompt.
- 310 finished games (hard vs hard and hard vs normal), seeds 1100–1199, git `a47ba95`.
- 9300 rows (30 per game): early 4141, mid 4132, late 1027.
- 1240 rows are wait-only.
- 45 MB, of which each game's source file is about 4 KB.
- Restores verify against every hash checkpoint, spot-checked on 6 mid and late states.
- Re-run `build_pool.py` once the v2 batch finishes.

**Where the measurements come from.** The cost and noise numbers below were measured on the earlier v1 pool: `scripted_teacher_v1`, 400 games, seeds 1000–1099, git `4854347`, 16,000 rows. Between `4854347` and `a47ba95` only `game/ai/prompt.gd` changed. The sim and the bots are identical, so the numbers carry over to v2.

**Cost.**

| | ms |
|---|---|
| clone restore (snapshot hit) | 12–18 |
| replay restore (mean T = 5877) | 2159 |
| rollout | about 3500 ticks/s: H=600 ≈ 110–195 ms, H=2400 ≈ 680 ms |
| one request, H=600, k=1, cache hit | 111 (early), 195 (mid), 189 (late) |
| G=8 group plus baseline, first touch of a state | 1.5 s (early), 2.8 s (mid), 4.3 s (late) |
| same group with replay restore per request | about 8 × (2.2 s + 0.2 s) ≈ 19 s |

Cloning is 100–200× cheaper than replaying to T, so it is the default. Replay restore and clone restore give identical D (24 of 24 states), and repeating a request gives an identical D (200 of 200).

**Noise and signal.** Settings: K=4 (salts 0–3), latency 0, 200 states for teacher vs wait (the teacher-vs-wait column and the noise column), and a separate 100 states for the bad-move contrasts. The table reports how often D ranks the teacher's move above the other move.

| takeover / H | teacher vs wait: equal / teacher better (of the rest) | teacher vs stop all workers: teacher better / SNR | teacher vs suicide attack-move: teacher better / SNR | noise std, RMS (median) |
|---|---|---|---|---|
| 10 / 600 | 63% / 49% | 84% / 0.38 | 90% / 1.74 | 245 (8) |
| 10 / 1200 | 57% / 50% | 72% / 0.30 | 89% / 1.45 | 399 (32) |
| 10 / 2400 | 52% / 60% | 70% / 0.41 | 87% / 1.48 | 690 (159) |
| **100 / 600** | 56% / 51% | **89% / 0.85** | **90% / 1.85** | 192–258 (9) |
| 100 / 1200 | 54% / 47% | 84% / 0.48 | 87% / 1.49 | 416 (33) |
| 100 / 2400 | 49% / 50% | 80% / 0.45 | 87% / 1.23 | 733 (132) |

SNR = mean |ΔD| / (√2 · per-evaluation noise std), for one K=1 evaluation. The noise has heavy tails: the median std is small, and fights or win flips make the RMS large.

**Reading.**
- D reliably penalises gross mistakes: throwing the army and workers at the enemy base, or idling the economy.
- D does **not** separate the teacher's move from waiting. They are equal in about half to two thirds of states, and a coin flip in the rest. The bot takes over and re-issues the teacher's orders a few ticks later, so the difference is mostly chaos from a small delay.
- Longer horizons add noise faster than they add signal.

**Recommended settings.**
- H = 600.
- `takeover_ticks` = 100 (about one Gemma decision interval).
- K = 1. K=4 halves the noise std at 4× the cost.
- sigma = 150. That is about the median gap for an idled economy: suicide lands at sigmoid(−3) and stop-workers at about sigmoid(−0.7), while equal moves stay at 0.5.

## Caveats

- **What the reward can and cannot teach.** It is a "don't blunder" reward plus format and validity terms. It will not teach fine strategic preferences. For that, use more continuations, a longer takeover, or the agreement score from `halo_task`.
- **Pinned to the git sha.** Restores depend on the exact game code. A sim or bot change makes the source checkpoints fail with an explicit error. Rebuild the pool after such changes.
- **Teacher via the reply path vs baseline.** Sending the teacher's reference commands through the reply path gives the same D as baseline in 75–78% of states. The rest differ because the bot's memory (pending builds and similar) was not updated by the reply.
- **Opponent strength.** The opponent is the source's own bot: hard in hard-vs-hard games, normal in hard-vs-normal games.
- **Wins inside H** add ±3000, which is part of the heavy noise tail.

## Linux / container

- **Folders the server needs:** `game/project.godot`, `game/ai/`, `game/runner/`, `game/sim/`, `game/data/`, about 0.9 MB in total.
  - `game/assets/`, `render/`, `ui/` and `main.*` are not needed.
  - There are no autoloads.
  - Checked by copying exactly these five into an empty directory. The import took 2 s and created a 24 KB `.godot/`, and the branch selftest passed 25/25.
- **Pool files:** the pool directory (`pool.jsonl` + `sources/`, 45 MB for 9.3k rows) and `harness/grpo_env/` + `harness/halo_task/gemma4_calls.py` + `harness/common.py` + `harness/eval_split.json` for the client.
- **Setup:**
  - Run `godot --headless --path game --import` once; it needs `game/` writable for `.godot/`, or bake that directory into the image.
  - Godot also writes logs under `$HOME/.local/share/godot`, so HOME must be writable.
- **Binary:** the standard export template is not needed. The plain editor binary runs headless.
  - `https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip` (78 MB; `_linux.arm64.zip` for ARM). Both URLs were checked with a HEAD request, not downloaded.
  - Unzip, then set `NB_GODOT=/path/Godot_v4.7.2-stable_linux.x86_64`.
- **Parallelism:** one process per core. It is single-threaded, about 3500 ticks/s on M4. Linux x86 cores are likely slower, so measure once.
