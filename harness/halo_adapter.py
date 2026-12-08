"""Thin adapter: neutral export records (spec §12) -> White Circle Halo dataset rows.

Everything Halo-specific lives in this file, so a Halo format change is a one-file edit.
Format facts are from Halo's docs (human-docs/data.md, agent-docs/data/dataset-formats.md in
github.com/whitecircle/halo, read 2026-12-06); see docs/halo.md for details and assumptions.

  SFT            {"prompt": [messages...], "tools": [schemas]}       conversation_field: prompt, tools_field: tools
  KTO            {"prompt": [sys, user], "completion": [assistant], "label": bool}
  Offline GRPO   {"prompt": [sys, user], "completions": [[assistant], ...], "rewards": [float, ...]}

Messages are OpenAI-shaped: the assistant turn carries `tool_calls`
([{"id","type":"function","function":{"name","arguments"}}]) and its thinking under
`reasoning_content` (Halo/vLLM pass `reasoning_content` to chat templates; `thinking` keys are dropped).
"""
from __future__ import annotations

import json
import re

FORMATS = ("sft", "kto", "grpo")
THINKING_STYLES = ("reasoning_content", "think_tags", "none")
ARGUMENT_STYLES = ("mapping", "json")


PLAN_LINE = re.compile(r"(?im)^[ \t>*#\-]*\**plan\**\s*:.*$\n?")


def assistant_message(thinking: str, commands: list[dict], thinking_style: str = "reasoning_content",
                      arguments_style: str = "mapping", call_id_prefix: str = "call", plan: str = "") -> dict:
    """One assistant turn: thinking + visible "PLAN: ..." content + one tool call per command
    ({"tool": name, ...args}). The PLAN line is what the model says out loud, so it goes in
    content (the SFT target) and is removed from the thinking text if the reply prose was merged in."""
    calls = []
    for i, c in enumerate(commands):
        args = {k: v for k, v in c.items() if k != "tool"}
        calls.append({"id": f"{call_id_prefix}_{i}", "type": "function",
                      "function": {"name": str(c.get("tool", "")),
                                   "arguments": json.dumps(args, ensure_ascii=False) if arguments_style == "json" else args}})
    plan = (plan or "").strip()
    if plan and thinking:
        thinking = PLAN_LINE.sub("", thinking).strip()
    visible = f"PLAN: {plan}" if plan else ""
    msg: dict = {"role": "assistant", "content": visible}
    if thinking and thinking_style == "reasoning_content":
        msg["reasoning_content"] = thinking
    elif thinking and thinking_style == "think_tags":
        msg["content"] = f"<think>{thinking}</think>" + (f"\n{visible}" if visible else "")
    if calls:
        msg["tool_calls"] = calls
    return msg


def to_sft(rec: dict) -> dict:
    return {"prompt": rec["messages"], "tools": rec["tools"], "reward": rec["reward"], "return": rec["return"],
            "metadata": rec["metadata"]}


def to_kto(rec: dict, label: bool) -> dict:
    return {"prompt": rec["messages"][:-1], "completion": rec["messages"][-1:], "label": bool(label),
            "tools": rec["tools"], "metadata": rec["metadata"]}


def to_grpo(group: list[dict], reward_key: str = "return") -> dict:
    """Records sharing an identical prompt -> one offline-GRPO row."""
    return {"prompt": group[0]["messages"][:-1], "completions": [r["messages"][-1:] for r in group],
            "rewards": [float(r[reward_key]) for r in group], "tools": group[0]["tools"],
            "metadata": {"match_ids": [r["metadata"]["match_id"] for r in group]}}


def config_snippet(fmt: str, dataset_path: str) -> str:
    """YAML snippet (as text; no pyyaml) for the Halo training config's data section."""
    if fmt == "sft":
        return (f"# halo launch sft <config.yaml>   -- data section\n"
                f"dataset: {dataset_path}\n"
                f"conversation_field: prompt\n"
                f"tools_field: tools\n"
                f"train_on_completions_only: true\n"
                f"train_on_last_assistant_only: true\n")
    if fmt == "kto":
        return (f"# KTO -- data section (label = decision was from the eventual winner / return above threshold)\n"
                f"dataset: {dataset_path}\n"
                f"completion_field: completion\n"
                f"label_field: label\n"
                f"tools_field: tools\n")
    if fmt == "grpo":
        return (f"# Offline GRPO -- columns prompt/completions/rewards are fixed by Halo\n"
                f"dataset: {dataset_path}\n"
                f"tools_field: tools\n")
    raise ValueError(fmt)
