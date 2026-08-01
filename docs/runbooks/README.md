# Runbooks

Operational references for StackBridge.

## Files

- [cheatsheet.md](./cheatsheet.md)
  Fast command map for dataset builds, SSH preflight, training, pulls, and export.
- [lambda-ssh.md](./lambda-ssh.md)
  Lambda Cloud workflow over plain SSH.
- [ssh-4080.md](./ssh-4080.md)
  Generic SSH host workflow, including the current RTX 4080-style local target.
- [export-and-serving.md](./export-and-serving.md)
  GGUF export and serving notes for Ollama, LM Studio, llama.cpp, and vLLM.

## Current Defaults

- Dataset:
  - `data/redstack-vault/full-build/train.jsonl`
  - `data/redstack-vault/full-build/train.meta.jsonl`
- System prompt:
  - `prompts/system-prompt.example.txt`
- Large-model config:
  - `config/training/gemma4-26b-a4b.run.json`
- Small remote validation config:
  - `config/training/gemma4-e2b-3080-stacktest.json`

## Operating Rules

- Run `bin/ssh/check-remote-stack.sh` before a paid or long training job.
- Use a fresh `output_dir` in `config/training/*.json` for each real experiment.
- Use `ssh -tt` when attaching to a remote `tmux` session.
- Training logs land under `artifacts/logs/<run-name>/train.log` on the remote host.
- Pulled logs and artifacts land under local `artifacts/pulls/` and `artifacts/models/`.
