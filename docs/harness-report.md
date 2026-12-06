# HARNESS lane report (branch `akshay-rakheja/nb-harness`)

## What works, and the command that proves it
Run all commands from the repo root. Run `godot --headless --path game --import` once first.

- **Headless match (spec §7/§8), summary JSON on stdout:**
  `godot --headless --path game -s res://runner/cli_main.gd -- --match=default --seed=7`
  It uses the real `Sim` when `game/sim/sim.gd` exists, otherwise the dev fake.
- **All three time modes and the think-cost rules.** `fast` charges `ceil(latency/50)` ticks. `fixed` charges `fixed_latency_ticks`. `realtime` applies the commands when the answer arrives. `max_think_ms` timeouts and scripted bots (cost 0, at most one decision per 10 ticks) are handled too:
  `python3 -m unittest harness.tests.test_integration_godot` (or the full suite below). It checks `apply_tick`, `ready_tick` spacing, `last_decision` injection and timeouts against the written traces.
- **Trace (§11) with reward shaping, replay (§13) and the thinking sidecar:**
  `python3 harness/validate_traces.py traces/<dir> --replays <dir>/replays`
- **Determinism check** (re-run the replay, compare `final_hash`, report the first diverging 1000-tick checkpoint):
  `godot --headless --path game -s res://runner/cli_main.gd -- --verify-replay=recordings/run_default.replay.json`
- **Parallel batches, with LLM endpoints serialised, a manifest, stats and parallel replay verification:**
  `python3 harness/run_batch.py harness/batches/bots.json --verify`
- **Halo export** (sft, kto, grpo, or the neutral §12 format):
  `python3 harness/halo_export.py traces/<batch> --out traces/exports/x.jsonl`
- **Tests:** `python3 -m unittest discover -s harness/tests -t harness/tests`. 30 tests pass, including headless Godot end-to-end.
- **Milestone "bot vs bot headless writes valid traces" with the real SIM-lane `Sim`** (nb-sim 485ae90, merged in a throwaway worktree): 12 matches across 4 faction combos × 3 seeds. All 12 ended in a win, 12,824 decisions validated, 12/12 replays hash-verified, and the batch took about 9 s at parallel 6. All 30 tests also pass with `NB_REAL=1` against the real sim.

## Stubbed or pending
- No AI-lane controllers exist yet. `scripted` falls back to `game/runner/dev/fake_bot.gd`, which reads only §9 fields and drives the real sim (it builds a barracks and attacks). `llm` errors out unless `--allow-fake-llm` is passed.
- Not tested against a real model call: the async path is exercised only by the latency-emulating `dev_llm`.
- `main.gd` is not wired yet (the UI lane owns it). The harness uses `-s res://runner/cli_main.gd`, so it does not depend on `main.gd`.
- Rendered replay playback belongs to the UI/REPLAY lane. The runner exposes `ReplayIO.verify()`, and `MatchRunner` provides `advance_realtime`, `submit_human` and the `decision_made` signal for the UI.
- The format was checked against Halo's docs only. No Halo training run was done, since that needs NVIDIA GPUs. See `docs/halo.md`.

## Interface requests and deviations for the lead
1. **AI lane factory.** The runner loads the first file that exists among `res://ai/controller_factory.gd`, `factory.gd` and `controllers.gd`. It must have a static `create(cfg: Dictionary, player: int) -> Controller`. Please add this to the spec.
2. **AI lane prompt_meta.** Please return `prompt_meta` from `decide()` with `model`, `backend` and `system_hash`, and ideally `system_prompt` + `user_prompt` (or `messages`), so the Halo export reproduces the exact prompt. Optionally export `game/ai/tools.json`. Also add an optional `cancel()` method, which the runner calls on a `max_think_ms` timeout.
3. **UI lane, `main.gd`:** `if Runner.run_from_args(OS.get_cmdline_user_args()): return`. For rendered matches use `Runner.prepare_match(...)`. Details are in `docs/harness.md`.
4. **Replay `actions[].tick`** is the `sim.tick` at the time of submission; the command is applied by the next `step()`. The replay also stores `final_hash_hex`, because Godot's JSON reader parses 64-bit ints as doubles.
5. **Additive trace fields:**
   - decision lines: `controller`, `timed_out`, `next_ready_tick`, `applied_tick`, `notes`, and `reward.terminal`/`final` on the last decision
   - `match_end`: `final_hash(_hex)`, `players[]` think stats
   - runner-local result errors `dropped_over_limit` and `not_applied`
6. **Reward weights:** brass shaping (`0.001`/brass) adds about +6 over a match against ±1 for the terminal, so returns mostly measure economy. Suggest about `0.0001`, or scaling the terminal up.
7. **Possible SIM/map balance issue** (observed with the dev bot, so weak evidence): Suits beat Hackers 6/6, and in the Suits mirror player 1 won 3/3.
