#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Set up Git LFS tracking for StackBridge large artifacts.

Usage:
  scripts/setup-git-lfs.sh [--skip-install]

Options:
  --skip-install   Do not run `git lfs install`; only refresh tracking rules.
  -h, --help       Show this help.
EOF
}

SKIP_INSTALL=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-install)
      SKIP_INSTALL=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      exit 1
      ;;
  esac
done

if ! git rev-parse --show-toplevel >/dev/null 2>&1; then
  echo "Run this script from inside the StackBridge git repository." >&2
  exit 1
fi

if ! command -v git-lfs >/dev/null 2>&1 && ! git lfs version >/dev/null 2>&1; then
  echo "git-lfs is not installed. Install Git LFS, then rerun this script." >&2
  exit 1
fi

if [[ "$SKIP_INSTALL" != "1" ]]; then
  git lfs install
fi

git lfs track "*.jsonl"
git lfs track "*.gguf"
git lfs track "*.safetensors"
git lfs track "*.pt"
git lfs track "*.pth"
git lfs track "*.bin"
git lfs track "*.ckpt"
git lfs track "*.parquet"
git lfs track "*.arrow"

echo
echo "Git LFS tracking is configured in .gitattributes."
echo "Next:"
echo "  git add .gitattributes data/redstack-vault"
echo "  git lfs ls-files"
