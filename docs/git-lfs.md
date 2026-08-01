# Git LFS

StackBridge uses Git LFS for large datasets and model artifacts.

Tracked patterns are defined in `.gitattributes`:

- `*.jsonl`
- `*.gguf`
- `*.safetensors`
- `*.pt`
- `*.pth`
- `*.bin`
- `*.ckpt`
- `*.parquet`
- `*.arrow`

## Setup

Run this once per clone:

```bash
scripts/setup-git-lfs.sh
```

Then verify tracked files:

```bash
git lfs ls-files
```

## Intentional Artifacts

The `data/` directory is for datasets that belong in the repository. The `artifacts/` directory is ignored by default because it contains transient training outputs, logs, and pulls.

When you intentionally want to publish a generated model artifact, either move it into a tracked release directory or add it explicitly with `git add -f`. Git LFS will handle the large-file storage because the extension patterns are already tracked.
