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
| LLM vs bot on the real sim | `godot --headless --path game -s res://runner/cli_main.gd -- --match=default --p0=llm:ollama:qwen3:1.7b --p1=scripted:easy --time-mode=fast --max-ticks=12000` |
| One LLM decision on a fixture | `godot --headless --path game -s res://ai/dev/llm_smoke.gd -- --backend=ollama --model=qwen3:1.7b` |
| Detect local backends | `... llm_smoke.gd -- --detect` |
| Pull an Ollama model (streamed progress) | `... llm_smoke.gd -- --pull=qwen3-4b` |
| Download a GGUF (resumable) and serve it with llama-server | `... llm_smoke.gd -- --download=gemma3-1b --serve` |
| In-game model picker check through the real UI (window needed; screenshots + JSON) | `godot --path game --resolution 1600x900 -s res://ai/dev/picker_check.gd -- --model=qwen3:1.7b --watch=300` (shots go to `user://picker_check/`, or `--out=DIR`) |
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
- `plan` (lite, default true): the reply must start with `PLAN: <1-2 sentences of strategy>`. The reply text streams into the thinking panel; see "Strategic thinking in lite mode" below.
- `think` (bool; on local backends lite mode defaults to false, and `max_tokens` to 384)
- `native_tools` (force true or false)
- `repair` (default true)
- `default_wait_ticks`
- `temperature`
- `num_ctx`
- `effort` (Anthropic, default `low`)

API keys are read only from the environment variable named by `api_key_env`, never from config files.

In Match Setup, a Remote API slot takes either a pasted key or an env var name. A pasted key is put into a process-local env var (`NEON_BRASS_API_KEY_P<n>`), and only that name goes into the config, trace and replay. The slot says where its key comes from, and START is blocked while no key is found. Apps launched from Finder or the dock do not see shell exports, so the env var route needs the game started from a shell. When a call fails (no key, 401, 404, 429, refusal), the thinking panel shows the reason in red and the controller backs off with a `wait`: 200 ticks for config or auth errors, 60 for transient ones. The error is also kept in the trace as `raw.error`.

**Local GGUF files (no download).** Any `*.gguf` file, or a symlink to one, in `user://models/local/` (on macOS `~/Library/Application Support/Godot/app_userdata/Neon Brass/models/local/`) shows up in the picker as "<file> · llama-server (local file)". START launches llama-server with it, so models already on disk elsewhere work without copying. Example: `ln -s /path/to/gemma-4-E2B_q4_0-it.gguf ".../Neon Brass/models/local/"`. Gemma 4 E2B (q4_0) checked this way: native tools via `--jinja`, 1.6–4.2 s per lite decision, 4 valid commands per call.

**Scripted teacher prompts (`record_prompt`).** `{"type": "scripted", "level": "hard", "record_prompt": true}` makes the bot also record, on every decision, the lite prompt an LLM in its seat would get (`prompt_meta.system_prompt`, `user_prompt`, `teacher: true`, `prompt_opts`). It uses `LlmController.lite_messages`, the same function the LLM controller calls. The defaults match an imitation target of a PLAN line plus tool calls: `{"native_tools": true, "advisor": true, "advisor_pick": false, "plan": true, "max_commands": 12}`. With `plan` on, the bot turns its reasons for the decision (defend, wave, regroup, build, eco…) into a 1-2 sentence plan in an LLM's words and stores it in `raw.plan` (`ScriptedBot.plan_text`). Turns where it only waits get "Nothing needs new orders right now, so I wait for production." Pass a dict to override the options, and run the trained student with the same options. The bot's play is unchanged (same final hash with and without it), and the match runs about 5% slower. Export with `halo_export.py ... --controller-type scripted --winner-only --skip-wait-only`; the bot's debug line is not exported as reasoning (`--keep-bot-thinking` keeps it).

**PLAN in exports.** `halo_export.py` puts `raw.plan` into the assistant message's `content` as `PLAN: <plan>` for every controller (LLM turns get it from their reply, teacher turns from `plan_text`), so the PLAN is part of the SFT target, followed by the tool calls. If the LLM's visible prose was merged into its thinking, the PLAN line is removed from `reasoning_content` so it is not trained twice. `--no-plan` leaves content empty.

**Grouped units (fixed).** When a side has more than 30 units, the sim groups own units by type (spec §9). The lite state text failed on those groups and came out empty, and the advisor undercounted workers and army, so big late-game LLM prompts had no STATE section. `AiPrompt.own_units()` now expands groups for both.

The Local LLM model picker lists installed models first (marked ●: in Ollama, or a GGUF already downloaded for llama-server). Installed Ollama models that are not in the catalog are added at the top too.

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

### Lite mode: prompt, advisor and `USE`

Local models now use the lite prompt by default (`prompt: "lite"`). It has three parts:
- A short system prompt with a build-order cheat sheet.
- A plain-text state of a few hundred tokens instead of the JSON observation. It includes `ctx.last_results` ("Last turn: 3 accepted; REJECTED: build barracks → bad_placement …").
- Up to about six numbered **advisor** suggestions from `advisor.gd`, rendered as ready-made `<tool_call>` lines.

The model can write its own calls, or answer `USE 1,3` (or `USE all`) to issue suggestions by number. On local backends lite mode turns thinking off and caps output at 384 tokens. The full JSON prompt is still available with `prompt: "full"`.

### Results against `scripted:easy`

Setup: the real sim through the runner, `district_one`, `--time-mode=fast` (each think costs its wall-clock latency in ticks), 12,000-tick cap, LLM in seat P0. Hardware: an Apple Silicon laptop with Ollama 0.40, 'mid' Enforcer stats.

"Army" is the largest army each side fielded at once. "Accepted" counts non-wait commands the sim accepted.

| Model (lite + advisor + `USE`) | Games | Wins | Avg latency | Army (LLM vs easy) | Accepted | Notes |
|---|---|---|---|---|---|---|
| **qwen3:1.7b** (default) | Hackers s1–4, Suits s1–2 | **5 W, 1 L** (wins at 3900–4642 ticks) | 0.85–1.1 s | 12–17 vs 2–11 | 103–184 / 122–215 | lost Hackers s4 at 10,776 ticks after training 51 units to easy's 29 and still losing the fights |
| gemma3:4b (text protocol) | Hackers s1 | 1 W (6200 ticks) | 4.4 s | 22 vs 3 | 100 / 165 | 35 `dead` rejections |
| qwen2.5:7b-instruct | Hackers s1–3, Suits s1 | 2 W, 2 L | 3.5–4.4 s | 10–14 vs 4–14 | 52–118 / 73–163 | lost Hackers s1 and s2 at about 9600–9800 ticks |
| gemma3:1b (text protocol) | Hackers s1 | 0 W, 1 L | 0.5 s | 10 vs 14 | 116 / 128 | issued only 146 of 654 suggestions; first barracks at 2425 ticks |
| qwen3:4b (Ollama tag) | Hackers s1–2 | 0 W, 2 L | 16–18 s | 0 vs 16 | 1–17 | the tag is Qwen3 *Thinking*: ignores `think=false` and fills the 384-token cap with reasoning |

**Baselines and ablations:**

| Configuration | Games | Result | Notes |
|---|---|---|---|
| Advisor alone (a stub server that answers `USE all` instantly) | Hackers s1–4, Suits s1–2 | 1 W, 4 L, 1 D | It follows every suggestion at once, attacks with 10-unit waves and loses all 4 Hackers games. The models above do better than the advisor alone, so the model's choices matter. |
| qwen2.5:7b, lite, no advisor | Hackers s1–2 | 0 W, 2 L | 6.2 s per decision; 17–21 commands accepted per game |
| qwen2.5:7b, advisor shown but no `USE` | Hackers s1 | 0 W, 1 L | 5.8 s; it copies some calls by hand |
| qwen2.5:7b, full JSON prompt | Hackers s1, 6000 ticks | draw | 12.4 s per decision; army of 3 against 12 |

How to read these results:
- The samples are small: 1–6 games per model, mostly as Hackers. Treat the table as a ranking, not a win rate.
- The wins depend on the advisor. Without it, the best model (qwen2.5:7b) lost both games. With it, the models mostly pick suggestions (qwen3:1.7b issued 1215 of 1317 offered suggestions, 92%). They still beat the advisor played blindly, so they are not just rubber-stamping.
- Speed matters more than size here. The 1.7B model makes 3–4 decisions in the time the 7B model makes one.
- In these runs the most common rejection was `dead`: back then, a multi-unit command was rejected whole when one listed unit had died during the think delay. Since #24 the sim skips dead or unknown ids and reports them as `"skipped": [ids]` on an ok result (docs/spec.md §5). It fails with `dead` or `no_such_entity` only when no listed unit is left. The next most common rejection is `cant_afford`, from picking several spend suggestions at once.
- Earlier, against the pre-'mid' sim, the same configurations scored: qwen2.5:7b 2 of 2, qwen3:1.7b 2 of 2, gemma3:4b 2 of 2, gemma3:1b 1 of 2.

Reproduce one row with this command (one JSON result line; add `--trace=` for the full trace):

```
godot --headless --path game -s res://runner/cli_main.gd -- --match=default \
  --p0='{"type":"llm","backend":"ollama","model":"qwen3:1.7b"}' --p1=scripted:easy \
  --f0=hackers --f1=suits --seed=1 --time-mode=fast --max-ticks=12000
```

The default model is **qwen3:1.7b** (catalog `"default"`, the only `recommended` entry). It won 5 of 6 games against easy, it is about 4× faster than qwen2.5:7b, it needs 1.8 GB and about 5 GB RAM, and it supports native tools in Ollama. qwen2.5:7b-instruct is the stronger-looking but slower alternative for machines with 9+ GB free.

### Strategic thinking in lite mode (#30)

Lite mode turns model reasoning off for speed. On its own, that would leave the Thinking Panel showing only `USE 1,2`. With `plan: true` (the default):
- **Prompt:** the reply must start with `PLAN: <1-2 sentences on the strategy right now and why>`, then the `USE` line and/or tool calls. The system prompt gives one example, a defensive one so the model doesn't copy it in economy states. The user prompt ends with the same reminder.
- **Streaming:** the controller passes `on_content` to the client. While no reasoning tokens are streaming, the reply prose (tool-call blocks cut off) is emitted as `thinking_partial`, so the panel types the plan live. The model's own reasoning tokens, when enabled, still take precedence.
- **Recording:** `decision.thinking` is the model's own text ("PLAN: … USE 1,2"; nothing added by the controller), `raw.plan` holds the extracted plan, and `prompt_meta.plan` records the setting.
- **Honest accounting:** the extra tokens are part of the measured latency, so they cost game ticks like any other think time.

Examples from a match:
- "PLAN: I will gather workers to collect brass from node 13 to increase my brass pool and train 1 infantry at barracks 25 to strengthen my defense. USE 1,2"
- "PLAN: Defend with all 4 army units to counter the enemy fighters near my base, send the idle workers to the brass node to gather more brass, and train a worker at the hq."

A/B test: qwen3:1.7b vs `scripted:easy`, same seeds (Hackers s1–4, Suits s1–2), current sim (dead ids skipped), `--time-mode=fast`, run alternately:

| | `plan: true` (default) | `plan: false` |
|---|---|---|
| Wins | **6 of 6** | 6 of 6 |
| Mean ticks to win | 4362 | 4265 |
| Latency per decision | 1.45–1.63 s (mean 1.56 s) | 0.88–1.07 s (mean 1.00 s) |
| Decisions per game | 109 | 151 |
| Commands accepted | 627 / 733 (86%) | 812 / 989 (82%) |
| Largest army (LLM vs easy) | 12–17 vs 2–11 | 12–16 vs 2–11 |
| Decisions with a PLAN line | 119 of 119 (Hackers s1) | — |

The plan costs about 0.55 s per decision and about 2% longer wins, with no lost games, so it stays on. Set `"plan": false` to get the fastest possible decisions.

### In-game model picker check (#27)

`ai/dev/picker_check.gd` drives the real menus. It uses no flags in `main.gd` and does not create the config directly.
1. It loads `main.tscn` and clicks **Spectate AI vs AI**.
2. It sets Player 1 to *Scripted · easy*.
3. It opens the Player 2 **Model** dropdown, picks another model, then picks **Qwen3 1.7B (default) · ollama**.
4. It sets the speed to 2x and clicks **START MATCH**.
5. It watches the match and prints a JSON summary.

Buttons get synthetic mouse clicks; dropdowns are opened with a mouse press, then navigated with arrow keys and Enter. The model list is long, so its popup opens over the button, and a mouse release there would pick whatever row lies under the cursor.

Result on a 1600×900 window (Apple Silicon laptop, Ollama):
- **Picker:** the default qwen3:1.7b is first in the list. Its note shows the Ollama tag, URL, size, licence, `[recommended]` and the benchmark line.
- **Match config:** the built config was `{"type":"llm","backend":"ollama","model":"qwen3:1.7b"}`. Lite mode then added `think: false` and `max_tokens: 384` on its own.
- **Play:** the LLM made 83 decisions at an average of 1.12 s. Its 109 commands were train, build, gather and attack_move.
- **Outcome:** qwen3:1.7b won at tick 4898 (4:04 game clock at 2x), 25 kills to 6. An earlier full run also won, at tick 4799.
- **Thinking panel:** the LLM card fills in during play. While a request is in flight it shows "thinking… 1.2s (≈ 24 ticks of game time)". After each decision it shows the model's text with a typewriter effect, then the tool calls, then running stats ("84 decisions · avg 1119 ms · total think cost …").

At the time of this check (before #30), the panel showed the model's reply, not streamed reasoning. Lite mode turns thinking off for speed, so no `thinking_partial` events arrived (0 in the run). Since #30 the reply starts with a PLAN line and streams into the panel. The text is what the model wrote: usually `USE 1,2`, sometimes a sentence ("The advisor suggests training infantry at barracks 25 and 43, and attacking the enemy hq area… USE 1,2,3"). The tool-call list under it shows what the picks did.

Screenshots:
- [`picker_setup.png`](screens/picker_setup.png)
- [`picker_model_dropdown.png`](screens/picker_model_dropdown.png)
- [`picker_match_20s.png`](screens/picker_match_20s.png)
- [`picker_match_90s.png`](screens/picker_match_90s.png)
- [`picker_game_over.png`](screens/picker_game_over.png)

Gaps (filed for the UI lane):
- #29: the picker cannot pull a missing model. It only warns that the model must be served first. `AiModelDownloader.ensure()` could back a "Get model" button.
- #28: the thinking panels run about 10 px past the right edge at 1600×900, which cuts off their stats lines.

## Models

`data/model_catalog.json` lists 17 verified entries:
- Qwen2.5: 3b, 7b
- Qwen3: 1.7b, 4b, 4b-2507
- Qwen3.5: 0.8b, 2b, 4b, 9b
- Gemma3: 1b, 4b
- Gemma4: e2b, e4b
- Llama3.2: 1b, 3b

It also has 2 placeholder entries (`"placeholder": true`, repo `TODO-neon-brass/...`) for future fine-tunes. `neon-brass-gemma4-e2b-ft` is the Halo competition model: a Gemma 4 E2B derivative under the Gemma Terms of Use, played as a q4_0 GGUF.

The top-level `"default"` (read with `AiModelCatalog.default_entry()`) is `qwen3-1.7b`. `recommended()` and the UI picker sort it first.

GGUFs download to `user://models/<repo>/<file>` with `.part` resume, and are never written into the repo. Set `HF_TOKEN` for gated repos.

I checked both download paths end to end (#11):
- **Ollama `/api/pull`** with streamed progress, via `llm_smoke.gd -- --pull=<id>`: gemma3:1b, 769 MB in 21 s; qwen2.5:7b, 4.7 GB in 88 s; qwen3:4b, 2.5 GB in 44 s.
- **GGUF from Hugging Face** (`gemma3-1b`, 806 MB), via `llm_smoke.gd -- --download=gemma3-1b --serve`:
  1. I killed the download at 425 MB. Re-running resumed from the `.part` file.
  2. It spawned `llama-server` and passed the `/props` probe.
  3. It made one fixture decision: 1 valid command, 1.24 s.
  4. It stopped the server.

**Disk space (#26).** `AiModelDownloader` guards both download paths:
- **Before starting**, it refuses a download unless `min_free_after` (default 2 GB) would stay free once the download completes. Bytes already on disk count toward the download. For Ollama it checks the store at `OLLAMA_MODELS` (default `~/.ollama/models`), and only when the server is local.
- **While running**, it re-checks free space every 64 MB. Below `abort_floor` (default 0.5 GB), or on a failed write, it aborts the download.
- **Partial files.** After a space failure it deletes the model's `.part` files, or the Ollama `*-partial*` blobs created during that pull, so a failed attempt never leaves the disk fuller than before. Network failures still keep the `.part` file so the download can resume.
- **Testing it.** `llm_smoke.gd --pull/--download ... --min-free-gb=N` sets the margin. With a huge margin, both paths refuse immediately and report free space and the path they checked.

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
- Resolved (#24, sim lane): multi-unit commands used to be rejected whole when one listed unit had died during the think delay (error `dead`). That was the most common LLM rejection, because an LLM's unit lists are 50–200 ticks old when applied. Now dead or unknown ids are skipped and listed in the result's `"skipped"` (docs/spec.md §5).
- Observation compaction for prompts happens in this lane (`AiPrompt.compact_obs`). The exact user prompt is recorded in `prompt_meta.user_prompt`.
- `note` is returned as the first command and `wait` as the last. Both count toward the 12-command cap, matching the runner.
