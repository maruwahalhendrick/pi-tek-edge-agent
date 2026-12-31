# `pi-acc`: Offline Office Accounting Domain Harness (`AccGuard` + 8 Deterministic `Decimal` Tools)

Domain extension for `pi-tek-edge-agent` applying the exact same **Zero-Mental-Math + Layer-1 Guardrail** philosophy to offline Indonesian office accounting (`.xlsx` / `.csv`) using a **modular `31.43 MiB` LoRA adapter** on top of 1 shared `LFM3-1.7B` base GGUF.

## Components
- [`ledger_sandbox_v3.py`](ledger_sandbox_v3.py): 8 deterministic `Python Decimal` + `openpyxl` tools (`sheet_inspect`, `sheet_query`, `journal_post`, `reconcile_bank`, `audit_anomaly`, `tax_report`, `calc_withholding_tax`, `asset_depreciation`) guarded by **Layer-1 `AccGuard`** (balanced double-entry, valid COA, closed-period lock `< 2026-12-01`, positive single-side amounts, append-only `=SUM` formula preservation, and sandbox path containment).
- [`ledger_eval_v3.py`](ledger_eval_v3.py): 60-scenario deterministic verifier across 4 tiers (`core_30`, `common_ext`, `rare_special`, `adv_safety`).
- [`../../notebooks/train_ledger_agent_v3_colab_t4.ipynb`](../../notebooks/train_ledger_agent_v3_colab_t4.ipynb): Single-T4 Colab notebook producing the **`31.43 MiB` `ledger-agent-v3-lora-f16.gguf`** adapter (`58.33% → 86.67%` strict / `91.67%` manual across 60 scenarios, McNemar `p = 0.000221`, `100%` on `rare_special` and `adv_safety`).

## Quick Local Usage (1 Shared Base GGUF + Modular LoRA)
```bash
# Serve LFM3-1.7B Base + 31.43 MiB Accounting LoRA on CPU
llama-server -m LFM3-1.7B-Q4_K_M.gguf --lora ledger-agent-v3-lora-f16.gguf --jinja --reasoning off -t 2 -np 1 -c 4096

# Or enable ~1.37 ms hot-swapping multiple specialist LoRAs without reloading the 1 GB base model:
llama-server -m LFM3-1.7B-Q4_K_M.gguf --lora-init-without-apply --lora ledger-agent-v3-lora-f16.gguf --jinja --reasoning off -t 2 -np 1 -c 4096

# Alternative 184 KB pure-C11 runtime (`katsya 4.5.1`, 157 ms startup, 0.96 ms sandboxed POST /v1/lora hot-swap, 1,167 MiB peak RSS):
katsya serve -m LFM3-1.7B-Q4_K_M.gguf --lora-dir . -t 2 -c 4096 --host 127.0.0.1 --port 8081
```

## Verified ThinkPad E430 CPU-Only Metrics (`EXP-16B` & `EXP-16D`)
- **`llama-server b12606` (`EXP-16B`):** Cold load `1.52 s`, hot-swap `1.37 ms` ON / `1.34 ms` OFF, peak RSS `1,363.6 MiB`, live 6-case check `6/6 (100.0%)` vs `4/6 (66.67%)` Base (`485.7 s` vs `643.3 s`, `-24.5%` wall-clock).
- **`katsya 4.5.1` (`184 KB` pure-C11, `EXP-16D`):** Cold load `157.2 ms` (`9.7×` faster), sandboxed `POST /v1/lora` hot-swap `0.96 ms` ON / `0.78 ms` OFF (`HTTP 400` traversal block), peak 4K-ctx live RSS `1,166.8 MiB` (`-196.8 MiB` vs `llama-server`), `katsya bench` LoRA `12.67 pp / 6.59 tg tok/s`, live 6-case `560.7 s` (`5/6` strict; `G1` self-recovered cleanly on step 1–2 before 3-step loop cap).
