# Decision-eval items, ruleset v2: build record (2026-12-12, #50)

The held-out items for the ruleset v2 decision eval (`harness/halo_task`, docs/halo.md), built as docs/halo.md and
docs/submission-plan.md (R1, R3, R8) describe. The items and the pool are not in git (traces/ is ignored); this folder
holds what is needed to check them: hashes, counts and the dedupe audits (no prompt text).

## How they were built

All game-side steps ran from the frozen commit e1848e0 (`git archive` of game/ and harness/, so the manifests say
`git_sha: unknown`). `harness/halo_task` is unchanged between e1848e0 and this commit apart from `dedupe.py --near`.

1. `run_batch.py harness/batches/eval_items_v2.json`: 96 scripted games (hard vs normal and hard vs hard, both faction
   orders, eval seeds 900200-900223, map by seed % 3), 96 OK, 0 failed. Every seat records the v2 rules-only prompt
   (as in the v1 items batch), so 25% of the references are the scripted normal player (hard_vs_normal, seat 1).
   The traces were then gzipped in place; `traces_SHA256` holds the sha256 of each uncompressed trace (the gzip round
   trip was checked: 96/96 equal).
2. `placements.py` in 4 shards of 24 games: 122,208 decisions, all 1,234 replay hash checkpoints passed, every game
   had checkpoints, and every restored state matched the trace (`placements_stats.json`).
3. `items.py build --placements ... --min-tick 600`: pool 116,640 items from 96 games (5,568 decisions before tick 600
   left out). `report.json` has the tick bands.
4. `dedupe.py pool --near` against every file the v2 models trained on: sft_v2d_cmed train (54,931) and val (1,411),
   sft_v2e train (23,000) and val (640). 2,536 items dropped, all near matches (the same prompt after every digit run
   becomes `#`: same structure, different tick, brass or counts), 0 exact; 2,464 of them at ticks 600-1199, 72 at
   1200-2999, none from 3000. Clean pool 114,104 items (`dedupe_audit.json`).
5. `items.py generate --pool pool_clean.jsonl --n 300 --seed 0` -> `eval_v2.jsonl`.
6. `dedupe.py train --near`: 0 of the 79,982 training rows has a prompt in the clean pool (`train_hits.json`).

## Checks on eval_v2.jsonl (300 items)

- 300 distinct ids from 92 games; seeds 900200-900223 only; first tick 672; every item has its placement set; all v2.
- Overlap with training, checked a second time outside dedupe.py on the user messages of sft_v2e, sft_v2d_cmed and
  sft_v2d_c1000 (train and val): 0 exact, 0 near. Training rows use seeds 60002-940014: none in 900000-909999
  (eval) or 950000+ (dev).
- The system prompt (1 distinct) and the 14-tool schema (`halo_task/tools_v2.json`) are byte-identical to those
  in every row of sft_v2e and sft_v2d_cmed.
- Balance: suits 158 / hackers 142; long_haul 108, district_two 106, canal_cross 86; early 93, mid 105, late 102;
  seat 0 148 / seat 1 152; reference from scripted hard 225, normal 75; wait-only references 35 (cap 45).
- Reference length: at most 5 commands (p50 2). In-game replies of v2e c540 are 161 tokens at p99 and 232 at most,
  so `--max-new-tokens 384` does not cut real replies (R8).
- Pool strata (phase x main intent): 26; the smallest is late/workers with 10 items. A fresh draw
  (`generate --exclude eval_v2.jsonl --seed 7`) gives 300 items, none in eval_v2.jsonl.

## Scores (harness/cloud/modal_eval.py, public Halo image, L40S, transformers backend, 3 seeds, temperature 0.7)

| Model | agreement (std over seeds) | valid_call_rate | clean_rate | parse_rate | plan_rate | s/seed |
|---|---|---|---|---|---|---|
| google/gemma-4-E2B-it (base) | 0.0645 (0.004) | 0.647 | 0.247 | 0.754 | 0.950 | ~307 |
| SFT v2d (merged) | 0.2520 (0.018) | 0.984 | 0.972 | 1.000 | 0.958 | ~242 |
| SFT v2e c540 (merged) | 0.2363 (0.016) | 0.981 | 0.967 | 1.000 | 0.981 | ~239 |

Paired over the 300 items (mean of 3 seeds per item, bootstrap 95% CI): v2d - base +0.188 [+0.154, +0.223];
v2e - base +0.172 [+0.141, +0.204]; v2e - v2d -0.016 [-0.044, +0.012] (77 items better, 80 worse, 143 equal).
Base's most common error is `unknown_node` (176 calls on seed 0); the fine-tuned models have 5-14 call errors per
seed (base 222-265). Per-seed error counts are in the result JSON.

For comparison, the same three on the current judged v1 items (hf://akshayrakheja/neon-brass-decision-eval:eval.jsonl,
v1 prompts with the advisor, 13 tools): base 0.147, v2d 0.320, v2e c540 0.276 agreement.

Results: traces/decision_eval/{v2items_3seeds,v1items_3seeds}/ (JSON), replies on the nb-runs Volume
(/evals/<tag>/) and for v2 also in traces/decision_eval/v2items_3seeds/replies/.

## Files

- `SHA256SUMS`: eval_v2.jsonl, fresh_seed7.jsonl, pool_clean.jsonl, pool.jsonl (kept gzipped), build's own pre-dedupe
  sample, the 4 placement files.
- `traces_SHA256`, `placements_stats.json`, `report.json`, `dedupe_audit.json`, `train_hits.json`.
