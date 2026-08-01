# Lambda Cloud Provider

StackBridge treats Lambda Cloud as an SSH target. You launch and terminate the VM in Lambda Cloud, then StackBridge handles sync, bootstrap, training, export, and pull.

## Template

```bash
cp config/providers/lambda/lambda.env.example \
  config/providers/lambda/lambda.local.env
```

Key fields:

```bash
export STACKBRIDGE_HOST=PUBLIC_IP
export STACKBRIDGE_SSH_USER=ubuntu
export STACKBRIDGE_SSH_KEY_PATH=$HOME/.ssh/YOUR_LAMBDA_PRIVATE_KEY
export STACKBRIDGE_REMOTE_ROOT=/home/ubuntu/stackbridge
export STACKBRIDGE_INSTALL_GUEST_AGENT=1
```

For a Lambda filesystem:

```bash
export STACKBRIDGE_REMOTE_ROOT=/lambda/nfs/YOUR-FILESYSTEM/stackbridge
```

## Run

```bash
bin/ssh/check-remote-stack.sh \
  --env-file config/providers/lambda/lambda.local.env \
  --refresh-venv
```

```bash
bin/ssh/run-lambda-workflow.sh \
  --env-file config/providers/lambda/lambda.local.env \
  --config config/training/gemma4-26b-a4b.run.json \
  --session stackbridge-lambda-gemma4 \
  --export-gguf \
  --quant q4_k_m
```

## Current Boundary

StackBridge does not currently create or terminate Lambda instances through the API. VM lifecycle stays in the Lambda Cloud UI.
