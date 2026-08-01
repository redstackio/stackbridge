# SSH Orchestration

StackBridge runs remote training over plain SSH. It does not require a provider SDK, long-running control plane, or custom agent.

## Remote Stages

1. Provision a GPU VM or choose an SSH-reachable GPU host.
2. Wait for SSH.
3. Sync the StackBridge checkout to the remote host.
4. Bootstrap `.venv` and Python dependencies.
5. Start training in `tmux`.
6. Optionally export GGUF after training.
7. Pull adapters, GGUF exports, and logs back locally.

## Commands

- `bin/ssh/sync-workspace.sh`
  Rsync the checkout to the remote root.
- `bin/ssh/bootstrap-ubuntu-gpu.sh`
  Install host packages, create `.venv`, and install `requirements.txt`.
- `bin/ssh/check-remote-stack.sh`
  Sync, bootstrap, and inspect CUDA/package readiness.
- `bin/ssh/run-workflow.sh`
  Provider-neutral end-to-end launcher.
- `bin/ssh/run-lambda-workflow.sh`
  Lambda defaults around `run-workflow.sh`.
- `bin/ssh/run-ssh-workflow.sh`
  Generic SSH defaults around `run-workflow.sh`.
- `bin/ssh/pull-artifacts.sh`
  Pull adapter, GGUF, and log outputs.
- `bin/ssh/export-remote-ggufs.sh`
  Export GGUF quantizations on an already-synced remote host.

## Remote Root

Default:

```text
/home/<ssh-user>/stackbridge
```

Override with:

```bash
export STACKBRIDGE_REMOTE_ROOT=/some/remote/path/stackbridge
```

## Path Stability

The remote checkout mirrors the local checkout. That means:

- `config/training/*.json` resolves paths the same way locally and remotely.
- `data/` contains datasets copied to the remote host.
- `artifacts/` contains generated logs, adapters, pulls, and GGUF exports.
- `.venv/` is created remotely and excluded from sync.
