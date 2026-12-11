#!/usr/bin/env python3
"""Copy the dataset, eval and GRPO-environment code into the Halo submission folder.

    python3 harness/halo_task/sync_to_halo.py --dest ~/Documents/halo-private/competition/neon_brass

Layout at the destination: the exporter (halo_export.py, halo_adapter.py, tool_schema.py, common.py,
eval_split.json, template_parity.py) beside halo_task/ (items, score, eval, dedupe, placements, backends, tools.json,
tools_v2.json), grpo_env/ (the branch client and service, stdlib) and game/ (the git-tracked files of the five folders
the headless branch server and placements.gd need: project.godot, ai/, runner/, sim/, data/; mirrored, so files
deleted here are deleted there).
Traces, datasets and checkpoints never go there: they live on HuggingFace.
"""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

HARNESS = Path(__file__).resolve().parent.parent
REPO = HARNESS.parent
FILES = ["halo_export.py", "halo_adapter.py", "tool_schema.py", "common.py", "eval_split.json", "template_parity.py",
         "halo_task/items.py", "halo_task/score.py", "halo_task/eval.py", "halo_task/backend_hf.py",
         "halo_task/backend_openai.py", "halo_task/gemma4_calls.py", "halo_task/tools.json", "halo_task/tools_v2.json",
         "halo_task/dedupe.py", "halo_task/placements.py", "halo_task/placements.gd",
         "grpo_env/branch_client.py", "grpo_env/branch_service.py", "grpo_env/build_pool.py", "grpo_env/noise_study.py",
         "run_batch.py", "sft_mix.py", "cost_report.py", "relabel.py", "variant_league.py", "validate_sft.py",
         "batches/league_v2a.json", "batches/league_v2b.json",
         "batches/scripted_teacher_v2.json", "batches/sonnet_main_hackers.json", "batches/sonnet_main_mirror.json",
         "batches/sonnet_main_suits_vs_ds.json", "batches/eval_items.json", "batches/eval_items_v2.json",
         "batches/eval_ingame.json",
         "batches/dagger_v1.json"]
GAME_PATHS = ["game/project.godot", "game/ai", "game/runner", "game/sim", "game/data"]
MAX_BYTES = 10 * 1024 * 1024


def game_files() -> list[str]:
    """Git-tracked files under GAME_PATHS (no .godot/ cache, no untracked scratch)."""
    out = subprocess.run(["git", "-C", str(REPO), "ls-files", "-z", "--", *GAME_PATHS], check=True,
                         capture_output=True).stdout.decode()
    return sorted(f for f in out.split("\0") if f)


def copy(src: Path, dst: Path, rel: str, dry_run: bool) -> None:
    if src.is_symlink():
        raise SystemExit(f"{rel} is a symlink; the competition copy takes none")
    if src.stat().st_size > MAX_BYTES:
        raise SystemExit(f"{rel} is over 10 MB; the competition copy leaves such files out")
    print(f"{src} -> {dst}")
    if not dry_run:
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dest", required=True)
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args(argv)
    dest = Path(a.dest).expanduser()
    for rel in FILES:
        copy(HARNESS / rel, dest / rel, rel, a.dry_run)
    game = game_files()
    if not game:
        raise SystemExit("no tracked game files found")
    if not a.dry_run and (dest / "game").exists():
        shutil.rmtree(dest / "game")   # mirror: a file deleted from the game is deleted from the copy
    for rel in game:
        copy(REPO / rel, dest / rel, rel, a.dry_run)
    return 0


if __name__ == "__main__":
    sys.exit(main())
