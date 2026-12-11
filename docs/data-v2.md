# Ruleset v2 SFT data: plan (Halo entry, draft 2026-12-11)

Status: **draft for Akshay's approval.** Nothing in §3 runs until the v2 rules are frozen and he signs off on this
plan and on the pilot rows.

The Halo entry trains and is judged on ruleset v2 (decision of 2026-12-11). v1 rows (SFT v1–v3) don't carry over:
- the rules prompt differs;
- stats and costs differ;
- the state lists labs, research, doctrines, bases, masts and sensors;
- the tool list has 14 tools (`research` is new).

So the first training run is SFT from base `gemma-4-E2B-it` on fresh v2 games.

## 1. Freeze

- The rules, maps and both bots are frozen at the commit that closes the balance round (#50).
- Games run from that commit in the worktree, with a clean tree. Every trace's `match_start` and every row's
  `metadata.git_sha` carries the commit.
- Any later change under `game/data/v2`, `game/sim` or `game/ai` makes a new data version. Rows from two versions are
  never mixed.

## 2. Who plays

- **500 recording variants:** `variant_league.py gen --ruleset v2 --diverse`.
  - Picked by farthest-point spread over the 12 v2 archetypes: rush, timing, boom, turtle, the four doctrine archetypes,
    masts, harass, adaptive and wild. That gives 41–42 per archetype.
  - Every variant records the rules-only prompt the student gets.
  - Each plays at a decision interval of 60–150 ticks, weighted toward Gemma's ~100.
  - The doctrine archetypes keep their faction: Swarm and Overclock play Hackers, Fortress and Drone Wing play Suits.
- **Anchors:** scripted easy, normal and hard, so ratings sit on the usual scale (normal = 1000).

## 3. Schedule

`gen --balanced`, 20,000 games, training seeds from 60,000. The reserved eval block 900000–909999 is skipped by the
seed stream and checked again by the exporter and the validator.

- **Focus games:** each variant is the focus seat of 40 games.
- **Sides:** its focus games are split 20 Hackers / 20 Suits. Pinned archetypes play their own side.
  - A pinned opponent fixes both sides, so the schedule picks opponents that let the variant play the side it has played
    less.
- **Maps:** the three maps rotate, 13–14 games each.
- **Opponents:** they go archetype by archetype in a shuffled cycle, so no archetype repeats before all 12 have come up.
  Five of each variant's 40 focus games (12.5%) are against normal or hard, in turn, which anchors the ratings.
- **Recording:** both seats record whenever both are variants. That's about 74 recorded seat-games per variant.
- **Speed:** about 41 games/min on this Mac at `--parallel 8` (~8 h alone). With the cloud runner
  (`harness/cloud/hf_batch.py`: Mac plus 8 HF cpu-xl jobs, determinism-gated by canary games played on both) it takes
  ~1¼ h for ~$8–10.
  - The run goes in two halves of 10k. The first half is audited before the second starts.
  - Traces are gzipped as games finish; 20k games are ~9 GB locally, ~6 GB uploaded.

Command (generated and audited 2026-12-11; regenerate at the frozen commit, which gives the same file because `gen`
is unchanged):
`python3 harness/variant_league.py gen --ruleset v2 --diverse --balanced --variants 500 --games 20000 --anchor-frac 0.15
--seed 61 --seed-start 60000 --batch-id league_v2d --out harness/batches/league_v2d.json`
The file is 66 MB, too big to commit, so it is regenerated where it runs. Regenerated at 9036e9e it is
byte-identical to the audited one: sha256 `24d4192aea53e60f87e4c3c78ad3e5d286ef61f99050348602b90affb2e31a79`.
The run checks that hash before any game starts.

Audit of that file: 20,000 games; 500 recording variants plus the 3 anchors; 41–42 variants per archetype; decision
intervals 60/80/100/120/150 ticks for 84/84/168/84/80 variants; 40 focus games per variant, 13/13/14 per map; pinned
variants 40 on their own side; 329 of 333 unpinned variants 20/20 and 4 at 21/19 (pinned opponents force a side), 6,662
Hackers vs 6,658 Suits overall; 2–3 games against each opponent archetype; seeds 60000–79999, unique, none in the eval
block; focus seat 0 in exactly half; both seats record in 17,500 games.

The batch file is audited before any game runs: focus games per variant, side and map split per variant, opponent
archetypes, anchor share, seeds. `harness/tests/test_league_v2.py::test_balanced` pins these properties.

## 4. From games to rows

1. **Check traces:** `validate_traces` on every trace. Replay-verify a random sample of 40 games (determinism).
2. **Rate:** `variant_league.py rate` (Bradley–Terry over all games).
3. **Harvest:** `variant_league.py harvest --keep-wait-only` runs `halo_export --winner-only --controller-type scripted
   --plan-placement split --thinking-style none --ruleset v2` and the select filters. It keeps:
   - only recorded seats, only in games that seat won;
   - only games where the opponent is rated at least 1000;
   - rejected commands dropped from the target;
   - `wait()` stripped from mixed turns;
   - a wait-only turn kept as one `wait(20)`, because SFT v3 never learned to hold when broke (v3b);
   - no target naming an id that the state cut from its lists ("...", "(+N more)"): the teacher sees the whole game,
     the student only the state, and the rules say to use only listed ids. The 24-game pilot dropped 4 of 3,692
     harvested rows (4 attacks on an enemy past a cut list, 1 gather on an unlisted node);
   - no exact duplicates.
4. **Select:** `select --cap-per-variant C --balance-factions`.
   - Proposed C = 150, giving a target of ~60k train rows (SFT v3 had 44k).
   - Rows are ~3.5k tokens; the longest seen is 14.6k chars, inside `max_length` 6144.
5. **Split:** validation is held out by whole game (~2.5%), so no game has rows on both sides.

What a row says:
- **PLAN line:** the bot's intent in plain words. It states only what the player can see (v3b): no private wave size or
  knob values.
  - Military parts are ordered defence, then the main army's order, then squads, then gathering; at most three. The PLAN
    line must not leave out the main army's order.
  - An empty army is never "gathered".
  - Reasons of commands cut by the 12-command cap are left out.
  - Every reason that comes with an order says something. The 2026-12-11 pilot audit (every reason from 24 games
    through `plan_text`) found three silent ones: focus fire, escorts and a worker resuming a site. 45 of 208 rows
    with an attack order had a PLAN line without it, some saying "Nothing needs new orders". Fixed in 7aa07ea
    (text only: the 24 games replay with the same commands, results and final hashes).
- **Tool calls:** the commands the sim accepted, 1–12 per row.
- **Build tiles:** the bot often builds on tiles that the state doesn't list. In 539 builds from 40 league games,
  394 (73%) were unlisted: all sensors, 87% of turrets and about 60% of home buildings. The sim accepts them, because
  v2 placement only needs the footprint in the map, explored, and clear of terrain, buildings and brass nodes. The v2
  rules used to say "Use only the ... build spots ... it lists", which these rows would contradict. Decided
  2026-12-11: the v2 rules now state the real placement rule, and the turn line says "Use only the ids and brass nodes
  it lists; build where the placement rule allows". The bot and the sim are unchanged, so balance is unaffected. The
  v2 system prompt is 9,683 chars (~2,420 tokens at chars/4) at the frozen commit. The judged scorer checks the same rule instead of
  treating every unlisted tile as bad.
- **Metadata:** match id, seed, map, ruleset, git sha, variant, archetype, faction, opponent and its rating, tick,
  decision interval, won.

## 5. Checks before training (all must pass; numbers go in the dataset card)

- `validate_sft.py --ruleset v2 --rules --allow-wait-only` on train and val. It requires:
  - one system prompt, byte-identical to the game's;
  - the side line and the PLAN request;
  - the v2 tool list (14 tools);
  - every call fitting its schema;
  - no eval seed;
  - no advisor, cheat sheet or cost line.
- Template parity (`template_parity.py`): the HF chat template render equals llama-server's render of the GGUF, on v2
  rows.
- Distribution report: rows by archetype, faction, map, game phase, tool and wait-only share, with any skew named.
- 30 random rows printed for Akshay to read before launch.

## 6. Train and evaluate

- **Training:** SFT from base on HF Jobs with the SFT v3 recipe:
  - 1 epoch;
  - lr 5e-5, cosine schedule;
  - 32 rows per step;
  - `max_length` 6144.

  A cost estimate comes before launch.
- **Eval, in game:** normal and hard, seeds 900000–900004, both orders, 10 games each (the standing baseline), now on v2.
- **Eval, judged:** the Halo decision items are rebuilt from v2 games on the eval seeds. This needs the Halo folder's
  v2 port: tool schema, items, scorer, exporter, game copy.

## Dependencies and gates

Nothing starts before its inputs are done. Work that runs early is preparation only (code, tests, plans) and is
redone or re-checked on the frozen commit.

| Step | Waits for | Runs early as preparation (redone after the freeze) |
|---|---|---|
| **Freeze v2** | Balance round decided; full validation and every gate passing on the exact final tree; player-orders merged only if benchmark-mode prompts are proven byte-identical (else merged after the data run) | — |
| Pilot (~20 games → rows → validator) | Freeze | Pipeline smoke on old v2 traces (done: 535 rows valid) |
| Production games (local + cloud) | Freeze; Akshay approves this plan and the pilot rows; cloud determinism re-checked on the frozen sha (cloud games are used only if identical to local) | Cloud runner built and smoke-tested on pre-freeze code |
| Dataset build and checks | All production games collected (ledger complete, every pairing once) | — |
| SFT launch | Dataset checks pass; Akshay reads the sample rows; cost estimate given | Training config |
| v2 eval items (judged eval) | Freeze; halo_task v2 port merged; built from frozen-commit games on eval seeds into a new versioned path | Port code and tests (no hardcoded rule values) |
| GRPO run | SFT checkpoint evaluated; pool rebuilt from frozen-commit traces | Env port and small noise study on pre-freeze rules (indicative only) |
| Sonnet scoreboard (~50 games) | Freeze; a trained checkpoint to rank | Plan and cost estimate |
| Submission and publishing | Final checkpoint chosen; Akshay's word to publish | Compliance checklist, writeup outline, partner-track research |

The final validation and the gates run on a copy of the repo at the exact final commit (`git archive`), not on the
balance-round scratch copies. Those were built from d04d009 plus data edits and lack the later bot-code changes.

Follow-ups found by the player-orders merge check (`harness/prompt_identity.py`, branch akshay-rakheja/orders-merge):
- **Orders games in an export.** `halo_export` must skip or tag decisions whose orders mode isn't benchmark before any
  strategy or coached games share an exported directory. Row metadata doesn't record the mode today.
- **Command limit for LLM seats.** Every LLM seat in evals and on the scoreboard must use `max_commands` 12, as the
  teachers do. The default of 6 renders a different system prompt from the one the model was trained on.
- **Re-check after the balance commit.** Rerun `prompt_identity.py` comparing the new head with the re-merged tree.

## Open for Akshay

- Games: 20k (~8 h) or 10k (~4 h) before the first training run.
- Rows: cap 150 per variant (~60k rows), and keep opponents rated at least 1000?
- PLAN line style: judge from the pilot rows.
