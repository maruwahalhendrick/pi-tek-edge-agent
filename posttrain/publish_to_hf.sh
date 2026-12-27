#!/usr/bin/env bash
set -euo pipefail

# 1-command uploader for publishing LFM3-1.7B-pi-tek-v2-Q4_K_M.gguf + sanitized data_v2 to HuggingFace.
# Prerequisite: pip install huggingface_hub && huggingface-cli login (or hf auth login)

HF_USER="${1:-maruwahalhendrick}"
REPO_ID="${HF_USER}/LFM3-1.7B-pi-tek-v2-GGUF"
MODEL_FILE="${PI_TEK_MODEL:-$HOME/models/lfm3-1.7b-pi-tek/LFM3-1.7B-pi-tek-v2-Q4_K_M.gguf}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

if [ ! -f "$MODEL_FILE" ]; then
    echo "ERROR: GGUF model not found at $MODEL_FILE" >&2
    echo "Set PI_TEK_MODEL=/path/to/LFM3-1.7B-pi-tek-v2-Q4_K_M.gguf and retry." >&2
    exit 1
fi

python3 - "$REPO_ID" "$MODEL_FILE" "$SCRIPT_DIR" <<'PY'
import sys
from pathlib import Path
from huggingface_hub import HfApi

repo_id, model_file, script_dir = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
api = HfApi()
api.create_repo(repo_id=repo_id, repo_type="model", exist_ok=True)
api.upload_file(path_or_fileobj=str(script_dir / "MODEL_CARD_HF.md"), path_in_repo="README.md", repo_id=repo_id)
api.upload_file(path_or_fileobj=str(model_file), path_in_repo=model_file.name, repo_id=repo_id)
api.upload_folder(folder_path=str(script_dir / "data_v2"), path_in_repo="dataset_v2", repo_id=repo_id)
print(f"Published cleanly to: https://huggingface.co/{repo_id}")
PY
