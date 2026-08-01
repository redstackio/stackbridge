# Architecture

StackBridge has three layers:

1. `src/stackbridge/`
   Python package for ingesting files, building ChatML datasets, applying sanitizers, training LoRA adapters, and exporting models.

2. `bin/`
   Stable command entrypoints. `bin/stackbridge-*` commands run locally or on the remote host. `bin/ssh/*` commands handle SSH orchestration.

3. `config/`
   JSON and env templates. Dataset configs live in `config/datasets/`, training configs in `config/training/`, and provider env files in `config/providers/`.

## Data Flow

```text
redstack-vault/
  -> bin/stackbridge-ingest-tree
  -> data/redstack-vault/<run-id>/source_manifest.jsonl
  -> stackbridge.adapters.redstack_vault
  -> stackbridge.sanitizers.*
  -> data/redstack-vault/<run-id>/train.jsonl
  -> bin/stackbridge-train-lora
  -> artifacts/models/<run-name>/
  -> bin/stackbridge-export-gguf
  -> artifacts/models/<run-name>_<quant>_gguf/
```

## Remote Flow

```text
local checkout
  -> bin/ssh/sync-workspace.sh
  -> remote checkout
  -> bin/ssh/bootstrap-ubuntu-gpu.sh
  -> remote .venv
  -> bin/ssh/remote-train-entrypoint.sh
  -> tmux session
  -> artifacts/logs/<run-name>/train.log
```

The remote host mirrors the local checkout structure. This keeps all config paths stable: a config under `config/training/` resolves relative paths the same way locally and remotely.

## Naming Rules

- Product name: `StackBridge`
- Python package: `stackbridge`
- CLI prefix: `stackbridge-`
- SSH orchestration: `bin/ssh/*.sh`
- Provider env vars: `STACKBRIDGE_*`
- Datasets intended for source control: `data/`
- Generated model/log/pull output: `artifacts/`

The scripts still accept legacy `REMOTE_GPU_*` provider variables as a compatibility fallback.
