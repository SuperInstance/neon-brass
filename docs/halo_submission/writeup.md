# Neon Brass: teaching Gemma 4 E2B to play a real-time strategy game through tool calls, with Halo

*White Circle Halo Competition, track ft-gemma. Team: @akshay-rakheja (lead) and [@raydeck](https://huggingface.co/raydeck).*

## TL;DR

Neon Brass is a deterministic 1v1 real-time strategy game built in Godot. A language model plays it through native tool calls. Each turn the model reads the game state and answers with a one-line PLAN and up to 12 tool calls: build, train, gather, attack_move, research and so on. The game does not wait while the model thinks.

We post-trained **google/gemma-4-E2B-it** with Halo in five stages:

1. SFT on scripted-league wins.
2. DAgger by takeover.
3. Imitation of the scripted hard bot.
4. A second DAgger round.
5. GRPO with game-rollout rewards, as a challenger checkpoint.

The model we submit is **SFT v2g c610**, picked by a rule fixed before any result.

- **Games.** These run at real latency on an L4 GPU against the scripted bots.
  - On the 30 held-out dev games that decided the pick, it won **5**. The previous best model (v2f c360) won 2.
  - On the 30 held-out eval-seed games played after the pick: c610 won 2 of 10 against easy, 0 of 10 against normal and 0 of 10 against hard, while v2f c360 won 3 against easy and none against the others. c610's mean return was higher against easy and normal and lower against hard.
  - Across all 60 games, c610 won 7 and v2f c360 won 5. With 10 games per cell, the two are close.
  - The base model has not won a game in any of our runs.
  - Three of our checkpoints beat the scripted **normal** bot once each on the dev seeds. They are the first wins against normal in this project.
- **The judged decision eval** measures agreement with the scripted reference player on 300 held-out game states, with 3 seeds. The base model scores **0.080**; ours scores **0.291**, both measured on one H100. The paired difference over items is +0.211 (95% CI +0.174 to +0.248).

We think whether the model wins is the honest headline for a model that commands an army. The decision eval is what the judges can rerun without a game engine.

## 1. The task

**The game.** Two factions, Hackers and Suits, fight on seeded maps. Ruleset v2 adds labs, research, doctrines, expansions, masts and sensors, for 14 tools. The game is deterministic: a seed fixes the map and the bots, and a saved state restores bit for bit on Mac and Linux. That property is what makes DAgger takeovers and GRPO rollouts possible.

**The interface.** The system prompt holds the rules only: no strategy hints and no advisor. It is the same in training, in the eval and in games.

- Each turn's user message is the observable state. With the tool schemas it comes to about 6.4k tokens.
- The model answers with a PLAN line and native Gemma 4 tool calls.
- Commands the game rejects (can't afford, bad placement, dead unit) are reported back to the model.

**Latency is part of the game.** In fast mode, each decision's latency is charged as game ticks. That means a slow model loses tempo against bots that act every tick.

- Our headline games run the q4_0 GGUF in llama.cpp on an **L4 GPU at real latency**. That is about 1 s per decision, or 230-570 decisions a game.
- We also report an H100 (about 0.46 s per decision).
- We also report a "Mac latency" setting that charges a laptop's ~4-5 s per decision. At that speed the model gets only ~70-110 decisions a game, so it measures slowness more than play.

## 2. The judged eval

```bash
python3 competition/neon_brass/halo_task/eval.py --model google/gemma-4-E2B-it \
  --items hf://akshayrakheja/neon-brass-decision-eval:eval_v2.jsonl --seeds 0 1 2
```

- **Items.** 300 decision states from 93 scripted games on eval seeds 900200-900223. Every item has a distinct prompt.
- **Reference.** Each item's reference is what the scripted hard or normal player did: its accepted commands. No language model generated any of the items.
- **Score: agreement.** Agreement is the F1 between the reply's set of intents and the reference's, after invalid calls are removed. An intent is something like `train:infantry`, `build:barracks` or `army:engage:home`.
- **Validity.** Calls are checked against the tool schema and against the item's state, including the real set of legal build tiles.

**No overlap with training.** We checked every split in the submitted model's lineage (v2d, v2e, v2f and v2g, train and val) against all four item pools: eval pool, eval_v2, dev pool and dev_v2. We also checked the GRPO prompts. The check matches exact user messages, and messages with every digit run replaced by '#'. **Each split has 0 shared prompts.**

Scripted games on seeds that share a map replay identically for long stretches. So every build since v2f also removes near matches before mixing. Training never uses eval seeds 900000-909999 or dev seeds 950000-959999.

## 3. Method

All training ran with Halo, using the public 1.3.0 image: `halo launch sft` for the SFT stages, and Halo's online GRPO with vLLM. Every stage is a LoRA (r 32, alpha 64, all attention and MLP projections) on the merged weights of the stage before.

| Stage | Start | Data | Rows (train / val) | Role |
|---|---|---|---|---|
| SFT v2d | base | Winning turns of 486 scripted league variants (12 archetypes), from a 20,000-game league | 54,931 / 1,411 | The rules and tools, and a broad prior over strategies |
| SFT v2e | v2d | **DAgger round 1.** v2d played 60 games. At its own states, scripted teachers played on. | 23,000 / 640 | Recovering from the states the model actually reaches |
| SFT v2f | v2e c540 | **Hard-bot imitation.** The scripted hard player's turns from 200 games. | 23,490 / 586 | The strongest scripted policy |
| **SFT v2g** | v2f c360 | **DAgger round 2.** v2f c360 played 72 games against easy, normal and hard. Teachers took over every 200 ticks, giving 7,746 branches. | 19,500 / 598 (13,000 + 6,500 replay) | Fixing v2f's own failures |
| GRPO v2b | v2f c360 | 2,449 decision states; 50 steps × 128 episodes | – | A challenger checkpoint |

**DAgger by takeover.** Behaviour cloning trains on the states a good player reaches. Our model reaches different ones: it hoards brass, sits at the population cap, and loses its HQ at around tick 7-10k. A takeover fixes the mismatch:

1. The student plays a full game.
2. At fixed intervals the game is restored to the student's exact state.
3. Several scripted teachers play on from there.
4. Each teacher turn becomes a row: the prompt the student would see, and the teacher's accepted commands.

The labels are filtered:

- An identity check confirms each restore matches the student's state.
- A wait-only turn is kept only when it is justified: production is busy, or brass is short.
- Rally calls are stripped.
- A passive label is dropped when another teacher spends on the same prompt.

After round 2, turns stuck at the population cap against easy fell from 168/1,019 to 57/1,182.

**GRPO.** One episode is one decision. Halo's online GRPO samples 8 replies per prompt with vLLM on Modal H100:2. Headless Godot restores the match, applies the reply after its own latency, plays 600 ticks, and scores the position against the teacher's move. The reward is

`0.2 × format_valid + 0.5 × agreement + 0.3 × sigmoid((D_reply − D_teacher) / 150)`

A probe showed that the game term alone cannot tell the teacher's move from `wait(20)`. The agreement term anchors the reward. Over 50 steps the mean reward moved from 0.52 to about 0.54.

**Picking the checkpoint.** The rule was fixed before any result, and every revision was made before the results it could affect.

- **Gate 1 (dev items).** 300 dev decision items, 3 seeds. Parse and valid rates may be at most 0.01 below the incumbent's, and agreement at most 0.02 below.
- **Gate 2 (dev games).** 30 games on dev seeds that are never trained on: against easy, normal and hard, both faction orders, at real latency. Wins and mean return must be at least the incumbent's.
- **Order.** The most wins wins, then the higher mean return.

The eval items were never used to choose anything.

## 4. Results

### The pick (dev seeds 950010-950014, 30 games, L4 real latency)

| Candidate | Dev agreement | Wins / 30 (easy, normal, hard) | Mean return |
|---|---|---|---|
| SFT v2f c360 (incumbent) | 0.284 | 2 (1, 1, 0) | 1.89 |
| SFT v2g c300 | 0.249 (fails gate 1) | – | – |
| **SFT v2g c610** | 0.269 | **5 (4, 1, 0)** | **2.82** |
| GRPO v2b s50 | 0.285 | 4 (3, 1, 0) | 2.52 |

DAgger round 2 lowers agreement with the scripted reference. Its teachers are league variants, not the reference player. In exchange, it wins more games.

### Judged decision eval (eval_v2, 300 items, 3 seeds)

| Model | Agreement | Valid call rate | Parse rate | Hardware |
|---|---|---|---|---|
| base gemma-4-E2B-it | 0.080 | 0.68 | 0.74 | H100 |
| **SFT v2g c610** | **0.291** | 0.99 | 1.00 | H100 |

Per seed (0, 1, 2): base 0.066, 0.087, 0.087; c610 0.273, 0.298, 0.301. A paired bootstrap over items (10,000 resamples) puts c610 − base at +0.211, 95% CI +0.174 to +0.248. c610 scores higher on 138 items, lower on 35, and the same on 127.

Earlier stages, measured on L40S. The same model scores differently on different GPUs (base: 0.064 on L40S, 0.080 on H100), so compare within a GPU type:

| Model | Agreement |
|---|---|
| base | 0.064 |
| v2d | 0.259 |
| v2e c540 | 0.253 |
| v2f c360 | 0.306 |

### Games on the held-out eval seeds (900000-900004, both orders, 10 games per cell: wins, mean return)

| Model | Easy | Normal | Hard |
|---|---|---|---|
| base (L4) | 0, −1.77 | 0, −1.96 | 0, −2.06 |
| SFT v2d (L4) | 0, 1.45 | 0, 1.83 | 0, 1.21 |
| SFT v2e c540 (L4) | 2, 2.96 | 0, 1.63 | 0, 0.99 |
| SFT v2f c360 (L4) | 3, 3.63 | 0, 1.88 | 0, 1.16 |
| **SFT v2g c610 (L4)** | **2, 4.02** | **0, 1.91** | **0, 1.06** |

What the stages show:

- **The base model can't play.** About two thirds of its calls are rejected, and it loses every game.
- **The first SFT makes it competent.** Returns are positive against every bot, and rejections fall to 20-30%.
- **DAgger and hard-bot imitation bring the wins.**
- **DAgger round 2 is close to v2f c360 on these seeds.** c610 has one fewer win against easy, a higher return against easy and normal, and a lower return against hard. Its edge came on the dev seeds (5 wins against 2).
- **Scripted hard is still unbeaten.**

## 5. How to reproduce

- **The eval.** Run the command in §2 on `google/gemma-4-E2B-it` and on `akshayrakheja/neon-brass-gemma4-e2b-sft-v2g-c610-merged`. Each takes about 10 minutes on one H100, including the model download. Loaded from the Hub repo, c610 scores the same 0.2906 as the copy on our training volume, seed for seed.
- **A token-less check.** After the model, the data and the code were public, both commands ran once more. They ran from a clean export of the submission branch, with no Hugging Face token, on one H100 each in Halo 1.3.0's image. They scored 0.0800 and 0.2906 again, seed for seed. The record is in `harness/batches/final_pick_record/repro_check/`, which the submission branch holds under `competition/neon_brass/v2/`.
- **The data.** The dataset `akshayrakheja/neon-brass-sft-v1` has the folders `v2d/`, `v2e/`, `v2f/` and `v2g/`, each with a `SHA256SUMS`, a `stats.json` and a `halo_data.yaml`. It also has `grpo_v2/`, with a `SHA256SUMS`, its manifest and its dedupe report. Its other folders are ruleset v1 data for earlier models.
  - The game and the code that built every split are in `competition/neon_brass/v2/` of the submission branch. That is the game repo at the submitted commit, without art and audio.
  - A headless game from it matched the full repository's game bit for bit: seed 970000, 3,000 ticks, the same final state hash.
- **Training.** The Halo configs are in `competition/neon_brass/`. Each config's header has the exact launch line and the data's sha256.

  | Stage | Config | Hardware |
  |---|---|---|
  | v2d | `hf_jobs/sft-v2d-e2b.yaml` | 8× RTX PRO 6000, HF Jobs |
  | v2e | `modal/sft-v2e-modal-e2b.yaml` | 8× H100, Modal |
  | v2f | `modal/sft-v2f-modal-e2b.yaml` | 8× H100, Modal |
  | v2g | `modal/sft-v2g-modal-e2b.yaml` | 8× H100, Modal |
  | GRPO | `modal/grpo-v2b-modal-e2b.yaml` | H100:2, Modal |

  Between stages, `modal/nb_merge_gguf_modal.py` merges each LoRA and writes the GGUFs.

## 6. Platforms used

- **Modal.** About $203 of credits in all, metered through Dec 13: SFT about $83, games about $74, GRPO about $31, decision evals about $11, and about $2 of CPU jobs (merges, GGUF builds, takeovers, uploads).
  - SFT v2e, v2f and v2g on 8× H100: about 35-45 minutes each, ~$22-28 per run.
  - GRPO v2b on H100:2 for 50 steps.
  - Merges and GGUF builds on CPU.
  - Every game in this writeup's results: llama.cpp on L4 or H100 with headless Godot. That includes the pick's dev games and the eval-seed matrices.
  - DAgger round 2: the student games on L4, and the takeovers on one 64-core CPU container (7,746 branches in 7 minutes).
  - Decision evals on L40S and H100.
  - Volume-to-Hub uploads.
  - The token-less reproduce check (§5) ran after that tally: two H100 runs, about $1.5 more.
  - **Why Modal.**
    - 8× H100 on demand with per-second billing, so an SFT stage cost about $22-28.
    - Halo's own Docker image loads straight from its registry.
    - One volume keeps the datasets and checkpoints next to the GPUs.
    - The game runner fans out to many L4 and CPU containers at once. That made 30-game picks at real latency and 7,746 takeovers in 7 minutes practical in the final days.
- **Hugging Face.**
  - HF Jobs ran SFT v1/v2/v3 (ruleset v1) and SFT v2d (8× RTX PRO 6000, $58.67).
  - CPU jobs ran the scripted league.
  - The Hub hosts the eval, the datasets and the checkpoints.
- **A Mac (M-series, llama.cpp with Metal).** Before the Modal game runner existed, it ran DAgger round 1 (the student games and the takeovers), the scripted hard-bot games behind SFT v2f, and the first eval games of the base model and SFT v2d.
- **OpenRouter.** Claude Sonnet 5.5 relabeled DAgger positions for the ruleset v1 splits ($18.84). The submitted model's ruleset v2 data was not generated by any language model. Its teachers are the game's scripted players.
- **Claude Code** was the coding agent.
  - Opus 5.5 ran the main sessions. Fable 5.2 subagents reviewed data and code, and Haiku 5.5 subagents ran small searches.
  - The sessions behind this entry are at [neon-brass-halo-trajectories](https://huggingface.co/datasets/akshayrakheja/neon-brass-halo-trajectories), with secrets and email addresses removed.

## 7. Third-party materials

- google/gemma-4-E2B-it (Gemma terms)
- Halo (Apache-2.0)
- Godot 4.7.2 (MIT)
- llama.cpp (MIT)
- vLLM (Apache-2.0)

The game's art and audio credits are in the game repo's ASSETS.md. They are not part of the submitted snapshot.

## 8. Limitations

- **Scripted hard is unbeaten.** Against normal the model wins only occasionally.
- **The judged metric measures imitation.** Agreement with a scripted player is not strength. Our pick deliberately traded 0.015 of dev agreement for more wins.
- **Hardware matters.** Results depend on latency: the same model wins less at laptop speed.
- **Ten games per cell is small.** Rerunning the same checkpoint moved mean return by about 0.05. The dev games that made the pick favour c610 over v2f c360 (5 wins against 2), while the eval-seed games played after it slightly favour v2f (3 wins against 2).
- **GRPO barely moved.** Its game reward, a 600-tick rollout scored against the teacher, is a weak signal. GRPO ran 50 steps on our credit budget.
- **Some training data assumes Mac latency.** The DAgger student games and the GRPO reward used Mac-latency timing.
