# CoreWeave Provider

CoreWeave is not implemented as a first-class lifecycle provider yet.

Use the generic SSH host flow once you have:

- a running CoreWeave instance
- SSH access
- a CUDA-ready image
- enough disk for the dataset, checkpoints, and GGUF exports

Start from:

```bash
cp config/providers/ssh-host/ssh-host.env.example \
  config/providers/ssh-host/coreweave.local.env
```

Then run:

```bash
bin/ssh/check-remote-stack.sh \
  --env-file config/providers/ssh-host/coreweave.local.env \
  --refresh-venv
```
