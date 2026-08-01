# Lambda Cloud SSH Runbook

This workflow assumes you launch the Lambda Cloud VM manually, then hand the running CUDA host to StackBridge over SSH.

## Prerequisites

- Lambda Cloud instance with a CUDA-ready image
- Your SSH public key registered in Lambda Cloud
- Public IP for the instance
- Optional Lambda filesystem for persistent checkpoints

## Env File

```bash
cp config/providers/lambda/lambda.env.example \
  config/providers/lambda/lambda.local.env
```

Minimum fields:

```bash
export STACKBRIDGE_HOST=PUBLIC_IP
export STACKBRIDGE_SSH_USER=ubuntu
export STACKBRIDGE_SSH_KEY_PATH=$HOME/.ssh/YOUR_LAMBDA_PRIVATE_KEY
export STACKBRIDGE_REMOTE_ROOT=/home/ubuntu/stackbridge
```

If using a Lambda filesystem:

```bash
export STACKBRIDGE_REMOTE_ROOT=/lambda/nfs/YOUR-FILESYSTEM/stackbridge
```

## Preflight

```bash
bin/ssh/check-remote-stack.sh \
  --env-file config/providers/lambda/lambda.local.env \
  --refresh-venv
```

Confirm that CUDA is visible and that `torch`, `transformers`, `trl`, `unsloth`, and `xformers` import correctly.

## Launch Training

```bash
bin/ssh/run-lambda-workflow.sh \
  --env-file config/providers/lambda/lambda.local.env \
  --config config/training/gemma4-26b-a4b.run.json \
  --session stackbridge-lambda-gemma4 \
  --export-gguf \
  --quant q4_k_m
```

The launcher waits for SSH, syncs the checkout, bootstraps `.venv`, and starts training in `tmux`.

## Monitor

```bash
ssh -tt -i ~/.ssh/YOUR_LAMBDA_PRIVATE_KEY ubuntu@PUBLIC_IP \
  'tmux attach -t stackbridge-lambda-gemma4'
```

```bash
ssh -i ~/.ssh/YOUR_LAMBDA_PRIVATE_KEY ubuntu@PUBLIC_IP \
  'tail -f /home/ubuntu/stackbridge/artifacts/logs/gemma4-26b-a4b-lora-20260419-r1/train.log'
```

## Pull Artifacts

```bash
bin/ssh/pull-artifacts.sh \
  --env-file config/providers/lambda/lambda.local.env \
  --config config/training/gemma4-26b-a4b.run.json \
  --quant q4_k_m
```

This pulls the adapter directory, matching GGUF directory if present, and run logs.

## Cleanup

Pull artifacts first, verify the local adapter directory exists, then terminate the VM in the Lambda Cloud UI.
