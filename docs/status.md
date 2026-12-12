# Status: what works, what is unfinished

A snapshot from 2026-12-12 at commit `fd2d724`, written after building and running the
project on an M3 Max Mac. The live backlog is the
[GitHub issues](https://github.com/statechangelabs/neon-brass/issues); this page is the
map, and goes stale.

## Works, and was run that day

- Import, headless bot-vs-bot match with trace and replay, replay hash verification.
- All five headless test suites ([setup.md](setup.md) "Tests").
- Rendered spectate under ruleset v1 and v2: 3D city, units, combat effects, HUD, minimap,
  thinking panels.
- A local model as a player through Ollama (`qwen3.5:4b` and `qwen3.5:0.8b`), both headless
  single decisions and a rendered match with its plan streaming into the thinking panel.
- Match setup screen with the model picker, which found the installed Ollama models.
- macOS app export, and a model-vs-bot match inside the exported app.

## Present in the repo, not run that day

Taken from the lane docs; each names its own proof command.

- Human play end to end (`--play`), hotseat, the UI self-test.
- Replay playback and MP4 export (`scripts/make_video.sh`, [video.md](video.md)).
- Batches, leagues, Halo export, DAgger and GRPO tooling, cloud runs
  ([harness.md](harness.md), [data-v2.md](data-v2.md), [grpo_env.md](grpo_env.md)).
- llama-server and GGUF download, remote API players.

## Unfinished or known wrong

| What | Where |
|---|---|
| The code is not on `main`. PR #32 (`akshay-rakheja/lead` → `main`) is open, and four later branches stack on `lead`. | #23, #32 |
| The fine-tuned "Neon Brass Commander" models in the picker are placeholders (`TODO-neon-brass/...` repos). Training and publishing the checkpoint is open. | #45, [ai.md](ai.md) "Models" |
| Halo competition submission (cutoff 2026-12-13 23:59 PT): dataset, training, offline eval, writeup, final package all open. | #39–#48, [submission-plan.md](submission-plan.md) |
| Ruleset v2 is still being tuned against a depth scorecard; doctrine presets are reported as worth ≤ 0. | #50, [depth.md](depth.md) |
| Player orders (your strategy and live coaching for a model seat): built; adherence not measured, replays do not show orders, the fine-tuned model has never seen an ORDERS block. | #51, [orders.md](orders.md) "Not done yet" |
| Look-dev pass in progress. | #49 |
| No in-game how-to-play screen beyond F1. | #31 |
| Thinking panel and match setup use hard-coded small font sizes. | #37 |
| Movie Maker always captures at 1600x900 and scales. | #21 |
| MLX backend and the remote API clients were only tested against a mock server; the Anthropic client does not stream its thinking. | [ai.md](ai.md) "Stubbed or untested" |
| Sim: units do not block each other's paths; in v1 only the HQ accepts brass; fog updates every 0.5 s. v2: sensor positions leak through placement errors. | [sim.md](sim.md) "Known limitations" |
| No web build. | PR #32 "Open work" |
| `README.md` said the repo is public; it is private. It is written to go public for the Halo submission, so the no-secrets rule stands. | |
| Where the exported app writes traces when launched from Finder is unchecked. | [setup.md](setup.md) |

## Found while setting up

- A fresh checkout of `main` has nothing to run, and nothing in it said where the code is.
  `README.md` and `AGENTS.md` now say so.
- The README's quick start named `qwen3:1.7b` as the model to use; it is the catalog
  default but has to be pulled first. Any installed Ollama tag works.
- The sim self-test has one wall-clock check (`headless sim >= 2000 ticks/s`,
  `game/sim/selftest.gd`). It failed once in five runs that day, while a rendered match and
  Ollama were busy on the same machine (the passing runs under that load measured 2,359 and
  2,615 ticks/s; an idle machine 3,214). The failing line was not captured, so the cause is
  inferred. If the sim self-test fails with 1 of 137, re-run it on a quiet machine before
  looking for a bug.
- No build breakage: the project imported and ran unmodified on Godot 4.7.2.
