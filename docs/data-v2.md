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
  One focus game in seven is against normal or hard, in turn, which anchors the ratings.
- **Recording:** both seats record whenever both are variants. That's about 74 recorded seat-games per variant.
- **Speed:** about 41 games/min at `--parallel 8`, so 20k games take ~8 h.
  - The run goes in two halves of 10k. The first half is audited before the second starts.
  - Traces are gzipped as games finish; 20k games are ~9 GB.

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
- **Tool calls:** the commands the sim accepted, 1–12 per row.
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

## Open for Akshay

- Games: 20k (~8 h) or 10k (~4 h) before the first training run.
- Rows: cap 150 per variant (~60k rows), and keep opponents rated at least 1000?
- PLAN line style: judge from the pilot rows.
