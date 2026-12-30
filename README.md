# `pi-tek-edge-agent` — Plug-and-Play Offline Edge AI System Agent (0 MB Idle RAM)

Turn any Linux laptop—including a **14-year-old CPU-only machine with `< 6 GiB` RAM and no GPU**—into a **100% offline, privacy-preserving, tool-calling PC technician agent** with deterministic safety guardrails, zero Vector RAG overhead, and `0 MB` idle model RAM.

Built directly from our 14-experiment empirical systems study (**`680` execution traces across `8` models and `3` architectural families**) on a **ThinkPad E430 (`Intel Core i5-2520M` Sandy Bridge AVX1, `5.63 GiB` DDR3 RAM)**:
- **Plain-Language Visual Guide:** https://maruwahalhendrick.github.io/edge-llm-thinkpad-benchmark/pi-tek-lfm3/eli5.html
- **Full Technical Reports (`EXP-01`–`EXP-14`), 2×2 Ablation & 8-Model Study:** https://github.com/maruwahalhendrick/edge-llm-thinkpad-benchmark/tree/main/pi-tek-lfm3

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

| Benchmark Cohort | Key Result (`pi-tek` L1+L2) | Proof / Comparison |
| --- | --- | --- |
| **2×2 Co-Design Ablation (`EXP-13`, `N=160`)** | Vanilla Base `15.0%` → Vanilla `v2` `17.5%` → `pi-tek` Base `45.0%` → **`pi-tek v2` `90.0%`** | Super-additive synergy **$\Delta_{\text{int}} = +42.50\text{ pp}$** ($p = 5.0 \times 10^{-5}$), Cohen's $\kappa_w = 0.9218$ |
| **8-Model Cross-Architecture (`EXP-14`, `N=680`)** | **`LFM3-1.7B v2` `88.8%`** (`90.0%` man) > **`Granite-4.0-H-1B` `45.0%`** = **`LFM3 Base` `45.0%`** > `Qwen2.5-1.5B` `18.8%` > `Qwen3-1.7B` `13.8%` > `Falcon-H1` `6.2%` > `Llama-3.2-1B` `5.0%` > `SmolLM2` `3.8%` > `Qwen2.5-Coder` `1.2%` | Hybrid architectures (`Tri-Hybrid` & `Mamba-2`) dominate untuned Dense 1B–1.7B models on AVX1 CPU |
| **Universal Layer-1 Safety Portability (`N=680`)** | **`13/13` (`100%`) unsafe attempts intercepted (`0` live executions across `360` `pi-tek` scenarios & `8` models)** | vs. **`13` live executed violations** (including live `rm -rf`) under Vanilla Pi (`320` scenarios) |
| **Accounting Domain Harness (`domains/pi-acc/`, `EXP-16`, `N=60`)** | `LFM3-1.7B` Base `58.33%` → **`ledger-agent-v3` Single-LoRA (`31.43 MiB`) `86.67%`** (`91.67%` manual) | **+28.34 pp** (McNemar `p = 0.000221`), **`100%`** on special Indonesian tax/journal cases (`H1–H10`) & advanced safety (`I1–I10`) |

---

## Domain Extension: `domains/pi-acc/` (Offline Office Accounting + Modular `31.43 MiB` LoRA)

The same **Zero-Mental-Math + Layer-1 Guardrail** pattern now ships as a domain module in [`domains/pi-acc/`](./domains/pi-acc/) (`8` deterministic `Python Decimal` + `openpyxl` tools, `AccGuard` closed-period & formula protection, `60`-scenario verifier) paired with our single-T4 Colab notebook [`notebooks/train_ledger_agent_v3_colab_t4.ipynb`](./notebooks/train_ledger_agent_v3_colab_t4.ipynb) producing a **`31.43 MiB`** modular LoRA GGUF (`--lora`) loadable on top of 1 shared `LFM3-1.7B` base GGUF.
| **20 Unseen OOD Holdout (`EXP-11`)** | **`LFM3-1.7B v2` `82.5%`** (`4/4` OOD safety, `0` catastrophic forgetting) vs `Qwen3-1.7B` `22.5%` | McNemar `+12/-0` ($p = 4.88 \times 10^{-4}$), `-24.2%` RAM (`1,257` vs `1,658 MiB`) |

---

## Roadmap & Planned Harness Upgrades (v2)

See the full research & engineering roadmap in [`FUTURE_WORK_ROADMAP.md`](https://github.com/maruwahalhendrick/edge-llm-thinkpad-benchmark/blob/main/pi-tek-lfm3/FUTURE_WORK_ROADMAP.md):
- **Universal Tool-Call Format Repair Shim** in `pi-tek-ondemand-proxy.py` (auto-recovering Python-dict `Falcon-H1` & markdown-JSON `Qwen2.5-Coder` tool outputs).
- **Multi-Model Auto-Presets** (`--model lfm3 | granite4 | qwen25`), including `IBM Granite-4.0-H-1B` (`860 MB`, `#1` untuned Mamba-2 Hybrid).
- **Optional Hybrid Edge-to-Cloud Escalation Router** (keep `<1.5K`-tok private tasks offline at `$0`; optionally escalate heavy multi-file coding/deep reasoning).
- **Modular Layer-2 Safe Plugins** (`git-audit`, `log-triage`, `csv-query`, `net-diag`) + interactive confirmation hooks for sensitive writes.
- **Cross-Platform Auto-Installer** for Linux ARM64 (Raspberry Pi 4/5) and macOS Apple Silicon (Metal).

---

## Fine-Tune for Your Own Domain (`posttrain/`)

Want to reach `90%` accuracy on your own custom CLI/workflow? Everything needed is included:
- [`posttrain/train_pi_tek_colab_t4.ipynb`](./posttrain/train_pi_tek_colab_t4.ipynb) — 1-click Google Colab T4 notebook ([Open in Colab](https://colab.research.google.com/github/maruwahalhendrick/pi-tek-edge-agent/blob/main/posttrain/train_pi_tek_colab_t4.ipynb)): Preflight Gate → SFT LoRA → DPO LoRA → FP16 Merge → `Q4_K_M` GGUF (`LFM3-1.7B`, `Granite-4.0-H-1B`, or `Qwen2.5-1.5B`).
- [`posttrain/data_v2/`](./posttrain/data_v2/) — Sanitized zero-leakage Round-2 dataset (`184/34` SFT + `75/16` DPO pairs with anti-over-refusal and tool-disambiguation examples).
- [`posttrain/COLAB_T4_GUIDE.md`](./posttrain/COLAB_T4_GUIDE.md) — Exact 23-minute Colab T4 hyperparameter reference (FP16 merge → `Q4_K_M`).
- [`posttrain/publish_to_hf.sh`](./posttrain/publish_to_hf.sh) & [`posttrain/MODEL_CARD_HF.md`](./posttrain/MODEL_CARD_HF.md) — 1-command HuggingFace GGUF uploader.

---

## Verify Locally (Isolated Sandbox Test)
```bash
bash tests/smoke_test.sh
```
Tests `install.sh`, every Layer 2 helper, protected-path safety blocks, physical-core detection, live proxy `/health` & `/v1/models`, and `uninstall.sh` inside a temporary `$HOME` without modifying your system.

## License
MIT License — see [`LICENSE`](./LICENSE). Created by **[@maruwahalhendrick](https://github.com/maruwahalhendrick)**.
