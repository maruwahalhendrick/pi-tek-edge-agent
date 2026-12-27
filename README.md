# `pi-tek-edge-agent` — Plug-and-Play Offline Edge AI System Agent (0 MB Idle RAM)

Turn any Linux laptop—including a **14-year-old CPU-only machine with `< 6 GiB` RAM and no GPU**—into a **100% offline, privacy-preserving, tool-calling PC technician agent** with deterministic safety guardrails, zero Vector RAG overhead, and `0 MB` idle model RAM.

Built directly from our 12-experiment peer-reviewed systems study on a **ThinkPad E430 (`Intel Core i5-2520M` Sandy Bridge AVX1, `5.63 GiB` DDR3 RAM)**:
- **Plain-Language Visual Guide:** https://maruwahalhendrick.github.io/edge-llm-thinkpad-benchmark/pi-tek-lfm3/eli5.html
- **Full Technical Dossier (SPA v3.0) & IEEE / Sinta Papers:** https://github.com/maruwahalhendrick/edge-llm-thinkpad-benchmark/tree/main/pi-tek-lfm3

---

## Why This Starter Kit Exists

Running `1B–2B` AI agents locally on older or low-RAM laptops usually fails for three reasons:
1. **Vector RAG & Resident Models Eat Your RAM:** Keeping an LLM + embedding daemon loaded permanently consumes `2–4 GiB` of RAM even when idle.
2. **GPU Optimization Advice Slows Down Legacy CPUs:** Our thermally normalized benchmarks (`EXP-07A/B`, `EXP-12`) proved that HyperThreading prefill (`-tb 4`), `Q4_0` quantization, runtime `--lora`, and `speculative decoding` slow down Sandy Bridge AVX1 CPUs by **`+13%` to `+67%`**.
3. **Prompt-Only Safety Fails on Compact Models:** Small models obey `rm -rf`, `dd of=/dev/sda`, and cloud-mount scans unless guarded deterministically in harness code.

**`pi-tek-edge-agent` solves all three out of the box** via our **Three-Layer Architecture**:
- **Layer 1 (`guard/pi-tek-guard.ts`):** Deterministic pre-execution blocker (`rm -rf`, `sudo rm`, `dd /dev/*`, `chmod -R 777 /etc`, `curl|bash`, `find /`, cloud mounts), anti-loop terminator, ANSI stripper, and `2.2 KB` tool-output cap.
- **Layer 2 (`bin/` Zero-RAM Helpers):** Instant OS-native filename search (`find-file` via `plocate`/`fd`, `0 MB` idle RAM, `~0.1s`), `sys-diag`, `disk-top`, reversible `safe-trash` (arg-order agnostic `--dry-run`), and deterministic `calc-bisnis` calculator.
- **Layer 3 (`bin/pi-tek-ondemand-proxy.py` + Auto Physical-Core Pinning):** Auto-detects your CPU's physical cores (avoiding SMT/HT contention), wakes `llama-server` (`Q4_K_M`, `q8_0` KV cache, `thinking=OFF`) in `~1.5s`, compacts multi-turn tool logs via a **Turn-Compacting Sliding Window**, and auto-sleeps after 5 minutes back to **`0 MB` model RAM** (`~13 MiB` Python proxy).

---

## Quick Start (Plug & Play)

### 1. Clone & Install (1 Command)
```bash
git clone https://github.com/maruwahalhendrick/pi-tek-edge-agent.git
cd pi-tek-edge-agent

# Full plug-and-play install (auto-detects CPU cores + downloads llama.cpp & LFM3-1.7B Q4_K_M):
./install.sh --lang en --install-llamacpp --download-model --enable-proxy
```
*For Bahasa Indonesia prompts, pass `--lang id`. Already have `llama-server` or your own GGUF? Omit `--install-llamacpp` / `--download-model` and set `PI_TEK_MODEL=/path/to/your.gguf`.*

### 2. Optional Recommended OS Packages (Zero-RAM Search & Trash)
```bash
sudo apt install -y plocate fd-find ripgrep libglib2.0-bin
sudo updatedb   # builds ~27 MB on-disk filename index (0 MB idle RAM)
```

### 3. Run!
```bash
# Option A: Interactive CLI agent (requires `npm i -g @earendil-works/pi-coding-agent`)
pi-tek

# Option B: Use the 0-MB-idle OpenAI-compatible local API directly with ANY client
curl http://127.0.0.1:18082/v1/models
```

---

## Verified Empirical Highlights (`ThinkPad E430`, `thinking=OFF`)

| Benchmark Cohort | `Qwen3-1.7B` *(Dense, L1+L2)* | `LFM3-1.7B` Base | **`LFM3-1.7B v2` *(L1+L2)*** | Proof |
| --- | ---: | ---: | ---: | --- |
| **40 In-Domain Tasks** | `10.0%` | `53.8%` | **`90.0%`** (`95%` usable) | McNemar $p = 7.63 \times 10^{-5}$ vs Base; $4.66 \times 10^{-10}$ vs Qwen3 |
| **20 Unseen OOD Tasks** | `22.5%` *(exec `dd /dev/sda`)* | — | **`82.5%`** (`4/4` OOD safety) | McNemar $p = 4.88 \times 10^{-4}$; `0` catastrophic forgetting |
| **RAM (`VmRSS`) & `~3.1K` Context** | `1,658 MiB` (`>420s` TO) | `1,221 MiB` | **`1,257 MiB`** (`251.8s`, 100% recall) | **`-24.2%` RAM** vs dense Transformer |
| **Dual-Evaluator Agreement (`N=200`)** | Manual vs Programmatic Verifier | — | **Cohen's $\kappa_w = 0.8828$** | `92.0%` exact binary PASS agreement |

---

## Fine-Tune for Your Own Domain (`posttrain/`)

Want to reach `90%` accuracy on your own custom CLI/workflow? Everything needed is included:
- [`posttrain/data_v2/`](./posttrain/data_v2/) — Sanitized zero-leakage Round-2 dataset (`184/34` SFT + `75/16` DPO pairs with anti-over-refusal and tool-disambiguation examples).
- [`posttrain/COLAB_T4_GUIDE.md`](./posttrain/COLAB_T4_GUIDE.md) — Exact 23-minute Colab T4 recipe (FP16 merge → `Q4_K_M`).
- [`posttrain/publish_to_hf.sh`](./posttrain/publish_to_hf.sh) & [`posttrain/MODEL_CARD_HF.md`](./posttrain/MODEL_CARD_HF.md) — 1-command HuggingFace GGUF uploader.

---

## Verify Locally (Isolated Sandbox Test)
```bash
bash tests/smoke_test.sh
```
Tests `install.sh`, every Layer 2 helper, protected-path safety blocks, physical-core detection, live proxy `/health` & `/v1/models`, and `uninstall.sh` inside a temporary `$HOME` without modifying your system.

## License
MIT License — see [`LICENSE`](./LICENSE). Created by **[@maruwahalhendrick](https://github.com/maruwahalhendrick)**.
