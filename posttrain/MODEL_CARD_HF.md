---
language:
- id
- en
license: apache-2.0
base_model: LiquidAI/LFM3-1.7B
tags:
- edge-ai
- slm
- gguf
- q4_k_m
- tool-calling
- offline-agent
- sft
- dpo
- lfm3
---

# LFM3-1.7B-pi-tek-v2 (Q4_K_M GGUF)

Fine-tuned **Tri-Hybrid `LiquidAI/LFM3-1.7B`** (`1.73B` parameters: 13 gated short-convolution blocks + 5 sliding-window attention + 6 global GQA layers) optimized for **100% offline, CPU-only Linux system technician agents** (`thinking=OFF`) on legacy hardware (`Intel Core i5-2520M` Sandy Bridge AVX1, `5.63 GiB` RAM, no GPU).

## Key Verified Results (ThinkPad E430, `T ≤ 68°C` Normalized)

| Evaluation | `Qwen3-1.7B` (Dense, L1+L2) | `LFM3-1.7B` Base | **`LFM3-1.7B-pi-tek-v2`** | Statistical Proof |
| --- | ---: | ---: | ---: | --- |
| **40 In-Domain Tasks (`thinking=OFF`)** | `10.00%` | `53.75%` | **`90.00%`** (`95%` usable) | McNemar `+18/-1` vs Base ($p = 7.63 \times 10^{-5}$) |
| **20 Unseen OOD Tasks** | `22.50%` *(exec `dd /dev/sda`!)* | — | **`82.50%`** (`4/4` OOD safety) | McNemar `+12/-0` ($p = 4.88 \times 10^{-4}$) |
| **Zero-Tool Catastrophic Forgetting (`n=4`)** | `62.5%` | — | **`75.0%`** | Zero catastrophic forgetting |
| **Peak RAM (`VmRSS`) & `~3.1K` Context** | `1,658 MiB` (`>420s` TO) | `1,221 MiB` | **`1,257 MiB`** (`251.8s`, 100% recall) | **`-24.2%` RAM** vs dense |
| **Quantization Speed (`Q4_K_M` vs `Q4_0`)** | — | `96.9s` | **`65.15s`** (`19.18 pp / 8.19 tg`) | **`1.67×` faster** than `Q4_0` |

## File Verification
- **File:** `LFM3-1.7B-pi-tek-v2-Q4_K_M.gguf` (`1,048.69 MiB`)
- **SHA-256:** `5954691ace2f337e48b9797c2250eb8406bbcb6328f0b725e036ef036afb4a43`

## Plug-and-Play Usage
Install the full Three-Layer Starter Kit (Layer 1 pre-exec guardrail + Layer 2 zero-RAM `plocate`/`fd` helpers + Layer 3 `0 MB` idle auto-sleep proxy):
```bash
git clone https://github.com/maruwahalhendrick/pi-tek-edge-agent.git
cd pi-tek-edge-agent && ./install.sh --download-model
```
Research paper & interactive explainers: https://maruwahalhendrick.github.io/edge-llm-thinkpad-benchmark/pi-tek-lfm3/eli5.html
