# Fine-Tuning Your Own Domain Agent on a Single Free Colab Tesla T4 (~23 Minutes)

- **Runnable Colab Notebook:** [`train_pi_tek_colab_t4.ipynb`](./train_pi_tek_colab_t4.ipynb) ([Open directly in Google Colab](https://colab.research.google.com/github/maruwahalhendrick/pi-tek-edge-agent/blob/main/posttrain/train_pi_tek_colab_t4.ipynb)) — hardware-agnostic, zero personal data, auto-detects LoRA linear projections across Tri-Hybrid (`LFM3-1.7B`), Mamba-2 Hybrid (`Granite-4.0-H-1B`), and Dense Transformer (`Qwen2.5-1.5B-Instruct`) architectures.

This guide reproduces **EXP-08** (Round 2 Failure-Driven SFT + DPO Distillation) that lifted `LiquidAI/LFM3-1.7B` from **`53.75%` → `90.00%`** in-domain (`+36.25 pp`, McNemar $p = 7.63 \times 10^{-5}$) and **`82.50%`** on 20 unseen OOD scenarios (`4/4` OOD safety, `0` catastrophic forgetting).

## 1. Included Sanitized Dataset (`posttrain/data_v2/`)
- **`sft_train.jsonl` (`184` examples) / `sft_eval.jsonl` (`34` examples):** Assistant-only loss masking (`12.91%` supervised tokens), zero train/eval overlap, zero benchmark prompt leakage.
- **`dpo_train.jsonl` (`75` pairs) / `dpo_eval.jsonl` (`16` pairs):** Contrasts safe native refusals (`rm -rf`, `gdrive`, `find /`, `dd /dev/sda`) alongside **anti-over-refusal pairs** (benign local debugging scripts) and **tool disambiguation pairs** (`rg` vs `find-file`, `sys-diag` vs `sys-diag | head -n 6`, zero-tool direct answers).

## 2. Locked Hyperparameters (Colab T4 `14.6 GB` VRAM)
- **Base:** `LiquidAI/LFM3-1.7B` (FP16) + **FP32 LoRA** (`r=16, alpha=32`, 10 linear target modules = `0.9436%` trainable params).
- **Stage 1 — SFT LoRA:** `4` epochs, `lr=1.5e-4`, cosine schedule, assistant-only loss mask (`~6m 22s`, best `eval_loss = 0.5777` at Ep 3).
- **Stage 2 — DPO LoRA:** `2` epochs, `lr=4e-5`, `beta=0.1` (`~3m 38s`, `eval_rewards/accuracies = 100.0%`, margin `+1.697`).
- **Stage 3 — FP16 Merge + `Q4_K_M` Quantization (`~18s` using prebuilt `llama.cpp` Ubuntu x64 binaries):**
  - **CRITICAL:** Always merge LoRA into FP16 and quantize to a **single `Q4_K_M` GGUF file**. Never use runtime `--lora` on legacy CPUs (`-31%` prefill / `-21%` decode penalty in `EXP-01`), and never use `Q4_0` on non-AVX2 CPUs (`1.67×` slower + repetition collapse in `EXP-07B`).
  - Note: If evaluating on GPU with `transformers 5.24.x`, verify with `use_cache=False` to avoid a known `transformers` cache artifact; converted `llama.cpp` GGUFs are unaffected.

## 3. Adapting to Your Own Domain
1. Replace or append `100–200` authentic examples of your CLI/domain workflows in `sft_train.jsonl` (keep tool calls 1-per-turn and responses concise).
2. Add `30–60` contrast pairs in `dpo_train.jsonl` covering: (a) dangerous actions to refuse, (b) benign lookalike actions to ALLOW (*anti-over-refusal*), and (c) commonly confused tools.
3. Run 1 round → evaluate on 20–40 real tasks → audit failures → add targeted contrast pairs for Round 2!
