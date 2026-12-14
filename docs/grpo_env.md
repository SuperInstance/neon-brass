# GRPO branch environment

*2026-12-08. Code: `game/runner/branch_{server,core,runner,selftest}.gd`, `game/runner/state_clone.gd`, `harness/grpo_env/` (`branch_client.py`, `branch_service.py`).*

The environment scores one LLM move in online GRPO:
1. Restore a scripted-vs-scripted match to the decision at tick T.
2. Apply the reply for seat p at T + latency, using the in-game LLM path (`LlmController.commands_from_reply`: extract, then repair, then `validate_batch`, then the runner's scheduler).
3. Play on H ticks with the source match's scripted bots. Seat p's bot takes over again `takeover_ticks` after T.
4. Return the position score D.

The reward compares D with the seat's own scripted move at the same state.

## Run it

```sh
godot --headless --path game --import                                   # once per checkout
godot --headless --path game -s res://runner/branch_selftest.gd         # determinism checks (v1 25 + v2 43; --only=v1|v2)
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

The reward (approved mix; `Scorer(weights={"format", "agreement", "game"})` changes it):

`0.2 * format_valid + 0.5 * agreement + 0.3 * sigmoid((D_model - D_baseline) / sigma)`
- `format_valid` = parsed_ok × accepted_frac, the sim's own accept/reject of the calls.
- `agreement` = intent-set F1 of the reply's valid calls vs the teacher's reference decision (`halo_task/score.py`, the offline eval's headline metric).
- `D_baseline` is the teacher's move at the same latency, horizon and takeover. It is cached per state; concurrent callers share one request.
- The game term mainly penalises blunders: it cannot separate a good move from waiting (see Noise and signal).
- Gemma 4 native `<|tool_call>call:…<tool_call|>` calls are split out the way llama-server / `backend_hf` do it.
- Unparsable native calls count against `accepted_frac`.
- `BranchPool` keeps each source match on one process, so that process's snapshot cache gets the hits.

## The service (for a GRPO trainer)

`branch_service.py` runs one scoring service per node over a `BranchPool` and a `Scorer`. Halo's rollout manager round-robins episodes over its env actors, so a group's G replies land on G actors; with a Godot process per actor each would restore the state again. Through the service they all reach the process holding that state's snapshot: one restore per group, the rest clones.

```sh
python3 harness/grpo_env/branch_service.py serve --port 8765 --procs 8 --work-dir /tmp/nb_branch
python3 harness/grpo_env/branch_service.py selftest --work-dir /tmp/nb_branch   # Godot setup, then branch_selftest.gd;
                                                                                 # passes only on "N passed, 0 failed"
python3 harness/grpo_env/branch_service.py probe --rows grpo.jsonl --n 20        # teacher / wait / blunder replies
```

- `make_client(**cfg)` (the Halo env's reward client) starts the service if none answers on the port, under a file lock, and refuses a running one whose reward settings differ.
- `POST /score {"item", "reply", "latency_ticks"}` returns `{"reward", "format_valid", "agreement", "game", "D_model", "D_baseline", "restore", ...}`; `GET /health` returns the settings and counts (requests, restores by kind, Godot restarts).
- An item may carry its source match inline (`item["source"]`, the pool's `sources/*.source.json`); the service writes it under `work_dir/sources/`.
- Setup: Godot from `$NB_GODOT` or PATH, else (Linux) the 4.7.2 zip is downloaded into `work_dir`; a game dir without `.godot/` is imported once (copied into `work_dir` first if read-only); an unwritable HOME is replaced for the Godot processes.

Measured, 20 pool states × 8 replies (2 each of teacher, wait, all-units attack-move, unparsable text) through the Halo env on an M4, groups sent together: 20 restores and 140 snapshot hits. Mean rewards: teacher 0.850, wait 0.333, blunder 0.275, unparsable 0.133. Teacher beat wait and blunder in 20 of 20 states, wait beat unparsable in 20 of 20, blunder beat unparsable in 19 of 20.

Linux x86_64 (HF Jobs `cpu-upgrade`, `python:3.12-slim`, Godot 4.7.2 downloaded in the job): selftest 25/25 (rollout of 600 ticks 252 ms, about 1.5–2× the M4), and `probe` on 20 pool states gave the same D as the M4 for all 60 replies, every restore passing the source's hash checkpoints.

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
- All 400 finished games (hard vs hard and hard vs normal), seeds 1100–1199, git `a47ba95` (rebuilt after the batch finished).
- 12000 rows (30 per game): early 5244, mid 5234, late 1522.
- 1600 rows are wait-only.
- 58 MB; each game's source file is about 1 KB.
- Restores verify against every hash checkpoint (the 20-state probe above, on macOS and Linux).
- As env-GRPO rows (`competition/neon_brass/grpo/make_grpo_rows.py` in the Halo submission, source inline): the private dataset `akshayrakheja/neon-brass-grpo-v1`, 73 MB.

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

## Ruleset v2

*2026-12-11, branch `akshay-rakheja/grpo-v2`. Measured on pre-freeze v2 rules (doctrine and drone values were still being balanced): the numbers are indicative; rebuild the pool and rerun the noise study on the frozen data-run traces.*

**What changed for v2.**
- `state_clone.gd` needed no v2 special case: tech, research in progress (`rtech`, `rprog`), doctrines, masts (shared objects stay shared through the memo), sensors, abilities and cooldowns (`ab_ready`), bases, slows and jams (`slowed_until`, `jammed_until`), drones, reveals, `mast_hold` and the v2 bot's memory are all script variables, which the generic copy covers. The v2 bot's preset table `P` is shared but only ever reassigned, never mutated. The only change: the Sim stub is built with the source's ruleset.
- `state_clone.digest()` is a SHA-256 over every script variable of the sim, both bots and the runner's scheduler (shared objects become back-references, so aliasing is checked too). `branch_runner.deep_digest()` uses it. It is test-only (about 80 ms).
- `branch_core.gd` reads `.jsonl.gz` traces and takes the ruleset from `match_start` when the config lacks it.
- **D in v2:** V also counts the cost of research done or in progress (priced like production; a cancelled research is refunded). `D_parts` reports `tech`, `masts` (owned) and `mast_hold`. Masts are not valued: their income lands in brass, and a mast win lands in the ±3000 win bonus. v1 values are unchanged.
- `halo_task`: GRPO validates and scores v2 replies with the offline eval's v2 scorer (docs/halo.md, Ruleset v2): research must be startable at that lab now, an ability needs a caster that has it ready (sweep: the Suits hq only) and the right target, and a build tile must be in the decision's placement set, the exact tiles the sim's placement rule accepts in that state (`placements.py`), listed in the state or not. `build_pool.py` attaches the set to every v2 row; a v2 item without it is refused by score, agreement, `make_grpo_rows.py --ruleset v2` and the Halo env's reset. There is no listed-spot approximation. The Halo env's per-call tool messages use the same in-order verdicts as the scorer (`validate_calls`), so a legal tile the state does not list is `ok` and an illegal one is `bad_spot`. v2 items also index `expansion_spots` (informational). `tools_v2.json` is a byte copy of `game/ai/tools_v2.json` (14 tools). Agreement, `eval.py`, the Halo env and the row builder pick the tool list by the item's ruleset (`score.item_ruleset`, routing only). v1 items are byte-identical.

**Determinism evidence** (`branch_selftest.gd`: 68 passed, 0 failed, v1 25 + v2 43; rerun on the v2 integration branch with balance candidate D, 2e6d7b7). A hard Hackers `overclock` vs hard Suits `drone_wing` match on district_two (seed 4371; knobs passed through `tune`, so the bot tables are untouched; the source runs 10642 ticks) plays every one of 16 v2 mechanics inside the checked windows: research, tech done, doctrine, masts owned / capturing / held, sensors, drones, unit / building / player ability cooldowns, slows, jams, reveals, depots, and waiting units. Of the 48 digest ticks in the windows, each mechanic is live in: depots 48, masts owned 48, waiting 48, doctrine 45, tech done 36, sensors 32, research 29, building ability cooldown 27, mast held 25, drones 15, mast capturing 13, slowed 11, unit ability cooldown 10, jammed 6, reveals 5, player ability cooldown 2. The seed is tied to the balance data: seed 4343, used before candidate D, now runs 13516 ticks and never has unit / player ability cooldowns or jams live in the windows, so a balance change means re-checking the seed (`--only=v2`). At seat 0's decisions at ticks 3050, 6039 and 8418:
- the replay restore's state hash and full deep digest (sim, both bots, scheduler) equal the source's, and every hash checkpoint passes;
- a clone's digest equals its original's;
- replay and clone stay digest-identical to the source every 100 ticks for 1500 ticks;
- the snapshot path (advance from tick 0, advance from an earlier snapshot, cache hit) gives the source's digest;
- the latency-0 baseline reproduces the source's hash and digest at T + H;
- a research reply (mobility at lab 80, seat 0, T = 6039, affordable) passes the v2 tool table, is accepted by the sim, puts tech in `D_parts`, and gives the same D (165.0) twice and under replay and clone restores.

Pool check: 60 league_v2r_g1 traces (recorded at `d04d009`) restore on `be0e4bb` with all checkpoints passing (`--verify 6`: 6/6 sources, 68 checkpoints).

**Pool for training: rebuild on the frozen traces.** A pool only restores on the game code that recorded it, so a pool built from today's traces is not the training pool. On the frozen data-run commit:

```sh
python3 harness/grpo_env/build_pool.py <frozen v2 trace dirs> --out-dir traces/grpo_pool_v2r \
    --ruleset v2 --per-match 8 --verify 20 --procs 8
python3 <halo>/competition/neon_brass/grpo/make_grpo_rows.py traces/grpo_pool_v2r --out grpo_v2.jsonl \
    --ruleset v2 --exclude <eval items.jsonl>      # also writes grpo_v2.jsonl.manifest.json
```

- `build_pool.py` reads `.jsonl` and `.jsonl.gz` traces and `.replay.json(.gz)` checkpoints. It keeps one ruleset (mixing raises an error), skips unfinished traces and omniscient seats, refuses eval seeds and LLM seats, and counts sources without checkpoints. Only the recorded teacher seats become rows.
- v2 placement sets: after sampling, `build_pool.py` re-runs each chosen decision's game in Godot from its pool source (`halo_task/placements.py` and `placements.gd`, up to `--procs` processes; `--godot`, `--game-dir` as for the branch server) and stores the valid build tiles in `state.placement`. It uses the eval port's three guards, and any failure stops the build: the re-run passes the source's hash checkpoints, the restored state matches the trace's observation (brass, own building ids), and every build the game accepted for the reference is a tile of its set. `pool_summary.json` reports `placements` (games, decisions, checkpoints verified, games without checkpoints). `--placements FILE...` takes precomputed `placements.py` output instead; a chosen decision without a line stops the build. Like `--verify`, this needs the game code that recorded the traces. `harness/tests/test_grpo_v2.py` `PoolPlacementsGodotTest` runs it on a short real v2 match.
- `make_grpo_rows.py --ruleset v2` refuses rows that are not v2, lack a placement set, are not rules-only (`prompt_opts.rules` on, advisor off), carry more than one system prompt, or come from more than one known git sha. The manifest records rows, matches, the seed range, the system prompt's sha256, the git shas and the 14 tool names.
- Scratch pool from 60 random league_v2r_g1 traces at `--per-match 8`: 376 rows from 47 games (skipped 8 with no teacher seat and 5 omniscient), early 148 / mid 107 / late 121, 37 wait-only. Rows are about 17 KB; the system prompt is 9341 characters and the same for both factions.

**Noise and signal, v2** (24 pool states, 8 per phase, K=3, takeover 100, latency 0, `--bad-moves`; on an M4 with load average about 30).

| H | noise std RMS (median) | teacher vs wait: equal / teacher better (of the rest) | teacher vs stop workers: better / SNR | teacher vs suicide: better / SNR |
|---|---|---|---|---|
| 600 | 281 (1.8) | 25% / 56% | 79% / 0.41 | 88% / 1.01 |
| 1200 | 279 (25) | 13% / 52% | 83% / 0.23 | 83% / 1.12 |

- The pattern matches v1: the game term catches blunders and cannot separate a good move from waiting. It is somewhat weaker than v1's 89% / 0.85 and 90% / 1.85 at 100 / 600, but 24 states give wide error bars (about ±15 points).
- Seven of 24 states ended inside the horizon (|D| ≥ 2000), which is the heavy tail.
- The teacher's commands sent through the reply path gave baseline's D exactly in 83% of states (mean |ΔD| 10 at H 1200).
- Repeating a request gave an identical D, and replay restore equalled clone restore.
- Cost on the loaded M4: replay restore 3.5 s (mean T 4642), clone restore 62 ms. A request with clone restore and a 1200-tick rollout took 1.0 s. The selftest's 600-tick v2 rollout took 0.74–0.86 s, about 2.5× v1 on the same machine.

**Reward for v2.** Per mix on the same 24 states at H 600: how often the teacher's own commands, sent as a reply, out-reward each other move; in brackets, the mean reward gap.

| mix (format / agreement / game) | teacher reply > wait | > stop workers | > suicide | reward noise RMS |
|---|---|---|---|---|
| A, approved 2026-12-08: 0.2 / 0.5 / 0.3 | 92% (0.47) | 100% (0.53) | 100% (0.52) | 0.03 |
| B, outcome: 0.2 / 0 / 0.8 | 46%, 25% equal (0.02) | 79% (0.08) | 88% (0.23) | 0.09 |
| **C, outcome + anchor: 0.2 / 0.1 / 0.7** | **88% (0.11)** | **96% (0.17)** | **88% (0.29)** | 0.07 |
| D, game only: 0 / 0 / 1 | 46% (0.03) | 79% (0.10) | 88% (0.29) | 0.11 |

- **A** separates perfectly, but only because a reply equal to the teacher's scores agreement 1 by construction. Half the reward is copying the scripted bot's intents, which is procedure rather than results (the rules-only principle). SFT already trained that.
- **B and D** reward results only. But at 100-tick takeover a do-nothing reply ties the teacher (the bot resumes and plays the same plan). With no KL term (`beta: 0`), the policy can drift toward passive replies that would lose a real match, where no bot takes over.
- **C (recommended; set in `harness/grpo_halo/env-grpo-nb-v2-e2b.yaml`)** makes the game term the main signal. It keeps a 0.1 agreement anchor that breaks the wait-vs-teacher ties. A reply that beats the teacher by about 85 D or more near the centre still outranks a perfect copy (0.1 / 0.7 of sigmoid slope at sigma 150).
- This is a change from the approved mix, and it needs the owner's OK. The code default (`branch_client.Scorer`) stays 0.2 / 0.5 / 0.3. To run A, set `w_agreement: 0.5` and `w_game: 0.3` in the yaml.

**Halo side** (`harness/grpo_halo/`; first commit = verbatim copies of halo-private `work@10e6b741`, so `git diff` shows the v2 changes).

| here | in the Halo submission |
|---|---|
| `nb_env.py` | `competition/neon_brass/grpo/nb_env.py` |
| `make_grpo_rows.py` | `competition/neon_brass/grpo/make_grpo_rows.py` |
| `env-grpo-nb-v2-e2b.yaml` | `competition/neon_brass/grpo/env-grpo-nb-v2-e2b.yaml` |
| `launch_env_grpo_nb_v2.sh` | `competition/neon_brass/hf_jobs/launch_env_grpo_nb_v2.sh` |

- `nb_env.py` gains `ruleset` (`v1` default, as before; `v2` serves the 14 tools and refuses non-v2 rows at reset).
- The yaml keeps the v1 config's keys: `environment_kwargs.ruleset: v2`, the reward weights above, 12 Godot processes, dataset `akshayrakheja/neon-brass-grpo-v2`, 150 steps, saves every 25 steps.
- The launcher requires `MODEL` (the merged SFT v2 checkpoint; it overrides the yaml's placeholder) and runs the branch selftest on the Linux node before training.
- `sync_to_halo.py --grpo-halo` copies the four files. It refuses if Halo changed `nb_env.py` or `make_grpo_rows.py` since `work@10e6b741`.

**Launch plan (one GRPO run, two `rtx-pro-6000` jobs at $2.75/h each).**
- Per step: 16 prompts × G=8 = 128 episodes, plus 16 teacher baselines. That is 144 rollouts of 600 ticks and 16 restores.
- Godot: 12 processes on the trainer node (23 vCPUs). Per group, one replay restore (about 5 s at T 6000 on Linux, estimated from v1's Linux/M4 ratio and v2's 2.5× rollout cost) plus 9 × (clone + 0.6 s rollout), so about 11 s. That is about 180 process-seconds per step, 15–25 s of wall time on 12 processes, and it overlaps generation.
- Step time: v1's smoke ran 86 s a step. v2 prompts are longer, so expect 90–150 s.
- 150 steps: 4–6.5 h including setup (image, Godot download and import, the selftest of about 1–2 min) and six evals. Cost $22–36; the 9 h timeout caps it at $49.50.
- Smoke first: `MAX_STEPS=2 TIMEOUT=1h`, about 25 minutes and $2–3. Check the selftest line, `reward/*` spread within groups, the `restore` counts in `service_8765.log`, and that no restore errors.
- Checkpoints every 25 steps, so an earlier one can be evaluated and submitted if time runs short before the Dec 13 23:59 PT cutoff.

**v2 caveats.**
- Rules were pre-freeze when measured. Rerun `noise_study.py` (n 24–50) on the frozen pool before the run if time allows.
- Cross-platform: the selftest proves Linux is self-consistent. Only `build_pool --verify` or `branch_service.py probe` on Linux proves the frozen traces (recorded on macOS) restore there, and v2 has not been probed on Linux yet. The smoke run surfaces it as restore errors.
- Mast hold progress toward a mast victory is not in D, except through the win bonus when the hold completes inside H.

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
- **Binary:** the standard export template is not needed. The plain editor binary runs headless, also on `python:3.12-slim` (it warns that libfontconfig is missing and runs).
  - `https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip` (78 MB; `_linux.arm64.zip` for ARM). `branch_service.py` downloads it when no Godot is found on Linux.
  - Unzip, then set `NB_GODOT=/path/Godot_v4.7.2-stable_linux.x86_64`.
- **Parallelism:** one process per core. It is single-threaded, about 3500 ticks/s on M4. Linux x86 cores are likely slower, so measure once.
