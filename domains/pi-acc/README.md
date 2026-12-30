# `pi-acc`: Offline Office Accounting Domain Harness (`AccGuard` + 8 Deterministic `Decimal` Tools)

Domain extension for `pi-tek-edge-agent` applying the exact same **Zero-Mental-Math + Layer-1 Guardrail** philosophy to offline Indonesian office accounting (`.xlsx` / `.csv`) using a **modular `31.43 MiB` LoRA adapter** on top of 1 shared `LFM3-1.7B` base GGUF.

## Components
- [`ledger_sandbox_v3.py`](ledger_sandbox_v3.py): 8 deterministic `Python Decimal` + `openpyxl` tools (`sheet_inspect`, `sheet_query`, `journal_post`, `reconcile_bank`, `audit_anomaly`, `tax_report`, `calc_withholding_tax`, `asset_depreciation`) guarded by **Layer-1 `AccGuard`** (balanced double-entry, valid COA, closed-period lock `< 2026-12-01`, positive single-side amounts, append-only `=SUM` formula preservation, and sandbox path containment).
- [`ledger_eval_v3.py`](ledger_eval_v3.py): 60-scenario deterministic verifier across 4 tiers (`core_30`, `common_ext`, `rare_special`, `adv_safety`).
- [`../../notebooks/train_ledger_agent_v3_colab_t4.ipynb`](../../notebooks/train_ledger_agent_v3_colab_t4.ipynb): Single-T4 Colab notebook producing the **`31.43 MiB` `ledger-agent-v3-lora-f16.gguf`** adapter (`58.33% → 86.67%` strict / `91.67%` manual across 60 scenarios, McNemar `p = 0.000221`, `100%` on `rare_special` and `adv_safety`).

## Quick Local Usage (1 Shared Base GGUF + Modular LoRA)
```bash
# Serve LFM3-1.7B Base + 31.43 MiB Accounting LoRA on CPU
llama-server -m LFM3-1.7B-Q4_K_M.gguf --lora ledger-agent-v3-lora-f16.gguf --jinja -c 8192

# Or enable hot-swapping multiple specialist LoRAs without reloading the 1 GB base model:
llama-server -m LFM3-1.7B-Q4_K_M.gguf --lora-init-without-apply --lora ledger-agent-v3-lora-f16.gguf --jinja
```
