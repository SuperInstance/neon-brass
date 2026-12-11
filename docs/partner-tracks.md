# Halo partner best-use tracks: which ones Neon Brass enters

*2026-12-11. Research only: no account was created, nothing was spent or published, no code changed. Draft for
Akshay's decision.*

## Decision (Akshay, 2026-12-11)

- **Enter OpenRouter only:** `partner_tracks: ["openrouter"]`.
- **The writeup and the scoreboard go on an HF Space.** Lovable is not entered. Nebius is not entered (no Token Factory
  seats; the scoreboard stays Sonnet-only).
- The sections below are the research that led to it, kept as written.

## Recommendation

| Track (`partner_tracks` id) | Verdict | One-line reason |
|---|---|---|
| OpenRouter (`openrouter`) | **Enter** | Sonnet 5.5 through OpenRouter is the frontier opponent on the scoreboard. Any OpenRouter model can take the bring-your-own-model (BYOM) seat. It was also the teacher in the v1 iterations ($67.44 billed so far). |
| Lovable (`lovable`) | **Enter, if the scoreboard (and ideally the writeup) is built and hosted on Lovable** | The track asks for exactly this: "Use Lovable to showcase your results". The writeup may already live on Lovable. |
| Nebius Token Factory (`nebius`) | **Maybe**: enter only if Token Factory open models get scoreboard seats | So far Token Factory was used only in the v1 iterations (~$5.36). It plays no part in the final v2 model. Adding 1–2 Token Factory seats costs about $3–8. |
| White Circle (`white-circle`) | Skip | The track needs White Circle to score our RL trajectories. GRPO itself is still "maybe", and the judge pacing would slow each step several times over. |
| Modal (`modal`) | Skip | Not used. Training runs on HF Jobs, which already works. Moving there 2 days before the cutoff is risk for little gain. |
| Baseten (`baseten`) | Skip | Not used. Its Halo hook is code-execution sandboxes; our rollouts are Godot game states. |
| Firecrawl (`firecrawl`) | Skip | Not used. The project has no web data. |
| Google DeepMind / Gemma | No separate entry exists | Our main track `ft-gemma` is the Gemma prize. No Gemma best-use track or Gemma `partner_tracks` id exists. Whether Google DeepMind offers its own "special prize", and what it is, is unpublished (unverified). |
| AWS "Best overall project", top three overall | Nothing to enter | Picked across all tracks. No manifest id. |

**Final list:** `partner_tracks: ["openrouter", "lovable"]`. Add `"nebius"` only if Token Factory seats are added to
the scoreboard. The manifest fields to fill in are under [Manifest fields](#manifest-fields).

## What the rules say (all tracks)

- **How to enter.** List each platform in `partner_tracks`, fill in section 6 (`partner.used`, `url`, `video`), and
  describe it in the writeup's "Platforms used" section: what ran there and how much. A platform missing from that
  section "can't count toward its partner's track".
  - `~/Documents/halo-private/README.md` L135
  - `competition/submission.yaml` L28–31 and L118–125
  - `AGENTS.md` L140–142
- **One submission, several best-use tracks.** "They aren't separate projects. Each is judged on its own"
  (`submission.yaml` L30). Best-use tracks go on the same branch as `ft-gemma`; the one-branch-per-track rule in
  README L265 is for entering several main tracks.
- **What each track rewards.** Each has one line on the Competition Page
  (<https://whitecircle.com/halo/competition.md>, "Track prizes", L186–216). White Circle and that partner judge each
  track against "the criteria stated on the Track page" (Terms 7.1; page FAQ L275).
- **What counts as "use".** "Uses Halo and the partner's technology for that track" (page FAQ L277). Terms 4.2 adds:
  "in a Track run with a Partner, that Partner's technology".
- **Prize size.** "Every track pays 1st $5k, 2nd $3k, 3rd $1k. Plus a special prize from each partner" (L134–140).
  - The page counts 22 tracks, all with cash prizes (L15, L28). 14 model tracks plus the 8 partner tracks (Modal,
    Baseten, Nebius, Firecrawl, OpenRouter, AWS, Lovable, White Circle) make 22, so each best-use track should pay
    $5k/$3k/$1k. That is an inference from the count; no line says it outright.
  - What each partner's special prize is: **unverified** (not published).
  - Partner prizes are "provided by that Partner on its own terms" (Terms 8.1).
- **Track-specific requirements.** "You will find additional track-specific requirements if accepted" (FAQ L279).
  None appear in the branch docs, and I can't read the Discord: **unverified, check Discord**.
- **Prize conditions.**
  - Public code and a public writeup (README L285).
  - Within 14 days of winning: identity checks, tax forms, and a public submission and write-up (Terms 8.2).
- **Writeup host.** "Your HuggingFace Space or Lovable, open without signing in"; it must stay online until the results
  are out (README L42 and L269; `submission.yaml` L153–157).
- **Dates.**
  - Cutoff: Dec 13, 11:59 PM PT.
  - The README (L30 and its Dec 6 20:14 change note, L68) says judging runs Dec 14–20 and winners come on Dec 21.
  - The website still says Dec 11–17 and Dec 18 (L259–260).
  - Keep the writeup and scoreboard up through at least Dec 21.
- **Partners' own pages.** I searched each partner's site for a Halo competition or prize page and found none. The
  only published criteria are on whitecircle.com.
  - The Luma page (<https://luma.com/ykoj0t48>) and press coverage (Digg, AGI Hunt) quote an earlier version of the
    competition: 16–17 tracks, $200k cash, $1.5M credits, Dec 1–10. Ignore them.
  - The current page says 22 tracks, $250k cash and $5M credits.
- **Upstream check.** The partner-track text in the upstream `competition` branch README, manifest and AGENTS.md is
  byte-identical to our local copy, checked 2026-12-11.

## What we have used so far

These numbers come from local traces: `harness/cost_report.py` over `sabrefish/traces/*`, and the `cost_usd` fields in
`sabrefish/exports/relabel_v1*.jsonl`. They are lower bounds: anything run outside those folders is not counted.
Confirm totals in each provider's console before quoting them.

| Platform | What ran there | How much |
|---|---|---|
| OpenRouter, `anthropic/claude-sonnet-5.5` | v1 games: smoke, pilot, retest, rules probes, and the SFT v1 teacher batches (`sonnet_main_hackers` 40, `sonnet_main_mirror` 26, `sonnet_main_suits_vs_ds` 10) | 109 games, 13,012 decisions, **$48.60 billed by OpenRouter** |
| OpenRouter, same model | DAgger relabel of SFT v1's own positions (`harness/relabel.py`) | 3,528 calls (3,441 kept, 87 rejected), **$18.84 billed** |
| Nebius Token Factory | v1 teacher screen of DeepSeek V4.1 Flash, DeepSeek V4 Pro, GLM-5.4 and gpt-oss-120b (10 games). DeepSeek V4 Pro was also the opponent in 14 Sonnet games, whose winning Sonnet seats fed SFT v1. | 24 seat-games, 1,952 decisions, **~$5.36 estimated**: from a third-party read of the price list on 2026-11-16, not a bill |
| HF Jobs: RTX PRO 6000, CPU (not a best-use partner) | Halo SFT v1–v3 and the GRPO smoke; v2 data games | Not totalled here |
| Local Mac (not a partner) | Godot data games, local evals | n/a |

The final model's v2 SFT data is scripted-only (`docs/data-v2.md`). So in the final model, OpenRouter's role is
evaluation and the showcase, not training data. Disclose the v1 history as history.

## Track by track

### OpenRouter: enter

- **What it rewards.** "Build the most interesting Halo project using OpenRouter" (competition.md L202–204).
  OpenRouter's credit line reads "hundreds of models behind one API, for data generation and judging" (L236–237).
- **Fit: natural.**
  - Sonnet 5.5 reaches us only through OpenRouter: the 2026-12-08 decision in the `halo-competition` memory note.
  - Sonnet is the frontier reference our Halo-trained E2B is ranked against on the scoreboard.
  - The game's `remote_api` seat speaks OpenAI-style chat completions with OpenRouter-specific cost reporting and
    prompt caching (`game/ai/llm/openai_client.gd` L204–217). A BYOM entrant only needs an OpenRouter model id.
  - The pitch: one API key, any of hundreds of models, ranked against a 2B model post-trained with Halo, on identical
    seeds.
  - Weak spot: OpenRouter is not in the final training data. Say so plainly, and lead with the scoreboard and BYOM.
- **Extra work and cost.**
  - Nothing beyond the planned scoreboard.
  - Show one OpenRouter model id in the BYOM how-to.
  - The ~50 Sonnet games cost about $0.34–0.49 per Sonnet seat-game at v1 rates (rules-only probes $0.34–0.43), so
    about $17–25.
  - v2's state and tool list are larger, so expect more. Re-estimate from a 2-game v2 pilot, as the data plan's gate
    table already asks.
  - Optional, and a budget change: a couple of cheap OpenRouter models on the board for breadth.
- **Disclosure ("Platforms used").**
  - Model id and what it did: scoreboard opponent, BYOM path, v1 teacher and relabels.
  - Games or calls per use, and dollars billed: the $67.44 so far plus the scoreboard run.
  - Whether competition credits or our own key paid.
- **Verdict: enter.**

### Lovable: enter, if we build the showcase on it

- **What it rewards.** "Use Lovable to showcase your results or build useful tools for Halo users"
  (competition.md L210–212). Lovable's credit line reads "Credits for generations on Lovable" (L240–241).
- **Fit: natural.**
  - The BYOM scoreboard is the showcase: ratings, per-matchup W/L, replay clips, and how to bring a model and orders.
  - The rules already allow the writeup on Lovable. One Lovable site can hold both, so our showcase work doubles as a
    partner entry. Hosting the writeup on an HF Space instead earns no partner track: Hugging Face has no best-use track
    here.
  - Lovable's publish docs (<https://docs.lovable.dev/features/deploy>):
    - publishing works "on all plans";
    - "Hosting the published app is free";
    - the Public audience means "anyone with the URL can visit". Free and Pro also offer an "Invite only" audience, so
      check that the site is set to Public.
- **Extra work and cost.**
  - A static site of roughly 3–5 h (estimate). Its data is one JSON of league results, also published in the public HF
    dataset so the numbers are checkable.
  - It depends on the scoreboard games, which wait for a trained v2 checkpoint (data-v2.md gate table). Build the
    skeleton now with placeholder data and swap the JSON in last.
  - Generation credits: the competition gives Lovable credits to accepted participants. Whether ours are claimed, and
    the free-plan allowance, are **unverified**.
  - Read every number on the site against the manifest. Keep the copy free of anything addressed to judges or AI
    reviewers (AGENTS.md L199).
- **Disclosure.**
  - What Lovable built and hosts: the writeup and/or the scoreboard, with URLs.
  - The credits used.
  - That the results data comes from our harness, not from Lovable.
- **Verdict: enter**, conditional on the site actually being built with Lovable. If the scoreboard ends up an HF Space,
  drop `lovable`.

### Nebius Token Factory (or Tavily): maybe

- **What it rewards.** "Build the most interesting Halo project using Token Factory or Tavily" (competition.md
  L194–196). Its credit line reads "Token Factory for generating synthetic training data with open models"
  (L231–232).
- **Fit: thin as things stand.**
  - All our Token Factory use was in v1: the teacher screen, and DeepSeek V4 Pro as the opponent whose games fed SFT v1.
    The v2 model doesn't use it.
  - A natural fit is to give open models on Token Factory scoreboard seats. DeepSeek V4 Pro ran 1,437 decisions with 0
    errors; gpt-oss-120b cost about $0.02 per game. The board would then show open models alongside Sonnet.
  - Hosting our own fine-tune on Token Factory: **unverified, probably not**. Gemma 4 E2B is not on its fine-tuning
    model list (<https://docs.tokenfactory.nebius.com/fine-tuning/models.md>), and the deploy-custom-model page
    returned 404.
  - We don't use Tavily.
- **Extra work and cost.**
  - About $0.30 per DeepSeek V4 Pro seat-game and $0.02 per gpt-oss-120b seat-game at v1 rates. 10 games each is about
    $3–8.
  - About 5 min of wall time per game.
  - No new code: the batch configs exist (`harness/batches/nebius_screen*.json`).
  - This changes the 2026-12-11 budget decision ("Sonnet is the only frontier model"), so it needs Akshay's OK.
- **Disclosure.**
  - Models, games and dollars for the v1 screen and opponent.
  - The scoreboard seats, if added.
  - Disclose the v1 use in "Platforms used" even if we don't enter.
- **Verdict: maybe.** Enter only with Token Factory seats on the board; otherwise skip.

### White Circle: skip

- **What it rewards.** "Optimize an agent with Halo, with White Circle scoring its RL trajectories" (competition.md
  L214–216).
- **Requirements.**
  - A `whitecircle` reward term. It works in online, environmental and offline GRPO (`whitecircle.md` L1–6).
  - A White Circle API key (`wc-...`) and an environment id from the dashboard.
  - Policies created with `halo run create-whitecircle-policies` (`whitecircle.md` L18–24; `halo-whitecircle-cookbook.md`
    "Support"). There is no `WHITECIRCLE_API_KEY` in halo-private, and no `.env` file.
- **Fit.**
  - The shape fits: our env GRPO trains a tool-calling agent.
  - The value is small. The sim already validates every call (`format_valid`), so a policy would only add something
    on PLAN faithfulness: a PLAN that contradicts its calls, or cites things the player can't see.
  - Any policy must judge format and faithfulness only, never strategy, per the rules-only principle.
- **Extra work and cost.**
  - GRPO itself is still "maybe".
  - A term judging tool calls needs `view: full`, which sends every prompt turn, tool call and tool output as Events
    (`whitecircle.md` L70–72).
  - At our recipe's 16 prompts × 8 replies, with roughly 13 Events per reply, a step is about 1,700 Events. Promo
    projects allow 5 Events per second (`whitecircle.md` L122–123), which gives about 5.5 min of judge pacing per step,
    against our ~86 s step (`grpo/README.md`). A 50-step run would grow from ~75 min to ~5 h.
  - Whether competition accounts get a higher limit: **unverified**.
  - Add the policy writing and the launch probe on top.
- **Verdict: skip** for this submission. It is a good post-Halo experiment for PLAN faithfulness.

### Modal: skip

- **What it rewards.** "Build the most interesting Halo project using Modal" (competition.md L186–188). Its credit
  line reads "Serverless GPUs and sandboxes for your Halo runs" (L227–228).
- **Fit: none today.** Training, the GRPO smoke and the cloud CPU games run on HF Jobs. `~/.modal.toml` exists, so a
  Modal account seems to exist. Whether competition credits are on it is unverified.
- **Extra work and cost.**
  - Port the launchers: Halo documents Modal recipes in `human-docs/modal.md`.
  - Port the Godot branch service and redo the cross-platform determinism check. Cloud games count only if identical to
    local (data-v2.md).
  - Estimate: half a day to a day, with the deadline 2 days out.
- **Verdict: skip.**

### Baseten: skip

- **What it rewards.** "Build the most interesting Halo project using Baseten" (competition.md L190–192). Its credit
  line reads "Sandboxes for your rollouts and API credits for data generation" (L229–230).
- **Fit: none.** Halo's Baseten hook is `--halo-rollout-backend baseten`, which runs code execution for RL environments
  (`human-docs/cli.md` L27). Our rollouts are restored Godot game states served by our own branch service. We don't
  use Baseten's model APIs.
- **Verdict: skip.**

### Firecrawl: skip

- **What it rewards.** "Build the most interesting Halo project using Firecrawl" (competition.md L198–200). Its credit
  line reads "API credits to collect web data for your Halo project" (L235).
- **Fit: none.** No web data anywhere in the project.
- **Verdict: skip.**

### Google DeepMind / Gemma, AWS, Hugging Face

- **Gemma.**
  - The Google DeepMind tracks are "Best Gemma optimization" and "Best Gemma post-training" (L150–154). Ours is the
    second, `ft-gemma`, paying $5k/$3k/$1k.
  - The partner list gives Google DeepMind only "Gemma optimization and post-training tracks" (L36). It names no credits
    and no best-use track, and `partner_tracks` has no id for it (`submission.yaml` L28–30).
  - The general "special prize from each partner" line (L140) may cover Google DeepMind, but nothing says what it is or
    how it's awarded: **unverified**.
  - Web searches found only unrelated Kaggle Gemma contests. Nothing to enter beyond `ft-gemma`.
- **AWS, "Best overall project".** "Awarded to the best project across all competition tracks, as selected by AWS"
  (L206–208). No manifest id, so nothing to do. The same holds for the overall top three: $30k, $15k, $10k (L128–132).
- **Hugging Face.** It has its own model tracks, but `ft-hf` is only for models no partner track names (README L133),
  and it has no best-use track. Hosting the writeup on an HF Space earns no partner track.

## Manifest fields

`competition/submission.yaml`, with values in angle brackets to fill in after the scoreboard run:

```yaml
partner_tracks: ["openrouter", "lovable"]   # add "nebius" only with Token Factory scoreboard seats

partner:
  used: "OpenRouter: Claude Sonnet 5.5 (anthropic/claude-sonnet-5.5) is the frontier opponent on the public Neon Brass scoreboard, where our Halo-trained Gemma 4 E2B plays it on the same seeds (<N> games, $<X> billed); the scoreboard's bring-your-own-model seat takes any OpenRouter model id. In the ruleset-v1 iterations OpenRouter also served Sonnet as teacher: 109 games (SFT v1 teacher data, pilots, rules probes) and 3,528 DAgger relabel calls, $67.44 billed. Lovable: built and hosts the writeup and the scoreboard site."
  url: "<published Lovable scoreboard URL>"
  video: "<public video URL>"
```

- If the writeup stays on an HF Space, end `used` with "Lovable: built and hosts the public scoreboard site."
- If Nebius is entered, add: "Nebius Token Factory: <models> took scoreboard seats (<N> games, $<X>); in v1 it served
  DeepSeek V4 Pro as an opponent and four open models in a teacher screen (24 seat-games, about $5.36)."
- `video`: a 60–90 s clip. Render one E2B-vs-Sonnet scoreboard match with `scripts/make_video.sh --replay=...`: the
  thinking panels show each side's PLAN (docs/video.md). Then a pass over the scoreboard.
- `competition/SUBMISSION.md`, "Best-use tracks": `openrouter, lovable`.
- Keep `finetune.generated_with` separate. It names the models that generated the training data, and the v2 data is
  scripted. Partner use doesn't belong there unless Sonnet rows end up in the final dataset.
- `used` must stay a plain description, with nothing addressed to a reviewer (AGENTS.md L199).
- Draft for the writeup's "Platforms used" section. List every platform, entered or not:

| Platform | What ran there | How much | Why |
|---|---|---|---|
| Hugging Face Jobs (RTX PRO 6000) | Halo SFT <and GRPO> | <GPU-hours, $> | Halo needs a Linux GPU |
| Hugging Face Jobs (CPU) and a local Mac | v2 data games (Godot, headless) | <games, CPU-hours, $> | Scripted games are cheap and parallel |
| Hugging Face Hub | Model, datasets, eval items | n/a | Public artifacts for the judges |
| OpenRouter | Sonnet 5.5: scoreboard opponent, BYOM path; v1 teacher and DAgger relabels | <N> + 109 games, 3,528 relabel calls, $<X> + $67.44 | One API for frontier and BYOM models |
| Lovable | Writeup and scoreboard site | <credits> | Public showcase |
| Nebius Token Factory | v1 teacher screen and DeepSeek V4 Pro opponent <and scoreboard seats> | 24 seat-games, ~$5.36 <+ …> | Open models for opponents |

## Decisions and actions for Akshay

1. **Approve the list:** `openrouter` and `lovable` (yes or no), and `nebius` (yes or no).
2. **Writeup host:** Lovable, which supports the Lovable entry, or an HF Space with only the scoreboard on Lovable.
3. **Lovable account:**
   - Sign in or create one; nothing for it was found on this machine.
   - Claim the competition's Lovable credits if offered: check Discord and the acceptance email.
   - Set the published site to Public, and keep it up through Dec 21.
4. **OpenRouter:**
   - Confirm the $67.44 against OpenRouter's activity page.
   - Approve the ~50-game scoreboard spend (about $17–25 at v1 rates; re-estimate on v2).
   - Say whether competition credits or our own key pays, since the disclosure names it.
5. **Nebius:**
   - Decide on Token Factory scoreboard seats, about $3–8, which changes the "Sonnet only" budget decision.
   - Confirm actual spend in the Nebius console: ~$5.36 is an estimate.
6. **Video host:** a public YouTube, X or HF link; it can double as the X post's media.
7. **Discord:** read the "track-specific requirements" given to accepted participants (FAQ L279), and anything on
   partner special prizes. Neither could be verified here.

## Sources

- `~/Documents/halo-private/README.md`: L30, L42, L68, L133, L135, L265, L269, L285
- `~/Documents/halo-private/competition/submission.yaml`: L5–6, L28–31, L118–125, L153–157
- `~/Documents/halo-private/AGENTS.md`: L140–142, L199
- `~/Documents/halo-private/agent-docs/training-methods/grpo/rewards/whitecircle.md`: L1–6, L18–24, L70–72, L122–123
- `~/Documents/halo-private/human-docs/cookbooks/halo-whitecircle-cookbook.md`
- `~/Documents/halo-private/human-docs/cli.md`: L27
- `~/Documents/halo-private/human-docs/modal.md`
- `~/Documents/halo-private/competition/neon_brass/DATASET.md`
- `~/Documents/halo-private/competition/neon_brass/grpo/README.md`
- Competition Page, fetched 2026-12-11: <https://whitecircle.com/halo/competition> (line numbers refer to
  <https://whitecircle.com/halo/competition.md>)
- Competition Terms, last updated 2026-11-26: <https://whitecircle.com/halo/competition/terms.md>, sections 2.4, 4.2,
  7.1, 8.1, 8.2
- Upstream `competition` branch, fetched 2026-12-11:
  - <https://raw.githubusercontent.com/whitecircle/halo/competition/README.md>
  - `competition/submission.yaml`
  - `AGENTS.md`
- Lovable publishing: <https://docs.lovable.dev/features/deploy>
- Token Factory fine-tuning models: <https://docs.tokenfactory.nebius.com/fine-tuning/models.md>
- Out of date, not relied on: <https://luma.com/ykoj0t48>, <https://digg.com/ai/lziqd4uj>,
  <https://agihunt.info/en/p/1a21d60530165cc763a060be6e0>
