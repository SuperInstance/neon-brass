# Halo export: what we found and what we assume

*HARNESS lane, 2026-12-06. Code: `harness/halo_export.py` (trace → neutral records) and `harness/halo_adapter.py` (neutral → Halo rows; the only Halo-specific file).*

## What Halo is

[Halo](https://github.com/whitecircle/halo) is White Circle's open-source training framework for LLMs and multimodal models. It covers pre-training, SFT, DPO/SMPO, KTO, reward modelling, distillation, and offline, online and async multi-turn GRPO. It trains Hugging Face models directly and saves standard SafeTensors checkpoints. You launch it as `halo launch <method> <config.yaml>`; the `whitehalo` PyPI package is the launcher for a host machine. The official docs are at <https://whitecircle.com/halo/docs>. The blog post is at <https://whitecircle.com/research/halo>.

Halo needs NVIDIA GPUs (FSDP2, DeepEP and so on), so we only *produce* datasets on the dev Mac. Training runs elsewhere, and the exported JSONL is the hand-off.

> Name collision: `context-labs/halo` and the `halo-engine` PyPI package are a different "HALO", an agent trace-analysis tool. They are **not** White Circle's framework.

## Dataset format (from the docs)

Sources: `human-docs/data.md` and `agent-docs/data/dataset-formats.md` in `whitecircle/halo` (branch `main`, read 2026-12-06).

- A dataset is a list of records. It can be a local JSON/JSONL file, Parquet, a Hub id (`repo@split`) or an `s3://` path.
- Conversation columns hold lists of `{"role": "system"|"user"|"assistant", "content": str}`.
- **Tool use keeps the OpenAI message shape.** An assistant turn carries `tool_calls`, a `tool` turn carries its result, and the config key **`tools_field`** names the column that holds tool schemas. A call's `arguments` may be a mapping or its JSON text. Halo parses the text form into a mapping unless the chat template writes it verbatim (Qwen3-native, Ling and GPT-OSS templates). Some templates (Qwen3.5/3.6, Gemma 4, GLM) *raise* on the text form, so **the mapping form is the safe default**.
- **Reasoning:** vLLM and Halo pass an assistant turn's `reasoning_content` (or `reasoning`) to the chat template. A bare `thinking` key is dropped. In preference data, a reply that holds only reasoning counts as empty.
- **Columns per method:**

  | method | required columns |
  |---|---|
  | SFT | `prompt` (List[msg]); renamable via `conversation_field` |
  | DPO / SMPO / Reward | `chosen`, `rejected` (+ optional `prompt`) |
  | KTO | `prompt`, `completion`, `label` (bool) |
  | Offline GRPO | `prompt`, `completions` (List[List[msg]]), `rewards` (List[float]); names fixed |
  | Online / async GRPO | `prompt` (+ `answer`) |
  | Teacher distillation | `messages` |

- **Useful SFT config keys:** `conversation_field: prompt`, `tools_field: tools`, `train_on_completions_only: true`, `train_on_last_assistant_only`. `system_prompt` / `model_supports_system_role` also exist.
- **Mixing sources:** only columns common to every source survive. Keep column types consistent across exports.

## What we export

`python3 harness/halo_export.py <traces...> --out X.jsonl --format {sft|kto|grpo|neutral}`

| format | row | Halo config |
|---|---|---|
| `neutral` | spec §12 record: `messages`, `tools`, `reward`, `return`, `metadata` | (internal; also suits teacher distillation if `messages` is renamed) |
| `sft` (default) | `{"prompt": [system, user, assistant], "tools": [...], "reward", "return", "metadata"}` | `conversation_field: prompt`, `tools_field: tools`, `train_on_completions_only: true` |
| `kto` | `{"prompt": [system, user], "completion": [assistant], "label": return > --kto-threshold, "tools"}` | `completion_field: completion`, `label_field: label` |
| `grpo` | `{"prompt": [system, user], "completions": [[assistant]...], "rewards": [return...], "tools"}` | offline GRPO |

Each export also writes `X.jsonl.halo.yaml`, a data-section snippet to paste into the Halo config.

How each message is built:
- **system:** in priority order, the controller's own `prompt_meta.messages` or `prompt_meta.system_prompt` if the AI lane records them; then a file `game/ai/system_prompt.{txt,md}`; then a built-in fallback that includes the §8 think-time rule.
- **user:** `prompt_meta.user_prompt` if recorded, else the observation JSON from the trace (it already includes `last_decision`).
- **assistant:** `content: ""`, `reasoning_content: <thinking>`, and `tool_calls` with one call per command (`{"id": "call_i", "type": "function", "function": {"name": tool, "arguments": {...}}}`). `wait` and `note` stay in, since they are real actions. Commands the sim rejected are dropped by default (`--keep-rejected` keeps them). Commands over the 12-per-decision limit are always dropped. Use `--thinking-style think_tags` for templates that expect `<think>` in the content, and `--arguments-style json` for Qwen3-native.
- **tools:** `game/ai/tools.json` if the AI lane exports one, else `harness/tool_schema.py`, a mirror of spec §5 plus `note`.
- **reward / return:** `reward` is the decision's step reward (§11 shaping). `return` is the discounted return-to-go for that player from this decision, with the terminal ±1 included (`--gamma`, default 1.0).
- **filters:** `--winner-only`, `--min-reward`, `--min-return`, `--controller-type llm,remote_api`, `--player`, `--skip-wait-only`. Human decisions are excluded unless `--include-human` is passed.

## Assumptions and open points

1. **Single-turn rows.** Each decision is its own row (spec §10: no multi-turn loop), and the prompt is rebuilt from the trace. If the AI lane's prompt adds more context (for example the rolling notes, which the runner also stores as `notes` on each decision), the exact prompt is only reproduced if the controller records `prompt_meta.messages` or `system_prompt` + `user_prompt`. **Request to the AI lane:** put those in `decide()`'s returned `prompt_meta`, at least once per match for the system prompt.
2. **Offline GRPO needs groups of completions for the same prompt.** Our traces rarely contain identical prompts, so `--format grpo` only groups exact duplicates (`--min-group`, default 2). Real GRPO data would come from branching: fork the sim at a decision, sample N completions, and score each by rollout. This is future work. The deterministic replay makes it feasible: replay to tick T, then branch.
3. **KTO labels** default to `return > 0`. With the current §11 weights, brass shaping outweighs the terminal (about +6 for 6000 brass against ±1 for the result), so `return` mostly measures economy. Use `--winner-only` or a higher `--kto-threshold` until the lead retunes the weights (see the harness report).
4. **Schema drift.** If Halo changes column names or message keys, edit `halo_adapter.py` only.
5. **Not verified by running Halo itself.** That needs Linux and NVIDIA GPUs. The format is checked against the docs, not by a training run.
