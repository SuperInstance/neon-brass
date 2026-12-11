# Halo submission plan: compliance checklist and the BYOM scoreboard

*Draft, 2026-12-11 ~04:00 ET. Research and planning only: nothing here was run against a paid API, launched, published or pushed. Track ft-gemma, base model `google/gemma-4-E2B-it`. Cutoff **Sun Dec 13, 11:59 PM PT** (Mon Dec 14, 02:59 ET / 07:59 UTC).*

Sources read in full:
- `~/Documents/halo-private` (branch `work` @ `10e6b741`): `README.md`, `AGENTS.md`, `competition/submission.yaml`, `competition/SUBMISSION.md`, `competition/neon_brass/{README.md,DATASET.md}`, `competition/neon_brass/halo_task/{eval.py,items.py,score.py,backend_hf.py,backend_openai.py,gemma4_calls.py}`.
- The upstream `whitecircle/halo` `competition` tip `f46dfdbb` (Dec 9). It was read through the GitHub API; nothing was fetched into the clone.
- This worktree: `docs/{data-v2,depth,spec-v2,harness,ai,halo,grpo_env}.md`, `harness/variant_league.py`, `harness/cost_report.py`.
- `docs/orders.md` on `akshay-rakheja/multi-agent-gameplay-design` (toadfish worktree, `fcb44a8`).
- Traces in the sabrefish worktree.
- The private HF repos, read only.
- The Competition Terms and the competition page (whitecircle.com).

"UNSURE" marks anything I could not confirm.

---

## 0. Findings that change the plan

1. **The judged eval doesn't exist on v2 yet, and today's version contradicts the rules-only principle.**
   - The published items (`akshayrakheja/neon-brass-decision-eval`) are v1, with 13 tools.
   - All 300 items carry the ADVISOR block. I checked `traces/halo_eval/eval.jsonl` in sabrefish: 300 of 300 have it, and `prompt_opts.advisor: true`.
   - `eval_command` has no `--no-advisor` (`submission.yaml:112`).
   - A v2-trained model scored on these items would be judged on rules, tools and prompts it never saw.
   - So the v2 port of `halo_task` (items, scorer, `tools.json`) is on the critical path.
2. **The same opening prompts appear in eval-seed and training games.**
   - The sim's only randomness is damage jitter (`docs/grpo_env.md:103`). So a seat's first prompt depends only on map, faction and seat.
   - In 900 `league_v2r_g1` games, every tick-0 prompt was byte-identical across games for a given (map, faction, seat). That leaves 12 distinct openings.
   - Across all ticks, 4,777 of 185,202 distinct user prompts appear in more than one game. By tick:

     | ticks | distinct prompts shared by more than one game |
     |---|---|
     | below 600 | 1,557 of 2,308 (67%) |
     | 600–1,199 | 1,443 of 5,634 (26%) |
     | 1,200–2,999 | 1,024 of 23,458 (4%) |
     | 3,000 and later | 753 of 153,802 (0.5%) |

   - The eval puts a third of its items in the "early" phase (`items.py:21`, below 3,000 ticks). Without a dedupe pass, the judges' duplicate check (AGENTS.md:138) will find exact prompt matches.
3. **The latency edge does not exist yet.** Averages over each batch's games:

   | Player | Setup | Mean latency per decision | Ticks charged |
   |---|---|---|---|
   | Local E2B (SFT v1–v3) | q4_0 GGUF, two llama-servers on the Mac | 2.9–3.7 s | 59–75 |
   | Base E2B / SFT v2 rules probe | same | 4.2 s | 85 |
   | Sonnet 5.5 | OpenRouter | 1.4–2.3 s | 28–46 |

   - Sources: `eval_ingame_sftv1/v2`, `eval_rules_sftv3`, `rules_probe_local`, `rules_probe_sonnet(_v2)`, `sonnet_main_hackers`, `openrouter_vs_deepseek`.
   - On a latency-charged board, E2B as served today pays about twice Sonnet's think time.
   - "Make the model fast" is therefore a precondition for the story: GPU serving, a cached prompt prefix and short outputs. It has to be measured before we promise anything.
4. **We start far below Sonnet.**
   - The last shared board was v1, rules-only (`traces/eval_rules_sftv3/ratings_with_league.json`, 9,056 games):

     | Player | Rating | Record |
     |---|---|---|
     | hard | 1275 | |
     | normal | 1000 | |
     | Sonnet 5.5 | 974 | 3–5 |
     | easy | 563 | |
     | SFT v2 | 473 | |
     | SFT v3 | 406 | 2–30 |
     | base E2B | 316 | 0–8 |

   - v2 resets the board. The headline "E2B passes Sonnet" has to be treated as a stretch outcome, and the writeup must work whatever the result (§3.11).
5. **Nothing is public yet, and the cards are empty.**
   - Every model and dataset repo is private: 12 model repos and 4 dataset repos.
   - The merged model cards say only `tags: [halo]`, with no competition statement. Example: `neon-brass-gemma4-e2b-sft-v3-merged/README.md`, 21 bytes.
   - There is no writeup Space yet.
   - The public fork `akshay-rakheja/halo` exists, is public and is a fork of `whitecircle/halo`, but holds no `work` branch yet.
6. **Nothing may be pushed to HF or GitHub after the cutoff** (`submission.yaml:140`, README:273).
   - A live BYOM board that updates after Dec 13 conflicts with that, at least until results are out on Dec 21.
   - Plan the board to freeze at the cutoff (§3.9).

---

## 1. Compliance checklist

### 1.1 Requirements

Owners:

| Owner | Role |
|---|---|
| **Akshay** | Decisions and every publishing step (AGENTS.md:65) |
| **Port** | The agent porting `halo_task` to v2 |
| **Data** | v2 data run (this worktree) |
| **Train** | HF Jobs SFT and GRPO |
| **Board** | Scoreboard |
| **Write** | Writeup, cards, X draft |
| **Traj** | Trajectories |
| **Partner** | Partner-track agent |

Times are ET, with PT in brackets for the last day.

| # | Requirement | Source | How we meet it | Owner | Deadline | Status |
|---|---|---|---|---|---|---|
| C1 | Track ID exactly `ft-gemma`; `extra.model` the Hub ID | yaml:26, :165; AGENTS:46, :55 | Already set | — | — | OK |
| C2 | `base_commit` = 40 hex of a Halo commit; the work branch descends from it | yaml:39-42; AGENTS:21-22 | `d18283…bd` (Dec 7, Halo 1.3.0). **Do not merge the 1.3.1 tip**: the rerun uses the image of `base_commit`'s release (tip yaml:47-48, tip README Dec 9 line), and our eval and recipes were validated on 1.3.0 | Akshay | — | OK, keep |
| C3 | Manifest holds exactly the template's keys, with the template's types (numbers unquoted, `extra` values quoted) | yaml:13-14; AGENTS:73-75; README:264, :275 | Before every push that could be final: `yaml.safe_load`, then diff the key set against `git show FETCH_HEAD:competition/submission.yaml` (tip keys equal ours; only comments differ) | Write | Sun 12:00 ET | TODO |
| C4 | `SUBMISSION.md` matches the manifest, holds no number the manifest lacks, names the fork branch (`work`) | SUBMISSION.md header; AGENTS:100; README:265 | Fill all sections in the same commit as the manifest. Any scoreboard number it quotes must also be in `notes` or `result.points` | Write | Sun 12:00 ET | TODO |
| C5 | `run.command`: ONE command that reproduces the result, from a clean checkout on the public image, on one node, no tokens, installs nothing, scripts called through an interpreter, outputs outside the tree, only scripts and config keys that exist at `base_commit` | yaml:47-57; AGENTS:85-96 | Proposed: the eval command on our merged checkpoint, `python3 competition/neon_brass/halo_task/eval.py --model <final-merged> --items hf://<eval repo>:<file> --seeds 0 1 2`. Stdlib + torch, transformers, huggingface_hub, all in the image. No `--out`. Prints JSON | Port, Akshay | Sun 10:00 ET | **RISK R4, R5** |
| C6 | `run.gpus`, `run.hardware` exactly as listed, `run.minutes` from an empty cache | yaml:59-61; AGENTS:80; README:242 | `gpus: 1`, `hardware: "RTX 6000 PRO"` (HF Jobs `rtx-pro-6000`), minutes measured from an empty HF cache, model download included | Train | Sun 10:00 ET | TODO |
| C7 | `result`: base and ours measured in the same job, same seed and data, ≥3 repeats, every point reported, numbers from real runs, nothing rounded in our favour | yaml:66-82; AGENTS:78-79 | One HF Job with `MODELS="google/gemma-4-E2B-it <final>"` (`hf_jobs/launch_eval.sh`).<br>`metric`: decision agreement F1; `repeats: 3` (seeds 0 1 2).<br>`points`: the other four eval metrics, plus agreement on one fresh-item draw, including any that got worse | Train, Write | Sun 10:00 ET | TODO |
| C8 | `finetune.checkpoint`: HF repo, public at the end | yaml:105-106; README:270; AGENTS:137 | A **merged** full-weight repo, so `eval.py` loads it with no `peft`. The v1–v3 `-merged` repos load this way (11 files, ~10.2 GB) | Train, Akshay | Sun 15:00 ET (12:00 PT) | TODO |
| C9 | `finetune.recipe`: the Halo config trained with | yaml:107 | e.g. `competition/neon_brass/hf_jobs/sft-<v2name>-e2b.yaml`, from the SFT v3 recipe | Train | Sat 02:00 ET | **RISK R6** |
| C10 | `finetune.command`: the training command run; its seed goes in `result.seed` | yaml:108 | The launcher actually run needs `HF_TOKEN` and a private dataset (`hf_jobs/launch_sft_smoke.sh`). Publish a token-free wrapper and list it (R6). Two stages (SFT then GRPO): one string can name only one command, so put the final stage there and the chain in `description` and `notes` | Train | Sun 10:00 ET | **RISK R6** (UNSURE) |
| C11 | `finetune.dataset`: the FULL training dataset on HF, public | yaml:109; README:131, :270 | A new public dataset for the v2 rows, with every source shard and the selection script output. If GRPO runs, its rows dataset too | Data, Akshay | Sun 15:00 ET | TODO |
| C12 | `finetune.dataset_code`: the code that generated it | yaml:110 | `competition/neon_brass` (set). The v2 sync must bring the v2 game copy, `variant_league.py`, `halo_export.py --ruleset v2`, `validate_sft.py` and the batch file (R9) | Data | Sat 02:00 ET | Partly |
| C13 | `generated_with`: models that generated the data | yaml:111 | v2 data is scripted bots only. Plan: `[]`, saying "scripted game bots, no LLM" in `description`. Sonnet appears only as a scoreboard opponent, disclosed in the writeup. If any Sonnet or DAgger rows enter the final data, list `"openrouter: anthropic/claude-sonnet-5.5"` | Data | Sat 02:00 ET | Decide |
| C14 | `eval_command`: ONE command that scores a model; the judges run it on base and ours with 3 seeds | yaml:112 | Same script as C5, `--model google/gemma-4-E2B-it`, v2 items file | Port | Sat 12:00 ET | **RISK R1–R5** |
| C15 | `eval_data`: where the eval data is; public | yaml:113; AGENTS:137 | `neon-brass-decision-eval` with a v2 `eval.jsonl` and `pool.jsonl` (or new file names, so v1 stays in history). The card states the Halo Competition (the current card does), the dedupe audit, and the fresh-item command | Port, Akshay | Sun 15:00 ET | TODO |
| C16 | Training data does not overlap the eval: exact and near duplicates checked, fresh items tested | README:131; AGENTS:138 | Hold-out by whole game on seeds 900000–909999 (`eval_split.json`; enforced by `run_batch`, `halo_export`, `items.py:173`). **Plus** a new dedupe pass of the pool against every training prompt (R1, R2) | Port, Data | Sat 12:00 ET | **RISK R1, R2** |
| C17 | No regression in general ability (the judges "run a general check for regressions") | AGENTS:138 | Not measured so far. Run a small general benchmark on base vs final before choosing (R10) | Train | Sat 20:00 ET | **RISK R10** (UNSURE what they run) |
| C18 | Model and dataset cards say they are for the White Circle Halo Competition | README:270; AGENTS:137 | The eval card does. The SFT dataset card does. **Model cards are empty**: write cards for the final model (and any repo the writeup links) | Write | Sun 12:00 ET | TODO |
| C19 | Public code: training code, configs, data generation and eval code in the fork | README:131, :285; AGENTS:135 | `competition/neon_brass/` plus the 6 Halo files we changed (gemma4 dense-tower sync for env-GRPO). The game copy goes public in the fork (approved 2026-12-09); see R11 on licence | Data, Akshay | Sun 15:00 ET | Partly |
| C20 | Writeup on an HF Space or on Lovable, open without sign-in, covering: what and why, method, results, reproduce, third-party materials, `Team lead: @handle`, "Platforms used" | yaml:153-157; AGENTS:191-193, :212; README:269 | Outline in §4. Host: an HF Space (decided 2026-12-11). Must stay online until results (Dec 21). Must hold nothing the owner wants private before results | Write, Akshay | Sun 15:00 ET | TODO |
| C21 | X post about the fine-tune, linking the writeup; address in `finetune.post` (`https://x.com/<you>/status/<n>`) | yaml:114-115; README:270; AGENTS:213 | Draft in §4.2. Akshay posts it | Akshay | Sun 16:00 ET (13:00 PT) | TODO |
| C22 | `final_review: true` in the last commit, set only on the owner's word, after reading section 7 to him | yaml:130-141; AGENTS:83 | The final commit flips it and fills `writeup` | Akshay | Sun 17:00 ET (14:00 PT) | TODO |
| C23 | The judged commit = the last commit on the fork's named branch at the cutoff; the App reads about every 30 min; push early; nothing after the cutoff (GitHub and HF) | yaml:132-140; README:250-252, :271-273; AGENTS:218 | Final push by Sun 17:00 ET (14:00 PT), leaving ~10 h of slack. Freeze HF repos at the same time. The Space and data must not change after the cutoff | Akshay | Sun 17:00 ET | Plan |
| C24 | Public fork is a direct fork of `whitecircle/halo` with the App installed; final code matches the private copy | AGENTS:24, :214; README:85, :87 | Fork exists, public, parent `whitecircle/halo` (checked). **App on the fork: Akshay to confirm** | Akshay | Sat | UNSURE |
| C25 | Trajectories (for agent-judged tracks): session logs used for this submission; scanned (trufflehog); compressed; on HF (public at the end) if over 10 MB | yaml:142-151; AGENTS:107-108; README:291 | Claude Code sessions for the neon-brass worktrees total ~670 MB raw (copepod, sabrefish, snaggletooth, toadfish, nb-*, vis-*, …). Plus `~/.codex/sessions` (659 MB, share for this project unknown). Scan with trufflehog in Docker, review, tar, upload to a private HF dataset, make it public at the end. `cleanupPeriodDays` is unset (default, not 0): OK | Traj, Akshay | Sun 12:00 ET | TODO; R12 |
| C26 | `builds_on`: others' published work reused. Ask the owner, don't guess | yaml:152; AGENTS:81; README:281 | Candidates for Akshay to confirm: `google/gemma-4-E2B-it`, Godot 4.7.2 (headless game runtime), llama.cpp (GGUF and in-game serving), Halo itself (UNSURE whether to list) | Akshay | Sun 10:00 ET | Ask |
| C27 | `agents`: coding agents used, with model | yaml:159; AGENTS:82 | `{name: "Claude Code", model: "claude-opus-5-5"}`. Whether Codex or others were used: Akshay to confirm | Akshay | Sun 10:00 ET | Ask |
| C28 | `artifacts`: logs, traces, profiles, committed (`*.log` needs `git add -f`) | yaml:158; AGENTS:78 | Eval summary JSONs, trainer `run.log`, cost reports, scoreboard ratings JSON. Each under 10 MB; big traces on HF | Train, Board | Sun 12:00 ET | TODO |
| C29 | `notes` and `limitations` | yaml:160-161 | Scoreboard summary with CIs in `notes`. Limitations as in §4.1 | Write | Sun 12:00 ET | TODO |
| C30 | `partner_tracks` + section 6 + "Platforms used" agree. A platform not disclosed can't count | yaml:28-31, :117-125; README:135; AGENTS:142 | Partner agent's call (§6). Stays `[]` until then | Partner, Akshay | Sat 20:00 ET | Pointer |
| C31 | Repo limits: no file over 10 MB, changed files under 100 MB total *including history*, no symlinks, submodules or vendored `.git`, ≤ 50 branches | README:257-258; AGENTS:104-105 | Now 12.3 MiB of new blobs since base; the largest file is 5.8 MB (`batches/league_v2a.json`). 3 branches on origin. A 20k-game v2 batch file would be ~35–40 MB (R9) | Data | every push | OK now; R9 |
| C32 | No secrets in the repo or its history | README:280; AGENTS:106 | Regex scan of `base..HEAD` for OpenRouter, HF, Anthropic and AWS key patterns: none found. Re-scan before the final push | Write | Sun 15:00 ET | OK now |
| C33 | Private copy stays private; collaborators are exactly the team | README:279; AGENTS:63, :216 | `halo-private` is PRIVATE (checked). One committer since base. Team of one: Akshay to confirm the collaborator list | Akshay | Sun | Check |
| C34 | No prompt injection anywhere, including text aimed at AI reviewers | README:284; AGENTS:199 | The writeup, cards and manifest stay factual. Write no "note to the judges" aimed at automated review. The game's own prompts are task inputs, not reviewer notes | All | always | Rule |
| C35 | No loophole, no cherry-picked or unmeasured number, no eval tuned on its own test items | README:283; AGENTS:202-203 | Pre-registered scoreboard (§3.11). Eval seeds never trained on. No checkpoint selection on `eval.jsonl` itself: select on validation rows and in-game games | All | always | Rule |
| C36 | Training must run on Halo | README:135; AGENTS:204 | SFT (and GRPO) via `halo launch` in the 1.3.0 image (HF Jobs) | Train | — | OK |

### 1.2 Risks, with what to do

- **R1 – duplicate prompts between eval and training (§0.2).**
  - Port builds the v2 pool, then drops every pool item whose user message matches any training-row user message:
    - exactly, by SHA-1;
    - or near: the same hash after replacing every digit run with `#`, which catches states that differ only in numbers.
  - Run the same filter on the GRPO rows if GRPO runs.
  - Publish the audit script and its counts in the eval card: pool before and after, eval and fresh draws, overlaps found = 0.
  - Expect the early stratum to shrink a lot. Ticks below ~600 are mostly shared openings; drop them from the pool outright.
- **R2 – how a near-duplicate check sees our data.** UNSURE how the judges measure "near".
  - Every row and item shares the same ~2,281-token rules system prompt plus the 14-tool schema. That is the game's rules, by design.
  - A full-text similarity check would call every item a near-duplicate of every training row.
  - Mitigations:
    - state in the eval card that dedupe is on the per-turn state (user message), and why the system prompt is shared;
    - ask the organizers (§1.4);
    - do not shorten the rules prompt to dodge it.
- **R3 – how fresh items are drawn.**
  - The judges have no Godot and can install nothing, so fresh items can only come from our published pool. The likely command is `items.py generate --pool pool.jsonl --exclude eval.jsonl --n 300 --seed S` (`items.py:247-251`). It samples round-robin over (phase, main intent) strata, caps wait-only items at 15% (`items.py:20`, `:182-208`), and excludes `eval.jsonl` ids.
  - What we must make true:
    - the **whole pool** is deduped and held out, not only `eval.jsonl`;
    - every stratum still has enough items after dedupe;
    - the pool's games are on eval seeds that no training data, GRPO pool or scoreboard data touches.
  - Suggested seed blocks:

    | Seeds | Use |
    |---|---|
    | 900000–900099 | In-game standing baseline |
    | 900100–900999 | Decision-eval items and pool |
    | 901000–901999 | Scoreboard |
    | 60,000 and up | Training (as in data-v2) |

  - A discrepancy for the port: the v1 card says the pool has 20,082 states, while the local raw `traces/halo_eval/pool.jsonl` has 161,688 rows from the same 100 games. Document how the published pool is cut.
- **R4 – the 30-minute rerun budget.** UNSURE how it applies to ft tracks.
  - yaml:48 says "Apart from retraining and evaluating a model, the whole rerun has 30 minutes", so evaluation looks exempt. AGENTS:90 still says the command "finishes in a few minutes".
  - v1 timings on RTX PRO 6000 (HF eval runs): 95–150 s per seed per model, so ~5–7.5 min for 3 seeds, plus a ~10 GB download per model.
  - v2 prompts are longer: system 2,281 tokens (`docs/ai.md:165`), tools, and a state of ~700–1,500 tokens. Expect ~1.2–1.5× that.
  - Measure `run.minutes` from an empty cache. If one model takes over ~10 min, raise `--batch-size`. It is the same for both sides and changes nothing scored except sampling streams.
  - Ask the organizers.
- **R5 – `run.command` on the base commit.** UNSURE.
  - yaml:49-50 say "the same command runs on the base commit". Our eval script does not exist at `base_commit` (it lives in `competition/neon_brass/`).
  - For ft tracks, "base" means the base *model* (yaml:112: "We run it on the base model and on yours"), so this is probably moot.
  - Keep the eval free of Halo config keys (it is plain argparse) and ask.
- **R6 – the recipe and training command are not runnable by anyone else as written.**
  - In `sft-v3-e2b.yaml`, `dataset: /tmp/nb/ds` (l.15) is a directory the HF Jobs launcher writes.
  - `push_to_hub: true` with `hub_model_id` (l.55-56) needs a token.
  - `output_dir: /outputs/...` is a mounted bucket.
  - Fix: publish a small `bash competition/neon_brass/train_sft.sh`. It downloads the **public** dataset with no token, saves it to disk, and runs `halo launch sft <recipe> -n 1 --push_to_hub=false --report_to=none --output_dir=<scratch>`. Scalar overrides are allowed (AGENTS:162).
  - Set `seed:` explicitly in the recipe, so `result.seed` is true. UNSURE that `seed` is declared at base; check with a parse on a clean `base_commit` checkout.
  - The training ran with our branch overlaid on the 1.3.0 image (`hf_jobs/job_entry.sh`). The overlay adds no config keys (the only `halo/` change is 2 lines in `family_specs.py`), so the keys should exist at base. Verify by parsing the recipe in a clean base checkout.
- **R7 – everything that must be public is private today** (§0.5).
  - A private model or dataset "is judged as missing" (AGENTS:137).
  - Flip on Akshay's word, Sun ≤ 15:00 ET, and re-test `eval_command` signed out: unset `HF_TOKEN` and use an empty cache.
  - `google/gemma-4-E2B-it` is Apache-2.0 and not gated (checked), so the base download needs no token.
- **R8 – eval details for the port.**
  - `--max-new-tokens 384` (`eval.py:54`) may truncate 12-call v2 replies. A Gemma native call is about 30–45 tokens.
    - Measure the 99th percentile of reference completion length and raise the limit if needed, the same for every model.
  - `state_index` flattens v2's `"3x3"`/`"2x2"` build spots into one list (`items.py:48`). A turret at a 3×3 spot would then pass.
  - `score.validate` has no `research`, sweep, jam or hijack checks.
  - `eval.py:82` prints `"advisor": true` whenever `--no-advisor` is absent. That is cosmetic on v2, but misleading.
  - `PHASE_TICKS` (3000, 9000) were set for v1 game lengths. v2's median is 10.8 min (`depth.md:205`).
  - v1 items skewed Hackers 183 / Suits 117. Balance factions and maps.
- **R9 – repo size.**
  - A 20k-game v2 batch file would exceed the 10 MB per-file limit. The App would silently drop it.
  - Commit the generator command plus a gzipped batch or a seed manifest under 10 MB, and put the full batch file in the HF dataset.
- **R10 – general regression.**
  - LoRA r=32 on every projection, one epoch on ~60k narrow rows, can blunt general chat. Its effect is unmeasured.
  - Run a quick general benchmark on base vs final before choosing the checkpoint. Which benchmark, and whether to mix in some general data, is Akshay's call.
  - Report it in the limitations either way.
- **R11 – licence.**
  - Code outside Halo in the submission is Apache-2.0 (README:307; Terms §6.2, "Your final Submission in each Track will be made public under the following licenses").
  - Pushing the game copy (`competition/neon_brass/game/`: sim, ai, runner, data) to the fork publishes it under Apache-2.0. The owner approved making it public; confirm he accepts this licence.
  - The model follows the base model's licence (Apache-2.0).
  - Issue #41 says "Gemma Terms of Use". That looks outdated; HF lists Apache-2.0.
- **R12 – trajectory privacy and size.**
  - The logs contain the private neon-brass repo, paths, emails and possibly key values.
  - trufflehog handles secrets only. A human privacy pass is the owner's call.
  - Only sessions used for this submission should go (yaml:145). Whether the vis-*/art sessions count is Akshay's call.
- **R13 – dates.**
  - README:29 (updated Dec 6) says judging is Dec 14–20.
  - The competition page, fetched today, appears to say submissions are "rerun Dec 11–17".
  - Follow the README, which is newer and binding through the Terms link. Confirm with the organizers. It does not change our cutoff.
- **R14 – the eval measures imitation of a scripted reference, not play strength.**
  - Training rows come from 500 league variants' winning turns (`docs/data-v2.md:24-30`).
  - If v2 items keep the scripted **hard** bot as the reference, a model that learned a different but sound plan loses agreement.
  - Options for Port and Akshay, in order of safety:
    - keep the hard-bot reference, and make sure hard-bot-like play is in the training mix;
    - build references from winning seats on eval seeds, the same distribution as training.
  - Either way, valid-call, clean and parse rates are robust gains to report.
- **R15 – the eval switches from v1 to v2 late.**
  - If the port slips past Sat 12:00 ET, we cannot measure base vs final on v2 with time to fix things.
  - Fallback: none that's good. A v2 model judged on v1 items would look broken.
  - Treat the port as blocking. Akshay decides at G0 whether to staff it with a second agent.
- **R16 – the orders branch.**
  - `docs/orders.md` (toadfish) is not merged. If it merges before the scoreboard games, the v2 benchmark prompts must stay byte-identical (same `system_hash`, same user message).
  - Run its `test_orders.gd` invariants and compare `system_hash` before any rated game.

### 1.3 Manifest, field by field (target values; nothing filled until measured)

| Field | Value |
|---|---|
| `partner_tracks` | `[]` until the Partner agent and Akshay decide |
| `title` | e.g. "Gemma 4 E2B post-trained with Halo to command a real-time strategy game through tool calls" |
| `description` | data → SFT (→ GRPO) → judged eval → scoreboard, 3–5 sentences, no unmeasured numbers |
| `base_commit` | unchanged |
| `run.command` | eval on the final merged model (C5) |
| `run.config` | `""` (no Halo config) |
| `run.gpus` | `1` |
| `run.hardware` | `"RTX 6000 PRO"` |
| `run.minutes` | measured |
| `result.metric` | `"decision agreement F1 (intent) on held-out Neon Brass v2 decisions"` |
| `result.unit` | `"F1, mean over items"` |
| `result.baseline` | base, measured |
| `result.value` | final, measured |
| `result.repeats` | `3` |
| `result.seed` | the training seed |
| `result.conditions` | items count; temperature 0.7; max_new_tokens; bf16; batch size; seeds 0 1 2 |
| `result.points` | `valid_call_rate`, `clean_rate`, `parse_rate`, `plan_rate`, fresh-draw agreement, each with baseline and value |
| `finetune.*` | C8–C15 |
| `finetune.post` | the X URL |
| `final_review` | `true` in the final commit only |
| `trajectories` | the HF URL |
| `builds_on`, `agents` | from Akshay |
| `writeup` | the Space or Lovable URL |
| `artifacts` | committed paths |
| `notes` | scoreboard summary with CIs |
| `limitations` | from §4.1 |
| `extra` | `{model: "google/gemma-4-E2B-it"}` |

Game ratings stay out of `result.points`. The judges cannot rerun them, so they go in `notes` and the writeup, with the traces as evidence (UNSURE; this is a judgement call).

### 1.4 Questions for the organizers (halo@whitecircle.ai; Akshay sends)

1. For an ft track, is `run.command` the eval of the trained model? Do evaluation runs count against the 30 minutes?
2. How are "near duplicates" measured when every row shares the task's rules prompt (R2)?
3. Are "fresh items" drawn from the participant's published pool, or by other means?
4. May a showcase Space keep serving (not pushing) after the cutoff? May it accept new leaderboard entries after Dec 21?
5. Rerun dates: Dec 14–20 (README) or Dec 11–17 (competition page)?

---

## 2. How we'll be judged

### 2.1 What the judges literally run

1. They start from a clean checkout of the fork's `work` branch at the last commit the App saw before the cutoff (yaml:132). It runs in the public Halo image of `base_commit`'s release, which is 1.3.0 for us (tip yaml:47), on one node, with no tokens and nothing installed.
2. `eval_command` on the base model, then the same command with `--model` swapped to `finetune.checkpoint`, 3 seeds each (yaml:112). Per seed, `eval.py`:
   - downloads the items with `hf_hub_download`;
   - renders each item with the model's own chat template and the 14-tool schema, thinking off (`backend_hf.py:41-42`);
   - samples at temperature 0.7, with `torch.manual_seed(seed)` set once per seed (`backend_hf.py:46`);
   - scores the replies with `score.py`.
3. The output is one JSON object:
   - **`agreement`** (headline): the F1 between the set of intents of the reply's *valid* calls and the reference's, averaged over items (`score.py:196-209`);
   - `valid_call_rate`, `clean_rate`, `parse_rate`, `plan_rate` (`score.py:212-230`);
   - per-seed values and their spread.
4. They compare their numbers to `result.baseline` and `result.value`. If they are far off, they ask for a fix before scoring (yaml:66).
5. They check training data against the eval for exact and near duplicates, test on fresh items, and run a general regression check (README:131; AGENTS:138).
6. They may also retrain from `finetune.command` (yaml:48 mentions "retraining"; UNSURE whether they do).

v1 reference points. These are not comparable to v2 (§2.4). The runs are named `eval-*-v2items` in `akshayrakheja/neon-brass-eval-runs`; "v2items" there means the second item set, still ruleset v1 with the advisor on.

| Model | agreement | valid_call | clean | parse | plan | s/seed (RTX PRO 6000) |
|---|---|---|---|---|---|---|
| base E2B | 0.158 ± 0.008 | 0.352 | 0.253 | 0.400 | 0.800 | 130–150 |
| SFT v1 merged | 0.643 ± 0.005 | 0.982 | 0.963 | 0.999 | 0.986 | 95–115 |
| SFT v2 merged | 0.641 ± 0.005 | 0.978 | 0.953 | 0.999 | 0.987 | 97–106 |

### 2.2 What they say they value

- The track: "post-train a model with Halo so it gets measurably better at something useful" (README:131).
- The Gemma track page: "Use Halo for post-training Gemma on a task of your choice".
- "The other tracks are judged by White Circle and the track's partner" (competition page). For us that is Google DeepMind.
- The Terms (§7.1) point to "criteria stated on the Track page". No published rubric or weights were found.
- Prizes: every track pays $5k / $3k / $1k, plus a partner special prize. The overall top three get $30k / $15k / $10k.
- The writeup: "the judges score a clean writeup and mark filler down" (AGENTS:193).

### 2.3 What they likely value (inference, not a rule)

1. **A real, reproducible gain on the judged command.** Large, tight across seeds, and holding on fresh items. A base→trained jump like v1's (0.16 → 0.64 agreement; valid calls 35% → 98%) is the kind of number that survives a rerun.
2. **Clean evaluation hygiene.** Hold-out by whole game, a published dedupe audit (R1), no tuning on test items. This is where a sloppy entry gets cut.
3. **"Something useful."** A 2B-effective, on-device model issuing valid, strategic tool calls under real-time pressure is a strong story. A public scoreboard against a frontier model makes the usefulness concrete. The scoreboard is *supporting evidence*, not what they rerun.
4. **Proper Halo use.** Halo recipes, a Halo launch, and env-GRPO through Halo if we get there, plus the small upstreamable Halo fix (the gemma4 dense-tower sync).
5. **No regression,** and an honest limitations section.

### 2.4 What the v2 switch does to comparability

- **The judged eval is internally comparable.** Base and ours are scored on the same v2 items. v1 numbers (§2.1 table, base 0.158 / SFT 0.643) are **not** comparable with v2: different rules prompt (rules-only vs advisor), 14 tools vs 13, deeper states, a different reference bot, and possibly new phase cut-offs. Report v1 only as labelled history, or leave it out.
- **Expect lower absolute v2 agreement for both models.** More tools, more options and more strategies mean more legitimate ways to disagree with the reference. The base-to-ours delta is the claim.
- **In-game standing baseline** (memory: normal + hard, seeds 900000–900004, both orders, 10 games each). It must be re-run on v2 for base and every v2 checkpoint. v1 ratings (Sonnet 974, SFT v3 406, base 316) were anchored to v1's normal bot and cannot carry over. `variant_league.py rate` refuses mixed rulesets (`docs/harness.md:213`).
- **The anchor moves.** `normal = 1000` on v2 is the v2 normal bot, re-rated on the frozen rules. Ratings from the d04d009 league (`depth.md` §10) are pre-freeze. Re-rate the anchors from the 20k-game data league after the freeze.

---

## 3. BYOM scoreboard plan

Scope, per the owner (2026-12-11): **Sonnet 5.5 is the only frontier model, about 50 games.**

### 3.1 The claim and its rules

- **The claim:** a small model post-trained with Halo, against a frontier API model, on one public board, under identical rules.
- **Principles:**
  - one rules-only system prompt, byte-identical for every seat (same `system_hash`);
  - no strategy text in benchmark mode;
  - game results as the headline, as Bradley–Terry ratings on the Elo scale against a scripted reference ladder (`variant_league.py:993-1017`, normal = 1000);
  - make the model fast rather than slowing the bots.

### 3.2 Players

| Player | Served by | Settings |
|---|---|---|
| **Our final E2B** (SFT, or SFT+GRPO) | The judged bf16 merged checkpoint on a GPU (vLLM or llama.cpp CUDA). Same box as the game runner for the "local model" use case. UNSURE: not yet measured, see §3.8 | thinking off, `max_think_ms` 20000 |
| **SFT-only E2B** (only if GRPO ships) | same | same; shows the GRPO delta |
| **Base E2B** | same stack | same |
| **Claude Sonnet 5.5** | OpenRouter `anthropic/claude-sonnet-5.5`, as in `rules_probe_sonnet_v2.json` | thinking off, `max_tokens` 16000, `max_think_ms` **20000** (the same for every LLM seat on a board; today's Sonnet batches use 30000) |
| **Scripted ladder (anchors)** | in-process | v2 `easy`, `normal`, `hard`, plus 4 league variants picked by rating from the frozen-ruleset data league, about 700 / 900 / 1,150 / 1,350. Chosen and committed **before** any LLM game |

### 3.3 Two boards

| | Board L: latency-charged (headline for "real time") | Board F: fixed cadence (decision quality) |
|---|---|---|
| Runner | `time_mode: "fast"` | `time_mode: "fixed"`, `fixed_latency_ticks: 40` (2.0 s, about Sonnet's measured mean) |
| Think cost | `ceil(latency_ms / 50)` ticks of real latency (`docs/harness.md:70`) | the same 40 ticks for every LLM, whatever its speed |
| What it measures | model + serving stack, as deployed. A fast local model acts more often: a real edge, disclosed per row (hardware, median and p90 latency) | which model decides better at equal pace |
| Scripted seats | cost 0, decide every ≥ 10 ticks (both boards) | same |

Each board gets its own rating fit, and the two are never pooled. The page shows them side by side. Every claim says which board it is about.

### 3.4 Game design (both boards)

- **Ruleset and rules prompt:** v2 at the frozen data commit. Every trace's `match_start` carries the git sha, and the rules prompt is the one training used.
- **Map:** `"map": "pool"`, so the sim takes `map_pool[seed % 3]` (district_two, canal_cross, long_haul).
- **Seeds:** consecutive seeds from 901000, so the maps rotate. 901000 → canal_cross, 901001 → long_haul, 901002 → district_two.
- **Factions:** every seed is played twice with factions swapped, so every player has exactly half Hackers and half Suits. The LLM's seat alternates by seed.
- **Tick cap:** `max_ticks` 36000, as in the league batches.
- **Paired design:** E2B, base and Sonnet face the same opponent on the same seed, map and faction, so the boards compare like with like.
- **Ratings:** `variant_league.py rate` over the board's games **plus** the data league's games, so the anchors stay fixed by thousands of games. Add a bootstrap over games for 95% CIs; this is new code (small).

### 3.5 Sonnet allocation: 50 games

| Board | Opponent | Seeds (×2 faction orders) | Games | Maps (games) |
|---|---|---|---|---|
| L | scripted normal | 901000–901003 | 8 | rotates |
| L | scripted hard | 901004–901007 | 8 | rotates |
| L | ladder variants ~1,150 and ~1,350 | 901008–901011 (2 per variant) | 8 | rotates |
| L | **our final E2B, head-to-head** | 901012–901015 | 8 | rotates |
| **L total** | | 16 seeds | **32** | canal 12 / long_haul 10 / district_two 10 |
| F | scripted normal | 901100–901102 | 6 | 2 / 2 / 2 |
| F | scripted hard | 901103–901105 | 6 | 2 / 2 / 2 |
| F | **our final E2B, head-to-head** | 901106–901108 | 6 | 2 / 2 / 2 |
| **F total** | | 9 seeds | **18** | 6 / 6 / 6 |
| **All** | | | **50** | 25 Hackers / 25 Suits |

Order of play:
1. A 2-game cost probe (the `cost_probe_claude.json` pattern).
2. The 36 Sonnet-vs-scripted games, as soon as the rules freeze and the ladder is picked. They do not depend on our model.
3. The 14 head-to-head games, last, against the final checkpoint.

**What 50 games buy.** For a rating against well-rated opponents, SE ≈ 173.7 / √(Σ p(1−p)) Elo, where p is the win probability in each game:

| Games | p ≈ 0.5 | p ≈ 0.25 or 0.75 |
|---|---|---|
| 32 (board L) | SE 61 → **95% CI ± 120 Elo** | SE 71 → ± 139 |
| 18 (board F) | SE 82 → ± 160 | SE 95 → ± 185 |
| 50 (if the boards were pooled, which we don't) | ± 96 | ± 111 |

How to read these numbers:
- **E2B vs Sonnet on board L.** Take E2B with ~70 L games (SE ~42) against Sonnet's ±120. Calling one model better at 95% needs a gap of about **145 Elo**. A smaller gap is reported as "statistically tied", not as a win.
- **The 8 head-to-head games alone are weak evidence.** 6–2 has a Wilson 95% interval of [0.41, 0.93]. They feed the rating; they are not a separate claim.
- **Approximations.** These figures assume a normal approximation. Bradley–Terry's 1-game prior shrinks ratings slightly toward 1000. The published CIs come from the bootstrap, not from this formula.

**Cost from earlier Sonnet games** (`harness/cost_report.py` over the sabrefish traces, run locally on 2026-12-11):

| Source (v1) | Games | $ total | $/game | $/decision | Decisions/game | Mean latency |
|---|---|---|---|---|---|---|
| `rules_probe_sonnet_v2` (rules-only, latest parser) | 8 | 2.70 | 0.338 | 0.0046 | 74 | 2.26 s |
| `rules_probe_sonnet` (rules-only) | 8 | 3.48 | 0.435 | 0.0040 | 108 | 1.85 s |
| All Sonnet seat-games via OpenRouter (v1) | 135 | 48.60 | 0.36 | 0.0036–0.0046 | 74–109 | 1.4–2.3 s |

**v2 estimate.** All three inputs below rise; this is an estimate, with no v2 Sonnet game played yet.
- **Decisions per game: ~100–140.** v2 games run longer: the scripted median is 10.8 vs 6.7 min.
- **$/decision: ~$0.005–0.006.**
  - The system prompt grows from ~1,040 to 2,281 tokens, but it is cached at $0.10/M.
  - The state is ~700–1,500 tokens at $2/M.
  - About 250 output tokens at $10/M are the largest cost.
- **Per game: ~$0.50–0.85.** At the 36,000-tick cap, the worst case is ~$1.7.
- **50 games: ~$35 expected.** Ask for a $60 cap, plus ~$1.5 for the probe.
- **Spend checks:** stop after the probe and again after 20 games, and check `cost_report.py`'s "billed" (OpenRouter's own charge) against the estimate.

### 3.6 Game counts for the other players (no API cost; GPU time)

**Final E2B, ~96 games.**

| Board | Games | Breakdown |
|---|---|---|
| L | ~70 | standing baseline: easy, normal and hard on 900000–900004 ×2 = 30; the Sonnet-paired set (normal 8, hard 8, the two upper ladder variants 8); two lower ladder variants ×4 = 8; head-to-head 8 (shared with Sonnet) |
| F | ~26 | normal 6, hard 6, ladder 8, head-to-head 6 |

That gives roughly ± 80 Elo on L and ± 135 on F.

**Base E2B, ~50 games.**

| Board | Games | Breakdown |
|---|---|---|
| L | ~38 | standing baseline easy, normal and hard ×10 each; two lower ladder variants ×4 |
| F | ~12 | easy 6, normal 6 |

The base will mostly lose, so its CI is wide at the low end. That is fine; say so.

**SFT-only E2B, 30 L games** on the standing baseline, only if GRPO becomes final.

**Wall time and cost:**
- About 2–4 min per E2B game if served at ~1 s per decision.
- ~180 games is ~9 GPU-hours serial, or ~2–3 h on 3–4 parallel jobs.
- ~$10–25 on HF Jobs at the SFT v3 rate (~$11 for ~4 h on an RTX PRO 6000).
- UNSURE until the latency test in §3.8.

### 3.7 Total scoreboard budget (for Akshay)

| Item | Estimate |
|---|---|
| Sonnet, 50 games + probe | ~$35 expected; cap $60 |
| E2B and base serving | ~$10–25 GPU |
| E2B latency test (§3.8) | ~$3 |

### 3.8 Speed is a precondition (do this first)

1. **Measure E2B decision latency on v2 prompts** before committing the narrative. Two setups:
   - (a) the Mac, one llama-server, nothing else running (see the local-eval-latency rule);
   - (b) one HF Jobs GPU running the bf16 merged model with a cached prompt prefix, Godot in the same container (download Godot the way `grpo/README.md:24-25` does).
   - Record median and p90 milliseconds, and output tokens per decision.
2. **Levers that keep the rules and the bots unchanged:**
   - serve on a GPU;
   - cache the system prompt and tools prefix;
   - keep outputs short. The v2 PLAN line is capped at three parts (`docs/data-v2.md:71-75`), and output tokens dominate a 2B model's latency.
   - Do **not** slow the bots or change `max_think_ms` per model.
3. **Concurrency.** Play board L at one game per E2B server, like a player's own GPU, and report it. Sharing a GPU across games raises latency, which must be disclosed.
4. **Partner input.** Where E2B is served (HF Jobs vs a Modal or Baseten endpoint) is an input to the partner decision (§6).

### 3.9 Hosting, and how a visitor brings their own model

**Host: an HF Space**, the same Space as the writeup (C20; decided 2026-12-11). A static or Gradio app with:
- the two boards with ratings, 95% CIs, game counts and W/L by faction and map;
- per row: serving stack, median and p90 latency, $/game and timeouts;
- a head-to-head table;
- 2–3 match videos picked by a **pre-stated rule**, e.g. the first head-to-head seed on each board, win or lose. The `--movie` capture is in `docs/video.md`;
- links to the traces and replays dataset, the writeup, and the BYOM kit.

**Bring your own model.** A kit in the public fork, `competition/neon_brass/byom/`, to be built:
- a batch template `byom_v2.json`: the visitor's model against the frozen ladder on published scoreboard seeds, both boards;
- environment variables `BYOM_BASE_URL`, `BYOM_MODEL` and `BYOM_API_KEY_ENV`. Any OpenAI-compatible server works (llama-server, vLLM, Ollama, OpenRouter, Nebius), through the existing `llama_server` and `remote_api` controller types;
- `python3 run_batch.py byom_v2.json --verify` with Godot 4.7.2 headless, then `variant_league.py rate --frozen board_L.json` (new: fits only the newcomer against frozen ratings, so existing rows don't move). It prints the visitor's rating and CI locally.

**Listing tiers:**
- **Verified:** we ran it.
- **Self-reported:** traces replay-verify, so the game is consistent with its actions, but the model's identity cannot be proven from traces.

**After the cutoff:**
- Nothing may be pushed to HF or GitHub (§0.6; yaml:140). The board is **frozen at the cutoff**.
- The kit still works locally, and visitors see where they would place.
- New listings resume only after results (Dec 21), and only if the organizers allow it (§1.4 Q4).
- A browser-playable build doesn't exist (issue #8), so the Space shows videos, not live games.

### 3.10 Player orders

- **Benchmark mode** (`mode` absent or `"benchmark"`) is the only mode on rated boards. Prompts stay byte-identical to the feature-less build (`docs/orders.md:27`).
- **Strategy mode** (model + strategy text, rated as one entry) gets its own "model + strategy" rows, never mixed with benchmark rows (`docs/orders.md:132`).
  - Not in this window: Gemma has never seen an ORDERS block (training is planned after Dec 13, `docs/orders.md:128-130`), and the Sonnet budget is spent on benchmark games.
  - The writeup presents it as "bring your own strategy, next".
- **Coached mode** stays unrated.
- The branch is not merged (R16). Don't merge it before the scoreboard freeze unless the benchmark `system_hash` and user prompts are verified identical.

### 3.11 What is fair and honest (pre-registration)

1. **Pre-register.** Before any rated game, commit a pinned file listing:
   - the board batch files: seeds, opponents, boards, factions, `max_think_ms`, `fixed_latency_ticks`;
   - the ladder picks;
   - the rating and bootstrap script;
   - the replay-selection rule;
   - the claims we will test (below).
   The App's first-seen time records it.
2. **Every game counts.**
   - No reruns of losses. An infrastructure failure with zero decisions made is re-run on the same seed, by a rule written in advance.
   - Timeouts and API errors stay in the results.
   - Publish all traces with secrets removed.
3. **Identical inputs.**
   - The same `system_hash` on every seat.
   - The same seeds, maps and factions for every LLM on a board.
   - The same `max_think_ms`.
   - Thinking off for all. State that this is not Sonnet's maximum-effort setting, and that thinking would cost Sonnet latency on board L.
4. **Separate boards, both shown.** Never quote board L without board F next to it.
5. **Uncertainty everywhere.** CIs, game counts, per-faction and per-map splits. Use "tied" when CIs overlap the needed gap.
6. **Disclose the serving stack:** E2B's GPU and quant (bf16, the judged weights), Sonnet's provider, and where the runner ran.
7. **No training on board seeds.** 901000–901999 are inside the reserved eval block. Board traces are never training data.
8. **Pre-stated claim tiers.** The writeup leads with the highest tier that holds:
   - T1: the judged eval gain over base;
   - T2: E2B ≫ base on both boards;
   - T3: E2B ≥ Sonnet on board L, beyond the CI;
   - T4: E2B ≥ Sonnet on board F.
   If T3 fails: "E2B reaches X Elo at ~0 $/game and Y ms per decision; Sonnet is Z ± CI at $0.6/game."

---

## 4. Writeup outline and X post

### 4.1 Writeup (HF Space or Lovable; covers yaml:155-157 and AGENTS:193)

1. **Title and TL;DR** (3 lines). The judged numbers, quoted from the manifest. The board-L result with its CI.
2. **The task.**
   - Neon Brass v2: a 1v1 real-time strategy game commanded through 14 tools, with fog, counters, tech commitments and map control.
   - Why it's a useful test: tool use under time pressure, partial information, planning over 30 s to 5 min.
   - The depth evidence: 5 strategies in equilibrium, and a held-out counter-pick value of +10 to +20 points (`docs/depth.md` §10).
3. **What we did.**
   - Data: ~500 scripted variants, 20k games; winning turns against rated opponents; hold-out by whole game; validation (`docs/data-v2.md`).
   - SFT from base with a Halo LoRA recipe on HF Jobs: hyperparameters and cost.
   - GRPO with the branch game reward, if shipped: reward terms, steps, cost.
4. **The judged eval.**
   - How items are made, the dedupe audit (R1), base vs ours over 3 seeds, a fresh-item draw.
   - What agreement does and doesn't measure (R14).
5. **The scoreboard (BYOM).**
   - The two boards and why both.
   - Results tables with CIs, latency and $/game.
   - Head-to-head and videos (pre-selected).
   - The pre-registration link.
   - "Bring your own model" in 3 commands.
6. **Reproduce.**
   - `eval_command`, the training wrapper (R6), the scoreboard batches.
   - The Godot download line, and the traces and replays dataset.
7. **Limitations.**
   - 50 Sonnet games, so wide CIs.
   - Board L depends on the serving hardware.
   - Agreement is imitation of a scripted reference.
   - v2 balance gaps after the 2026-12-11 round: the Swarm and Overclock presets win more without their doctrine (−12 and −9 points), Suits win 72% of normal-level mirrors, and the adaptive bot is −12.7 points behind the best fixed preset (`depth.md` §9).
   - Sonnet played with thinking off.
   - The general-regression result (R10).
   - Orders are not trained yet.
8. **Third-party materials, with versions:**
   - `google/gemma-4-E2B-it` (Apache-2.0);
   - Halo 1.3.0 (`whitehalo` image);
   - transformers 5.24.1 (image);
   - Godot 4.7.2;
   - llama.cpp (pinned commit);
   - Claude Sonnet 5.5 via OpenRouter (an opponent only, not training data, unless C13 changes).
9. **Platforms used.** From the Partner agent's ledger (§6): what ran where, how much, and why.
10. **Team lead: @akshay-rakheja**, plus the agents used and the trajectories link.

### 4.2 X post drafts (Akshay posts; fill the brackets only from measured numbers)

**If T3 holds:**

> We post-trained Gemma 4 E2B (2B effective) with Halo to play Neon Brass, a real-time strategy game run entirely through tool calls. On a public, latency-charged scoreboard it rates [R ± CI] against Claude Sonnet 5.5's [S ± CI], deciding [k]× faster at ~$0 a game. Bring your own model: [writeup link]

**If T3 fails:**

> A 2B model, post-trained with Halo, now plays a real-time strategy game through tool calls: judged decision agreement [b] → [v], valid calls [x]% → [y]%. On a public scoreboard it reaches [R ± CI] Elo against Claude Sonnet 5.5's [S ± CI], at [k]× lower latency and ~$0 a game. Bring your own model: [writeup link]

- Attach a 20–30 s clip of the pre-selected head-to-head game.
- Tag White Circle's and Google DeepMind's accounts only with the real handles Akshay chooses.
- Check that the count is under 280 characters once filled.

---

## 5. Timeline: Fri Dec 11 04:00 ET → Sun Dec 13 23:59 PT

Gates G0–G4 are Akshay's decisions. Push `work` to the private copy at every milestone.

| When (ET) | Work | Owner | Gate or output |
|---|---|---|---|
| **Fri 04:00–10:00** | Close the balance round; freeze the v2 rules commit. Settle the data-v2 open items: 20k vs 10k games, cap 150 per variant, opponent rating ≥ 1000 | Data, Akshay | **G0**: freeze + data plan + budgets (§5.1) |
| Fri 04:00–12:00 | v2 port of `halo_task`: `tools.json` with 14 tools, `score.py` checks, `items.py`, R8 fixes, the dedupe tool (R1) | Port | — |
| Fri 04:00–10:00 | Pre-registration draft and board batch files; E2B latency test (§3.8, ~$3) | Board | Latency numbers |
| Fri morning | Email the organizer questions (§1.4) | Akshay | — |
| **Fri 10:00–20:00** | Data league: 20k games on the Mac plus HF Jobs CPUs (cloud CPU approved, tens of dollars). Audit after the first 10k | Data | Audit report |
| Fri 12:00–14:00 | Eval-seed item games (scripted hard, seeds 900100+, all 3 maps, ~120 games); build the pool and items; dedupe against training rows as they land; base E2B decision eval on v2 (HF Job, ~20 min) | Port, Train | First base number |
| Fri 12:00–20:00 | Sonnet cost probe (2 games), then 36 Sonnet-vs-scripted games on boards L and F | Board | Spend check at 20 games |
| **Fri 20:00 – Sat 01:00** | Harvest, select, validate (`validate_sft.py --ruleset v2`), template parity, distribution report, 30 rows for Akshay; upload the private dataset; final pool dedupe | Data, Port | **G1**: data approved |
| **Sat 01:00–07:00** | SFT from base on HF Jobs (~60k rows, ~5–6 h, ~$15); recipe made token-free (R6) | Train | Checkpoint |
| Sat 01:00–07:00 (parallel) | GRPO v2 port (branch service on the v2 game copy, rows from training seeds, dedupe); trajectories export and trufflehog scan; Space skeleton; writeup draft; cards | Train, Traj, Write | — |
| **Sat 07:00–10:00** | Merge; decision eval (base + SFT, one job, 3 seeds); in-game standing baseline on GPU; general-regression check (R10) | Train, Board | **G2**: SFT beats base on the judged eval and in game → SFT is the fallback final |
| **Sat 10:00–20:00** | **GRPO slot (10 h):** env-GRPO from the SFT checkpoint with the v2 game reward (reward weights: §5.1), then eval. Base E2B scoreboard games run in parallel | Train, Board | — |
| **Sat 20:00–22:00** | Choose the final by the pre-stated rule: GRPO ships only if it beats SFT on the judged eval *and* the board-L standing baseline, with no drop in validity rates or the regression check | Akshay | **G3**: final checkpoint; **no training after this** |
| **Sat 22:00 – Sun 06:00** | Final E2B board games (~96); head-to-head vs Sonnet (14); rate with bootstrap CIs; render the pre-selected videos; fill the Space | Board | Boards frozen |
| **Sun 06:00–12:00 (03:00–09:00 PT)** | Manifest + `SUBMISSION.md`. Clean-clone, signed-out `eval_command` run in the 1.3.0 image on HF Jobs, base + final (C5, R7). Final writeup, cards, trajectories upload (private). Final secret scan | Write, Train, Traj | **G4**: Akshay reviews everything |
| **Sun 12:00–16:00 (09:00–13:00 PT)** | **Publishing, on Akshay's word:** HF model, datasets, trajectories and Space public; signed-out check; X post → `finetune.post`; final commit with `final_review: true` → push `work` to the public fork; confirm the fork matches the private copy | Akshay | Submitted |
| **Sun 16:00 – Mon 02:59 (13:00–23:59 PT)** | **Slack, ~11 h.** Fixes only. Last push by 20:00 PT at the latest, so the App sees it. Nothing to GitHub or HF after 23:59 PT | — | — |

If the port misses Sat 12:00 ET, or SFT misses G2, the GRPO slot becomes recovery time.

### 5.1 Decisions Akshay must make

1. **Budgets.**

   | Item | Estimate | Status |
   |---|---|---|
   | Sonnet board | ~$35 expected, cap $60, + ~$1.5 probe | to approve |
   | Data cloud CPU | tens of dollars | approved |
   | E2B latency test | ~$3 | to approve |
   | SFT | ~$15 | to approve |
   | GRPO | ~$20–40 GPU | UNSURE until the v2 port runs |
   | E2B and base serving for the board | ~$10–25 | to approve |
   | Evals | ~$5 | to approve |
   | Optional: Sonnet on the judged decision eval | ~$1.5–4.5 | needs an auth header added to `backend_openai.py`, which sends none today (l.23) |

2. **Data:** the data-v2 open items (games, cap, opponent rating), and whether Sonnet or DAgger rows enter (C13).
3. **Board settings:** the `fixed_latency_ticks` value (proposed 40); one `max_think_ms` for all LLM seats (proposed 20000); the E2B serving stack and GPU for board L; whether Mac-served results may appear at all.
4. **GRPO:** go or no-go at G2, and the reward weights. The approved 0.2 format / 0.5 teacher-agreement / 0.3 game mix has a teacher term that the rules-only principle flags as procedure-passing.
5. **Eval reference player** (R14), and whether to drop ticks below ~600 from the pool (R1).
6. **Writeup host:** decided 2026-12-11: an HF Space (writeup and scoreboard).
7. **Partner tracks:** decided 2026-12-11: OpenRouter only (`partner_tracks: ["openrouter"]`); no Lovable, no Nebius.
8. **Publishing:**
   - which repos go public: the final model and its card; the dataset(s); the eval items and pool; the board traces; the trajectories; old SFT v1–v3 repos only if the writeup links them;
   - the X post text;
   - the fork push and `final_review`.
9. **Licence** (R11): the game code becomes Apache-2.0 in the fork.
10. **Trajectories** (R12): which sessions, and whether Codex was used.
11. `builds_on` and `agents` entries (C26, C27); whether the App is on the public fork (C24); collaborators (C33).
12. **Orders branch:** merge timing (R16).
13. **Organizer questions** (§1.4): send them.

---

## 6. Partner best-use tracks (pointer only)

The partner decision belongs to the Partner agent (its working doc: `docs/partner-tracks.md`, written separately). This plan doesn't make it.

What this plan needs from it:
- the `partner_tracks` list, section 6 values and the writeup's "Platforms used" section (C30);
- whether the writeup and board go on Lovable or an HF Space;
- where E2B is served for board L.

Facts found here for its ledger, all from local trace cost reports (`harness/cost_report.py`) and the relabel export. These are v1-era unless marked:

| Platform | What ran | Spend |
|---|---|---|
| OpenRouter | Sonnet 5.5 games, 135 seat-games | $48.60 |
| OpenRouter | DAgger relabel (`exports/relabel_v1.jsonl`, 3,441 rows) | $18.43 |
| OpenRouter | **Planned:** the 50-game Sonnet board | ~$35 |
| Nebius Token Factory | DeepSeek V4 Pro, 16 seat-games | $4.76 |
| Nebius Token Factory | DeepSeek V4.1 Flash, 4 seat-games | $0.14 |
| Nebius Token Factory | GLM-5.4, 2 seat-games | $0.41 |
| Nebius Token Factory | gpt-oss-120b, 2 seat-games | $0.05 |
| Anthropic API (direct) | one cost probe | $0.35 |
| HF Jobs (not a partner track) | SFT v1–v3, evals, GGUF conversion; SFT v3 ~$11 | per job |
| Modal | no use found | — |
