# AI lane (`game/ai/`)

Controllers that play Neon Brass through the same §5 tool schema a human uses:
a scripted bot (easy/normal/hard) and LLM controllers for local and remote models.
The runner (`game/runner/`) schedules them; this lane never touches sim state.

All commands below run from the repo root. Run `godot --headless --path game --import` once
after a fresh checkout so `class_name`s resolve.

## Quick commands

| What | Command |
|---|---|
| Unit tests (tools, reasoning, prompt, bot, catalog, mock LLM servers) | `godot --headless --path game -s res://ai/tests/run_all.gd` |
| Bot vs bot on the real sim | `godot --headless --path game -s res://runner/cli_main.gd -- --match=default --p0=scripted:hard --p1=scripted:normal --f0=hackers --f1=suits --seed=1` |
| LLM vs bot on the real sim | `godot --headless --path game -s res://runner/cli_main.gd -- --match=default --p0=llm:ollama:qwen2.5:7b-instruct --p1=scripted:easy --time-mode=fast --max-ticks=3000` |
| One LLM decision on a fixture | `godot --headless --path game -s res://ai/dev/llm_smoke.gd -- --backend=ollama --model=qwen2.5:7b-instruct` |
| Detect local backends | `... llm_smoke.gd -- --detect` |
| Pull an Ollama model (streamed progress) | `... llm_smoke.gd -- --pull=qwen3-4b` |
| Download a GGUF (resumable) and serve it with llama-server | `... llm_smoke.gd -- --download=gemma3-1b --serve` |
| Bot vs bot on the AI-lane fake world | `godot --headless --path game -s res://ai/dev/bot_match.gd -- --p0=hard --p1=normal --world=fake` |
| Regenerate `game/ai/tools.json` | `godot --headless --path game -s res://ai/dev/export_tools.gd` |

`llm_smoke.gd` flags: `--backend=ollama|llama_server|mlx|openai_compat|remote_api`, `--model`,
`--base_url`, `--provider=anthropic|openai`, `--api_key_env=VAR`, `--fixture=early_game|mid_game|under_attack`,
`--faction`, `--runs=N`, `--max_think_ms`, `--think=true|false`, `--native_tools=true|false`, `--json`.
Exit 0 means at least one valid command, 1 means the model answered with nothing valid, 2 means a connection or config error.

## Files

| File | Role |
|---|---|
| `controller.gd` | `Controller` base (§8): `decide(obs, ctx)`, `prepare()`, `cancel()`, `shutdown()`, `thinking_partial` signal |
| `controller_factory.gd` | `AiFactory.create(cfg, player, faction := "")`, the runner's entry point (§15) |
| `tools.gd`, `tools.json` | One table drives the OpenAI and Anthropic tool schemas, the text tool list and validation/normalisation (`validate`, `validate_batch`). `tools.json` is generated and a test checks that it matches the table. |
| `scripted_bot.gd` | `ScriptedBot`, easy/normal/hard, uses only `observe()` data |
| `llm_controller.gd` | `LlmController`: prompt, chat, reasoning extraction, repair, validation, rolling notes |
| `llm/*.gd` | Async clients: `ollama_client` (`/api/chat`, NDJSON), `openai_client` (llama-server, MLX, any OpenAI-compatible server; SSE), `anthropic_client` (Messages API) |
| `net/ai_http.gd` | Polling HTTPClient wrapper: streaming lines/chunks, abort, timeout, redirects, Range resume |
| `prompt.gd` | Prompts. Lite (default): short system prompt with a build-order cheat sheet and a plain-text state. Full: JSON observation. Both include the spec's think-time rule verbatim, `ctx.last_results` and `Notes`. |
| `advisor.gd` | Stateless advisor for lite prompts. From one observation it suggests numbered, valid next commands (opener, macro, defend, attack wave). |
| `reasoning.gd` | Thinking capture and fallback tool-call parsing: native, `<tool_call>` tags, fenced JSON, bare JSON |
| `repair.gd` | Observation-aware fixes for common small-model mistakes. Each repair is logged in `raw.repairs`. |
| `game_rules.gd` | Costs, pop and footprints from `game/data/*.json`, with fallbacks |
| `model_catalog.gd`, `data/model_catalog.json` | Model list with RAM hints, Ollama tags and HF GGUF files |
| `model_downloader.gd` | Backend detection, Ollama pull, GGUF download to `user://models/`, llama-server spawn and stop |
| `dev/` | Fixtures, fake world, match driver, CLIs |
| `tests/` | Test suites, plus an in-process mock HTTP server for client tests |

## Controller configs

Use runner shorthand (`scripted:hard`, `llm:ollama:<model>`, `remote_api:<model>`) or a full dict in the match config:

```json
{"type": "scripted", "level": "hard"}
{"type": "llm", "backend": "ollama", "model": "qwen2.5:7b-instruct", "max_think_ms": 20000}
{"type": "llm", "backend": "llama_server", "base_url": "http://127.0.0.1:8080", "model": "local"}
{"type": "llm", "backend": "mlx", "base_url": "http://127.0.0.1:8080", "model": "mlx-community/..."}
{"type": "remote_api", "provider": "anthropic", "model": "claude-sonnet-5-5", "api_key_env": "ANTHROPIC_API_KEY"}
{"type": "remote_api", "provider": "openai", "base_url": "https://...", "model": "...", "api_key_env": "OPENAI_API_KEY"}
```

Optional LLM keys:
- `prompt`: `lite` (default) or `full` (the JSON observation prompt)
- `advisor` (lite, default true): show numbered advisor suggestions
- `advisor_pick` (default true): the model can issue suggestions by writing `USE 1,3` instead of writing each call
- `max_commands` (lite default 6, full 12)
- `think` (bool; on local backends lite mode defaults to false, and `max_tokens` to 384)
- `native_tools` (force true or false)
- `repair` (default true)
- `default_wait_ticks`
- `temperature`
- `num_ctx`
- `effort` (Anthropic, default `low`)

API keys are read only from the environment variable named by `api_key_env`, never from config files.

## Scripted bot

The build order is worker, then barracks, then factory. After that it:
- expands workers and spreads them across brass nodes,
- defends buildings within `defend_radius`,
- scouts,
- sends attack waves that regroup, then advance as a blob and retreat when outnumbered,
- focuses the HQ and uses the hijack ability (hard only).

For placement it prefers the sim's `obs.available.build_spots`, which are already checked against terrain and explored tiles. If there are none, it falls back to its own ring search. It targets `obs.map.enemy_start` until it sees the enemy HQ.

The bot reads `ctx.last_results`, the runner's submit results for its previous decision:
- `cant_afford` sets an exact cost floor, parsed from the "costs N" detail.
- `bad_placement` moves it to the next spot at once.
- `no_ability` stops hijack attempts.

Without `ctx.last_results` (older runners) it falls back to inferring failures from the observation.

| Level | Decides every | Workers | Barracks | First wave | Extras |
|---|---|---|---|---|---|
| easy | 40 ticks | 8 | 1 | 8 units at 6:00 | no regroup |
| normal | 20 ticks | 12 | 2 | 8 at 4:00 | regroup, focus HQ |
| hard | 10 ticks | 16 × 8/carry (Suits 13) | 3 (+2 factories) | 10 at 3:00 (Hackers 14) | value-based army comparisons, hijack, attacks with a 1.2× value advantage |

The hard-only flags in `LEVELS.hard` are:
- `value_compare`: the "strong enough", "outnumbered" and retreat checks compare brass value, not unit counts, because Suits field fewer and pricier units. "Maxed" counts fielded pop only, since `obs.resources.pop` includes queued units.
- `carry_scaled_workers`
- `tank_pref`: off, because it measured worse.
- A per-faction override: `"hackers": {"first_wave": 14, "wave_growth": 2}`.

A controller config can override any level parameter, for sweeps. For example: `{"type": "scripted", "level": "hard", "tune": {"suits": {"workers": 14}}}`.

Results on the real sim, on the district_one map with lead's 'mid' Enforcer stats (hp 105, dmg 11, pop 2, cost 85):

| Matchup (16 seeds × both seats) | Before | After |
|---|---|---|
| hard Hackers vs normal Suits | 28 of 30 | 30 of 32 |
| hard Suits vs normal Hackers | 3 of 30 | 32 of 32 |
| hard vs normal, Hackers mirror | 26 of 30 | 28 of 32 |
| hard vs normal, Suits mirror | 19 of 30 | 30 of 32 |

From `python3 harness/balance_report.py --run harness/batches/balance.json` (30 seeds × 4 faction combos):

| Pairing | Result |
|---|---|
| hard vs hard, Hackers vs Suits | Hackers win 56.7% (34 of 60, CI 44–68); before, 85–100% |
| normal vs normal, Hackers vs Suits | 50.0% |
| Mean match length | hard 8.8 min, normal 10.2 min |

The earlier all-Hackers data (before the mid stats) had hard beating normal 8 of 8 and normal beating easy 8 of 8. Replays verify.

Hard pulls workers to defend only if the data says workers deal damage. In the current `units.json` they don't (`dmg: 0`).

## LLM path

Each decision runs these steps:
1. Build the prompt: system prompt, then the compacted observation, last cost ("X ms = Y ticks"), rolling notes and the `available` hints.
2. Call `client.chat`, streaming thinking through `thinking_partial`. The call is aborted at `max_think_ms`.
3. Extract reasoning and tool calls (`reasoning.gd`).
4. Repair common mistakes (`repair.gd`).
5. Validate with `validate_batch`.

The output is at most 12 commands, counting `note` (first) and `wait` (last).

On timeout the controller returns no commands and a latency of `max_think_ms`, and the runner calls `cancel()`. Models without native tool support (for example gemma3, or llama-server without a tool template) use a `<tool_call>{json}</tool_call>` text protocol. Support is detected through `/api/show` on Ollama and `/props` on llama-server.

`prompt_meta` holds the model, backend, system and user prompts and the tools hash. `raw` holds the parser used, repairs, rejected and dropped calls, and the token split.

Measured on an Apple Silicon laptop with Ollama, fixture prompts of about 2–3k tokens:

| Model | Latency | Commands | Notes |
|---|---|---|---|
| qwen2.5:7b-instruct (native tools) | about 17 s warm, 28 s cold | 4 valid per decision | — |
| gemma3:4b (text protocol) | 7–13 s | 1–5 valid | repeats plans; about 17% rejected in a runner match |
| qwen3:1.7b (thinking) | 20–46 s | 0–2 valid | long streamed thinking |
| gemma3-1b GGUF (spawned llama-server) | 1.8 s | 1 valid | — |

In a runner match on the real sim, qwen2.5:7b-instruct played Hackers against `scripted:easy`
for 3000 ticks with `--time-mode=fast` and seed 1. The two runs below differ in whether the
spot-snapping and train-building repairs and the extra `build_spots` prompt line were in place.

| Run | Decisions | Average latency | Commands accepted | Main problems |
|---|---|---|---|---|
| Before the fixes | 20 | 7.6 s | 5 of 33 | invented build coordinates; trained workers at the barracks |
| After the fixes | 15 | 10.2 s | 27 of 29 | never built a barracks in 3000 ticks, so it is not a threat yet |

In the second run, the 2 `not_applied` commands were still pending when the match hit its tick limit.

At these latencies an LLM gets one decision every 150–550 ticks in `fast` mode, so it is far slower than the bot. Expect it to lose to `scripted:easy` until there are fine-tuned or faster models.

## Models

`data/model_catalog.json` lists 17 verified entries:
- Qwen2.5: 3b, 7b
- Qwen3: 1.7b, 4b, 4b-2507
- Qwen3.5: 0.8b, 2b, 4b, 9b
- Gemma3: 1b, 4b
- Gemma4: e2b, e4b
- Llama3.2: 1b, 3b

It also has 2 placeholder entries (`"placeholder": true`, repo `TODO-neon-brass/...`) for future fine-tunes.

GGUFs download to `user://models/<repo>/<file>` with `.part` resume, and are never written into the repo. Set `HF_TOKEN` for gated repos.

## Stubbed or untested

- The fine-tune catalog entries are placeholders.
- The remote API clients (Anthropic, OpenAI) are tested only against the in-process mock server, because no real key was available.
- MLX was not installed, so it is covered by the OpenAI-compatible mock and has not been tested live.
- The Anthropic client does not stream; its thinking arrives with the final response.
- Thinking-token counts from Ollama are estimates (chars/4), flagged with `reasoning_estimated`.

## Deviations and requests for the lead

- The model catalog lives at `game/ai/data/model_catalog.json` (the AI lane owns it), not `game/data/`.
- `AiFactory.create(cfg, player, faction := "")` takes an optional third argument. Without it, controllers learn their faction from `obs.faction`.
- `ctx.last_results` was added in `game/runner/match_runner.gd` (a minimal AI-lane edit, as requested). It is `[{"cmd": {...}, "result": {"ok", "error"?, "detail"?}}]` for the controller's previous decision. Results for commands not applied yet read `"pending"`. The spec §8 ctx line could mention it.
- **Request (sim lane):** a multi-unit command is rejected whole when one listed unit died during the think delay (error `dead`). An LLM's unit lists are 50–200 ticks old when applied, so in LLM matches this is the most common rejection. Ignoring dead ids when at least one listed unit is alive would fix it.
- Observation compaction for prompts happens in this lane (`AiPrompt.compact_obs`). The exact user prompt is recorded in `prompt_meta.user_prompt`.
- `note` is returned as the first command and `wait` as the last. Both count toward the 12-command cap, matching the runner.
