# Dataset And Training Pipeline

The StackBridge Python package lives in `src/stackbridge/`. It provides dataset ingestion, dataset building, sanitization, LoRA/SFT training, and GGUF export support.

## Commands

- `bin/stackbridge-ingest-tree`
  Walk a source tree and write a JSONL file manifest.
- `bin/stackbridge-build-dataset`
  Build a ChatML dataset from a JSON config.
- `bin/stackbridge-redstack-dataset`
  Convenience wrapper for Redstack Vault ingestion and dataset generation.
- `bin/stackbridge-train-lora`
  Train a LoRA adapter from a config file.
- `bin/stackbridge-export-gguf`
  Export a trained adapter to GGUF and optionally register it with Ollama.
- `bin/stackbridge-inspect-stack`
  Print CUDA and package diagnostics.

## Redstack Vault Dataset

Build a manifest:

```bash
bin/stackbridge-redstack-dataset \
  --mode manifest \
  --vault-root /path/to/redstack-vault
```

Build a dataset:

```bash
bin/stackbridge-redstack-dataset \
  --vault-root /path/to/redstack-vault \
  --run-id full-build
```

The included dataset lives at:

```text
data/redstack-vault/full-build/train.jsonl
data/redstack-vault/full-build/train.meta.jsonl
```

## Config-Driven Training

Training configs live under `config/training/`. Relative paths are resolved from the config file location.

Example:

```bash
.venv/bin/python bin/stackbridge-train-lora \
  --config config/training/gemma4-e2b-3080-stacktest.json
```

Typical outputs:

```text
artifacts/models/<run-name>/
artifacts/models/<run-name>_q4_k_m_gguf/
```

## Sanitizers

Dataset configs can define a sanitizer pipeline. Built-ins include:

- `stackbridge.sanitizers.builtin:ObsidianLinkSanitizer`
- `stackbridge.sanitizers.builtin:SecurityRedactionSanitizer`
- `stackbridge.sanitizers.builtin:RegexReplacementSanitizer`
- `stackbridge.sanitizers.builtin:WhitespaceNormalizerSanitizer`

Sanitizers run after adapter extraction and before dataset JSONL is written.
