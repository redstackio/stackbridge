# SSH Host Provider

Use this provider for any machine reachable over SSH with an NVIDIA GPU and working drivers.

## Template

```bash
cp config/providers/ssh-host/ssh-host.env.example \
  config/providers/ssh-host/ssh-host.local.env
```

Key fields:

```bash
export STACKBRIDGE_HOST=YOUR-SSH-HOST
export STACKBRIDGE_SSH_USER=YOUR-SSH-USER
export STACKBRIDGE_SSH_KEY_PATH=$HOME/.ssh/YOUR_PRIVATE_KEY
export STACKBRIDGE_REMOTE_ROOT=/home/YOUR-SSH-USER/stackbridge
```

## Preflight

```bash
bin/ssh/check-remote-stack.sh \
  --env-file config/providers/ssh-host/ssh-host.local.env \
  --refresh-venv
```

## Training

```bash
bin/ssh/run-ssh-workflow.sh \
  --env-file config/providers/ssh-host/ssh-host.local.env \
  --config config/training/gemma4-e2b-3080-stacktest.json \
  --session stackbridge-stacktest
```

## Good Uses

- Validate SSH sync, bootstrap, and package pins.
- Run short stack tests before paying for larger cloud GPUs.
- Train smaller LoRA adapters on local NVIDIA hardware.
