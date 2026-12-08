#!/usr/bin/env python3
"""Copy the dataset and eval code into the Halo submission folder (finetune.dataset_code / eval_command).

    python3 harness/halo_task/sync_to_halo.py --dest ~/Documents/halo-private/competition/neon_brass

Layout at the destination: the exporter (halo_export.py, halo_adapter.py, tool_schema.py, common.py,
eval_split.json, template_parity.py) beside halo_task/ (items, score, eval, backends, tools.json).
Traces, datasets and checkpoints never go there: they live on HuggingFace.
"""
from __future__ import annotations

import argparse
import shutil
import sys
from pathlib import Path

HARNESS = Path(__file__).resolve().parent.parent
FILES = ["halo_export.py", "halo_adapter.py", "tool_schema.py", "common.py", "eval_split.json", "template_parity.py",
         "halo_task/items.py", "halo_task/score.py", "halo_task/eval.py", "halo_task/backend_hf.py",
         "halo_task/backend_openai.py", "halo_task/gemma4_calls.py", "halo_task/tools.json"]
MAX_BYTES = 10 * 1024 * 1024


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dest", required=True)
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args(argv)
    dest = Path(a.dest).expanduser()
    for rel in FILES:
        src = HARNESS / rel
        if src.stat().st_size > MAX_BYTES:
            raise SystemExit(f"{rel} is over 10 MB; the competition copy leaves such files out")
        print(f"{src} -> {dest / rel}")
        if not a.dry_run:
            (dest / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dest / rel)
    return 0


if __name__ == "__main__":
    sys.exit(main())
