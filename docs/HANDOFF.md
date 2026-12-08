# Handoff: how to pick up Neon Brass

**Source of truth for work: GitHub issues** at https://github.com/statechangelabs/neon-brass/issues
- Labels: `lane:sim|ui|ai|harness|assets|replay`, `status:in-progress|blocked|done`, `type:bug|feature`, `milestone:1-slice|2`.
- Closed `status:done` issues describe what each lane delivered and how to verify it. Open issues are the backlog. Blockers: label `status:blocked` and say why in a comment.
- When you start an issue, add `status:in-progress` and comment. When you finish, comment with the commit/branch and the command that proves it, then close it. New findings become new issues.

**Read first:** README.md (brief), docs/spec.md (interfaces, binding), then docs/sim.md, docs/ai.md, docs/harness.md, docs/halo.md, docs/video.md, docs/assets.md, docs/rendering.md (renderer, look match rules for new 3D content, perf tooling).

**Branches:** work lands on `akshay-rakheja/lead` (integration). Lane branches `akshay-rakheja/nb-*` were merged into it. `main` is not updated until Akshay or the lead opens a PR.

**Run / check (from repo root; `godot --headless --path game --import` once):**
- Play: `scripts/play.sh` (`--play`, `--spectate`)
- Headless bot match: `godot --headless --path game -s res://runner/cli_main.gd -- --match=default --seed=7`
- Sim selftest: `godot --headless --path game -s res://sim/selftest.gd`
- AI tests: `godot --headless --path game -s res://ai/tests/run_all.gd`
- Harness tests: `python3 -m unittest discover -s harness/tests -t harness/tests`
- UI selftest: `godot --path game -- --play --ui-selftest --ui-e2e`
- Balance: `python3 harness/balance_report.py --run harness/batches/balance.json`
- Video: `scripts/make_video.sh --seed=7 --start=finale --duration=22`

**Rules:** public repo, never commit secrets/model weights/.env; assets only CC0/CC-BY/MIT/Apache/OFL and logged in ASSETS.md; original game (no copied RTS names/art); no GitHub Actions (local checks); keep the sim deterministic (integer math, seeded RNG).
