# Harness: headless matches, traces, replays, batches, Halo export

HARNESS lane. Code: `game/runner/` (GDScript) and `harness/` (Python 3, stdlib only).
Run all commands from the repo root. `godot` means `/opt/homebrew/bin/godot` (4.7.2).

## Quick start

```sh
# 0. once per checkout, and after other lanes add class_name scripts: refresh Godot's class cache
godot --headless --path game --import

# 1. one headless bot-vs-bot match (real sim if game/sim/sim.gd exists, else the dev fake sim)
godot --headless --path game -s res://runner/cli_main.gd -- --match=default --seed=7
#    -> prints one JSON summary line: {"winner":1,"ticks":4886,"wall_ms":1156,"trace":"...","replay":"...",...}
#    -> writes traces/run_default.jsonl, recordings/run_default.replay.json (+ .thinking.jsonl)

# 2. determinism check: re-run the replay and compare final_hash (exit 0 ok, 3 mismatch)
godot --headless --path game -s res://runner/cli_main.gd -- --verify-replay=recordings/run_default.replay.json

# 3. validate traces against spec §11
python3 harness/validate_traces.py traces/run_default.jsonl --replays recordings/

# 4. a parallel batch, with replay verification and aggregate stats
python3 harness/run_batch.py harness/batches/bots.json --verify

# 5. export to Halo SFT rows (see docs/halo.md)
python3 harness/halo_export.py traces/bots --out traces/exports/bots_sft.jsonl

# 6. tests (unit + headless Godot end-to-end; NB_SKIP_GODOT=1 skips the Godot ones)
python3 -m unittest discover -s harness/tests -t harness/tests
```

With `main.gd` wired up (UI lane, see "Interface for main.gd"), the spec §7 form works too:
`godot --headless --path game -- --match=path/to/config.json`.

## CLI (`--` user args)

| arg | meaning |
|---|---|
| `--match=<config.json>` or `--match=default` | Run a match. The config follows spec §6. Relative paths resolve against `$NB_OUT_ROOT`, else the repo root. `default` = scripted vs scripted, hackers vs suits, seed 1234. |
| `--verify-replay=<replay.json>` | Headless determinism check. `--replay=X` together with `--headless` does the same. |
| `--seed=N --speed=F --time-mode=realtime\|fast\|fixed --max-ticks=N --fixed-latency=N` | config overrides (§7) |
| `--p0=… --p1=…` | Controller: a JSON object, or shorthand `scripted[:level]`, `llm:<backend>:<model>`, `remote_api:<model>`, `human`, `dev_bot`, `dev_llm[:latency_ms]`. |
| `--f0=hackers\|suits --f1=…` | factions |
| `--trace=<path> --replay-out=<path> --match-id=<id> --map=<res://…>` | outputs and map |
| `--dev` | Force the dev fake sim and dev bots (`runner/dev/`). |
| `--allow-fake-llm` | If no AI-lane factory exists, `llm` players become latency-emulating dev bots. |

Exit codes: 0 ok; 1 config or runtime error (stdout gets `{"error": …}`); 3 replay hash mismatch.

Example: an LLM against a bot, fast mode, from the shell:
```sh
godot --headless --path game -s res://runner/cli_main.gd -- --match=default \
  --p0=llm:ollama:qwen2.5:7b-instruct --p1=scripted:normal --time-mode=fast --max-ticks=24000 \
  --trace=traces/qwen_vs_bot.jsonl --replay-out=recordings/qwen_vs_bot.replay.json
```

## Scheduling (spec §8), as implemented in `runner/match_runner.gd`

For each tick X, with `sim.tick == X` before stepping:
1. Submit the pending commands whose `apply_tick <= X`. Each command goes to `Sim.submit(p, cmd, -1)` and is applied by the next `step()`. Results are written into the decision's trace record.
2. Each AI player with `ready_tick <= X` and no call in flight gets `obs = sim.observe(p)`. The runner injects `obs.last_decision = {cost_ticks, cost_ms, thinking_tokens}`, then calls `decide(obs, ctx)`.
   - In `fast` and `fixed` modes the call is awaited, so the sim is paused. In `realtime` mode it is started and not awaited, so the sim keeps ticking.
   - `ctx = {tick, last_cost:{ms,ticks}, time_mode, player, notes, max_think_ms, match_id}`
3. Submit commands that are already due (cost 0). Then `sim.step()` and collect events.

| | rule |
|---|---|
| cost | Scripted: 0. `fixed`: `fixed_latency_ticks`. `fast`/`realtime`: `ceil(latency_ms / 50)`. `latency_ms` comes from the controller's result, or from wall-clock measurement if missing. |
| timeout | `max_think_ms` (per controller, default 20000). Commands become `[]` and the cost is charged as `max_think_ms`. The controller's optional `cancel()` is called. |
| apply_tick | `fast`/`fixed`: `T + cost`. `realtime`: `max(T + cost, tick at which the answer arrived)`. |
| next ready | `max(apply_tick, T + 1) + wait_ticks` (`wait` is clamped to 1..200). Scripted controllers: at least `T + 10`. |
| per decision | At most 12 commands; extras get the result `{"ok":false,"error":"dropped_over_limit"}`. `wait` and `note` are handled by the runner and never sent to the sim (`{"ok":true,"local":true}`). Up to 3 notes of at most 200 chars each are passed back in `ctx.notes`. |

Headless runs are a plain `while` loop over `tick_once()` with no frame limit. The loop yields to the engine only while an async (LLM) call is in flight, which lets HTTP make progress. `realtime` headless runs are paced by wall clock × `speed`.

## Trace (spec §11)

JSONL with `v`, `match_id` and `type` on every line: one `match_start`, then `decision` lines, then one `match_end`. Extra fields the runner adds (validators must ignore unknown fields):
- `match_start`: `time_mode`, `tick_ms`. `controllers[i].impl` is the script that was actually used, either an AI-lane factory or a dev fake.
- `decision`: `controller`, `time_mode`, `timed_out`, `next_ready_tick`, `applied_tick`, `notes`, and `raw` (if the controller returns it). `reward.shaping` holds the components (`brass`, `value`, `think`) plus the raw deltas (`d_brass_gathered`, `d_enemy_value_destroyed`, `d_own_value_lost`, `interval_ticks`). The player's last decision also has `reward.terminal` and `reward.final`.
- `match_end`: `final_hash`, `final_hash_hex`, `value_lost`, and `players[]` (decisions, timeouts, avg_latency_ms, avg_cost_ticks, commands, rejected, dropped).

Reward follows spec §11. A decision's step reward covers the interval from its tick to the same player's next decision, so a decision line is written when the next one starts, or at match end. Value destroyed and lost come from `Sim.stats()[p].value_lost` when the sim provides it. Otherwise they come from `death` events × unit cost from `data/units.json`. `returns[p]` is the sum of step rewards plus the terminal reward, and the validator checks this.

Human players are traced through `MatchRunner.submit_human(p, cmd)`. Each call writes a `decision` line with `controller:"human"`, cost 0 and reward 0.

## Replay (spec §13) and determinism

`recordings/<id>.replay.json` = `{v, config, actions:[{tick, player, cmd}], final_hash, final_hash_hex, ticks, winner, checkpoints:{"1000": hex, …}}`.
- `tick` is the `sim.tick` at the moment the command was submitted, so the command was applied by the next `step()`. Replay re-submits each action at exactly that point. Rejected commands are recorded too, since they replay deterministically.
- Commands are canonicalised before submission, both live and on replay: JSON round-trip, integral numbers become ints, `x`/`y` are floats except for `build`. Live and replayed dicts are therefore identical.
- `final_hash_hex` is the value that gets compared. Godot's JSON reader turns 64-bit ints into doubles, which is why the hex form exists. `checkpoints` hold the state hash every 1000 ticks, so a mismatch reports `first_divergence`.
- The thinking sidecar `<id>.thinking.jsonl` has one `{tick, apply_tick, player, thinking}` line per decision that produced thinking.

To check determinism for a whole batch, run `python3 harness/run_batch.py <batch> --verify`, or set `"verify_replays": true` in the batch. Every replay is re-run in parallel.

## Batches (`harness/run_batch.py`)

Batch file (JSON):
```json
{
  "batch_id": "bots",
  "base_config": {"map": "res://data/maps/district_one.json", "max_ticks": 72000, "time_mode": "fast"},
  "pairings": [{"name": "normal_vs_hard", "p0": {"type": "scripted"}, "p1": {"type": "scripted", "level": "hard"}}],
  "seeds": {"start": 1, "count": 10},
  "factions": [["hackers", "suits"], ["suits", "hackers"]],
  "repeats": 1,
  "parallel": 4,
  "timeout_s": 3600,
  "endpoint_concurrency": {"http://127.0.0.1:11434": 1},
  "verify_replays": true,
  "dev_fakes": false
}
```
- Jobs are pairings × factions (default: all 4 combos) × seeds × repeats. Each match gets the id `<pairing>__<f0[0]><f1[0]>__s<seed>`.
- Parallelism defaults to CPU count / 2. A match with an LLM player holds a slot on its endpoint: `base_url`, or the backend's default URL, or `remote:<provider>`. Each endpoint allows 1 match at a time by default, so local models are never hit concurrently, while bot-vs-bot matches fill the remaining slots.
- Output in `traces/<batch_id>/` (gitignored): `<match_id>.jsonl`, `replays/`, `configs/`, `logs/` (stdout and stderr per match), `manifest.json` (per-match summary, exit code, wall time, verify result) and `stats.json`. Stats cover win rate per controller label, per faction and per pairing, average match length in ticks and game-minutes, average think latency and cost in ticks, and the replay verify tally.
- Flags: `--parallel N`, `--verify`, `--dev`, `--max-ticks N`, `--dry-run`, `--no-import`, `--out DIR`, `--godot PATH`.
- `--stats-only traces/<batch_id>` recomputes `stats.json` from the manifest.
- Before each batch it runs `godot --import` (skip with `--no-import`) and passes `NB_GIT_SHA` to the child processes.

### Long unattended runs (overnight data collection)

```sh
# local + free: scripted hard vs normal/hard in parallel, qwen3:1.7b vs normal one at a time on Ollama
python3 harness/run_batch.py harness/batches/overnight.json --hours 8 --resume
# paid teacher data: Claude Sonnet 5.5 vs the hard bot (export ANTHROPIC_API_KEY first; run one match to measure cost)
python3 harness/run_batch.py harness/batches/overnight_claude.json --until 07:30 --resume
# then: training rows from every finished match
python3 harness/halo_export.py traces/overnight --out traces/exports/overnight_sft.jsonl
```
- `--hours N` / `--until HH:MM` repeat the batch with fresh seeds (the seed block shifts by its span each round) until the deadline. No match starts after it; running ones finish within `timeout_s`.
- `--resume` skips matches whose trace already ends with `match_end`, so a crashed or stopped run picks up where it left off.
- `manifest.json` / `stats.json` are rewritten after every match and merged with earlier runs of the same batch.
- Each match's `players[]` summary has `errors`: LLM calls that failed (missing key, HTTP errors, refusals). A slot with a bad key shows up there, and in the traces as `raw.error`.
- `python3 harness/cost_report.py traces/<batch>` totals API tokens (input, cache read/write, output incl. thinking) and dollars per match, per decision and per wall-clock hour. Run `harness/batches/cost_probe_claude.json` (one paid match) before an overnight Claude batch. The Anthropic client caches the system prompt + tools per request, so after the first call that prefix bills at the cache-read rate.
- `halo_export.py` drops failed or timed-out LLM decisions by default (`metadata.failed`; `--keep-failed` keeps them), so a dead API key never becomes "do nothing" training data.

Sample batches: `harness/batches/dev_smoke.json` (dev fakes, about 1 min), `bots.json`, `llm_vs_bot.json` (Ollama qwen2.5 7B against the scripted bot).

## Interface for main.gd (UI lane) and rendered modes

```gdscript
# main.gd _ready():
if Runner.run_from_args(OS.get_cmdline_user_args()):
    return   # headless match / verify: the runner prints the summary and quits the tree itself
```
`run_from_args` returns `false` for anything it does not own: the menu, rendered matches (config `headless: false` in a windowed run) and rendered `--replay`. For rendered play or spectating:
```gdscript
var r = Runner.prepare_match(args, config_dict)   # {"runner": MatchRunner, "error": String}
var runner = r.runner
runner.decision_started.connect(...)   # (player, tick): show "thinking..."
runner.decision_made.connect(...)      # (player, info{thinking, commands, cost_ticks, latency_ms, ...}): thinking panel
func _process(delta): await runner.advance_realtime(delta)   # realtime mode at runner.speed
runner.submit_human(player, cmd)                             # human input, traced
runner.sim.view(-1)                                          # rendering
runner.finish()                                              # when runner.is_over(); writes trace end + replay
```
`ReplayIO.verify(path)` is the headless re-simulation. A rendered replay player can follow the same loop (submit actions at their tick, then `step()`) and read thinking from the sidecar.

## How the runner finds Sim and controllers (`runner/factory.gd`)

- **Sim:** `res://sim/sim.gd` (`Sim.new(config)`). If it is missing, or `--dev` / `"dev_fakes": true` is set, the runner uses `res://runner/dev/fake_sim.gd`.
- **Controllers:** the runner looks for the first existing file among `res://ai/controller_factory.gd`, `res://ai/factory.gd` and `res://ai/controllers.gd`. That file must have a static `create(cfg: Dictionary, player: int) -> Controller`; `make`, `from_config` and `create_controller` are also accepted. Without one, `scripted` falls back to the dev bot. `dev_bot` / `dev_llm` always use the dev bot, which reads only §9 observation fields, so it also drives the real sim. `llm` fails clearly unless `--allow-fake-llm` is passed.
- Controller result keys the runner reads: `commands`, `thinking`, `latency_ms`, `tokens`, `raw`, `prompt_meta` (`model`, `backend`, `system_hash`, optional `system_prompt`, `user_prompt`, `messages` for export). Optional methods: `prompt_meta()`, `cancel()` (called on a `max_think_ms` timeout).

## Dev fakes (`game/runner/dev/`)

- `fake_sim.gd` is a small deterministic stand-in with the §2 API. The HQ trains workers and infantry, and the sim handles barracks, gathering, combat and the HQ win condition. Integer milli-tiles and a seeded RNG make its replays verify.
- `fake_bot.gd` is a §9-only bot: it gathers, trains, builds one barracks and attack-moves. With `latency_ms > 0` (`dev_llm`) it awaits a timer and returns thinking text and token counts, which exercises fast, realtime and timeout accounting without a model.

**Local GGUF players and eval seeds.** A batch can start its own llama-servers. `"llama_servers": [{"gguf": "local:gemma-4-E2B_q4_0-it.gguf", "port": 18080}]` starts each one with the game's flags (`--jinja`), unless something already answers on that port, and stops it at the end. `local:` means the game's local model folder (`$NB_MODELS_LOCAL` overrides). Seeds 900000–909999 are reserved for evaluation (`harness/eval_split.json`): only batches with `"purpose": "eval"` play them, and `halo_export.py` never exports them. See docs/halo.md.
