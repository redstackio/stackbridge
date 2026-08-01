# Cheatsheet

## Git LFS

```bash
scripts/setup-git-lfs.sh
git lfs ls-files
```

## Dataset Build

Generate a fresh Redstack Vault source manifest:

```bash
bin/stackbridge-redstack-dataset \
  --mode manifest \
  --vault-root /path/to/redstack-vault \
  --run-id "$(date -u +%Y%m%dT%H%M%SZ)"
```

Build the cleaned training dataset from an existing manifest:

```bash
bin/stackbridge-redstack-dataset \
  --vault-root /path/to/redstack-vault \
  --manifest-path data/redstack-vault/20260418T223035Z/source_manifest.jsonl \
  --run-id full-build
```

Current included dataset:

```text
data/redstack-vault/full-build/train.jsonl
```

## Local Dataset Builder

```bash
.venv/bin/python bin/stackbridge-build-dataset \
  --config config/datasets/chat-jsonl.example.json
```

## Provider Env Files

Lambda Cloud:

```bash
cp config/providers/lambda/lambda.env.example \
  config/providers/lambda/lambda.local.env
```

Generic SSH host:

```bash
cp config/providers/ssh-host/ssh-host.env.example \
  config/providers/ssh-host/ssh-host.local.env
```

## Stack Inspection

```bash
bin/ssh/check-remote-stack.sh \
  --env-file config/providers/ssh-host/ssh-host.local.env \
  --refresh-venv
```

With Flash Attention install attempt:

```bash
bin/ssh/check-remote-stack.sh \
  --env-file config/providers/ssh-host/ssh-host.local.env \
  --refresh-venv \
  --install-flash-attn
```

## Launch Remote Training

Lambda Cloud:

```bash
bin/ssh/run-lambda-workflow.sh \
  --env-file config/providers/lambda/lambda.local.env \
  --config config/training/gemma4-26b-a4b.run.json \
  --session stackbridge-lambda-gemma4 \
  --export-gguf \
  --quant q4_k_m
```

Generic SSH host:

```bash
bin/ssh/run-ssh-workflow.sh \
  --env-file config/providers/ssh-host/ssh-host.local.env \
  --config config/training/gemma4-e2b-3080-stacktest.json \
  --session stackbridge-stacktest
```

## Monitor Runs

Attach to a remote tmux session:

```bash
ssh -tt -i ~/.ssh/YOUR_KEY USER@HOST 'tmux attach -t SESSION_NAME'
```

Tail the training log:

```bash
ssh -i ~/.ssh/YOUR_KEY USER@HOST \
  'tail -f /path/to/stackbridge/artifacts/logs/RUN_NAME/train.log'
```

List sessions:

```bash
ssh -i ~/.ssh/YOUR_KEY USER@HOST 'tmux ls'
```

## Pull Results Back

```bash
bin/ssh/pull-artifacts.sh \
  --env-file config/providers/ssh-host/ssh-host.local.env \
  --config config/training/gemma4-e2b-3080-stacktest.json \
  --quant q4_k_m
```

## Export GGUF

```bash
.venv/bin/python bin/stackbridge-export-gguf \
  artifacts/models/RUN_NAME \
  --quant q4_k_m \
  --system-prompt-file prompts/system-prompt.example.txt \
  --no-ollama
```

Register in Ollama:

```bash
.venv/bin/python bin/stackbridge-export-gguf \
  artifacts/models/RUN_NAME \
  --quant q4_k_m \
  --ollama-name zerostack-model
```

## Serve

Ollama:

```bash
ollama create zerostack-model -f Modelfile
ollama run zerostack-model
```

LM Studio:

```bash
lms import /path/to/model.gguf --copy
```

vLLM with base model plus LoRA adapter:

```bash
vllm serve google/gemma-4-E2B-it \
  --enable-lora \
  --max-lora-rank 16 \
  --lora-modules zerostack=artifacts/models/RUN_NAME
```
