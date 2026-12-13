# Final-day pick (2026-12-13): SFT v2g c610

## Rule

The rule was fixed before any SFT v2g or GRPO v2 result. It lives in `harness/batches/dev_grpo_v2_ckpt.json` `_doc`: the FINAL-DAY PICK RULE (1399783), the COST RULE (e295d2c), COST RULE 2 (132406b) and the LATENCY RULE (0c691d8). `pick_final.py` implements it.

**Candidates.** The candidates were the incumbent SFT v2f c360, SFT v2g c300 and c610, and GRPO v2b s50. Two cost decisions, both made before any of their results, narrowed the set:

- v2g c150 and c450 were not evaluated, to save credits.
- GRPO stopped at checkpoint-50, so s70 was never trained.

**Gate 1, dev items.** Each candidate is scored on `dev_v2.jsonl` (300 items, 3 seeds). Its parse rate and valid-call rate may be at most 0.01 below the incumbent's, and its agreement at most 0.02 below. A candidate that fails gate 1 plays no games.

**Gate 2, dev games.** 30 games on dev seeds 950010-950014, both faction orders:

- `dev_grpo_v2_ckpt` / `dev_v2g_ckpt`: normal and hard, 20 games.
- `dev_easy_ckpt`: easy, 10 games.

The candidate's wins and LLM-seat mean return must both be at least the incumbent's.

**Ranking.** Candidates that pass both gates are ranked by most wins, then highest mean return. A challenger replaces the incumbent only with more wins, or with equal wins and a mean return at least 0.25 higher.

**Latency rule.** Akshay approved this at 14:38 ET, before any game result of c610 or s50. Pick games are played at real latency on a Modal L4 (`--latency real`). At Mac latency the model makes only about 70-110 decisions a game, against bots that act every tick. The incumbent replayed the same 30 games on an L4 at real latency. All three real-latency candidates ran at lane commit 0c691d8, with the same game and runner code.

## Result (`pick_final_result.txt`, `pick_by_opp.txt`, `dev_games.json`, `dev_items/`)

| Candidate | Agreement | Valid | Parse | Gate 1 | Wins / 30 (easy, normal, hard) | Mean return | Gate 2 |
|---|---|---|---|---|---|---|---|
| v2f c360 (incumbent) | 0.2841 | 0.9844 | 1.0 | | 2 (1, 1, 0) | 1.888 | |
| v2g c300 | 0.2487 | 0.9886 | 1.0 | fail | – | – | – |
| **v2g c610** | 0.2691 | 0.9893 | 1.0 | pass | **5 (4, 1, 0)** | **2.817** | pass |
| GRPO v2b s50 | 0.2854 | 0.9878 | 1.0 | pass | 4 (3, 1, 0) | 2.519 | pass |

**Pick: SFT v2g c610.** It has more wins than the incumbent (5 vs 2) and the most wins of any candidate.

**What the result shows:**

- **Normal.** All three models beat scripted normal once on these seeds. These are the first wins against normal by any of our models.
- **Hard.** No model beat scripted hard.
- **The agreement trade-off.** DAgger round 2 lowered agreement with the scripted reference: c610 is 0.015 below the incumbent, inside the gate. In return it raised wins.
- **GRPO.** GRPO s50 kept the incumbent's agreement and won 4.

**Secondary data, Mac latency.** The same 30 dev games were played at Mac latency. Those numbers did not enter the pick.

| Model | Wins / 30 | Mean return |
|---|---|---|
| v2f c360 | 1 | 0.930 |
| v2g c610 | 2 | 1.241 |

Turns at the population cap against easy fell from 168/1,019 (v2f c360) to 57/1,182 (v2g c610).
