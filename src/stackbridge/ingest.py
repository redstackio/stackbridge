from __future__ import annotations

import fnmatch
import hashlib
import json
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable

from .schema import SourceDocument

DEFAULT_INCLUDE_GLOBS = [
    "**/*.md",
    "**/*.txt",
    "**/*.json",
    "**/*.jsonl",
    "**/*.yaml",
    "**/*.yml",
    "**/*.csv",
]

DEFAULT_EXCLUDE_GLOBS = [
    "**/.git/**",
    "**/node_modules/**",
    "**/.venv/**",
    "**/venv/**",
    "**/__pycache__/**",
    "**/dist/**",
    "**/build/**",
]


@dataclass(frozen=True)
class ManifestResult:
    output_path: Path
    row_count: int


def _matches_any(path_text: str, patterns: Iterable[str]) -> bool:
    return any(fnmatch.fnmatch(path_text, pattern) for pattern in patterns)


def discover_files(
    source_root: Path,
    include_globs: list[str] | None = None,
    exclude_globs: list[str] | None = None,
) -> list[Path]:
    root = source_root.resolve()
    if not root.exists():
        raise FileNotFoundError(f"Source root not found: {root}")

    include_patterns = include_globs or list(DEFAULT_INCLUDE_GLOBS)
    exclude_patterns = exclude_globs or list(DEFAULT_EXCLUDE_GLOBS)
    candidates: list[Path] = []
    for path in root.rglob("*"):
        if not path.is_file():
            continue
        relative = path.relative_to(root).as_posix()
        anchored = f"**/{relative}"
        if not _matches_any(anchored, include_patterns):
            continue
        if _matches_any(anchored, exclude_patterns):
            continue
        candidates.append(path)
    return sorted(candidates)


def _read_file(path: Path, max_bytes_per_file: int) -> tuple[str, bool]:
    payload = path.read_bytes()
    truncated = len(payload) > max_bytes_per_file
    if truncated:
        payload = payload[:max_bytes_per_file]
    return payload.decode("utf-8", errors="ignore"), truncated


def build_source_document(source_root: Path, path: Path, max_bytes_per_file: int) -> SourceDocument:
    content, truncated = _read_file(path, max_bytes_per_file=max_bytes_per_file)
    payload = content.encode("utf-8", errors="ignore")
    return SourceDocument(
        absolute_path=str(path.resolve()),
        relative_path=path.resolve().relative_to(source_root.resolve()).as_posix(),
        sha256=hashlib.sha256(payload).hexdigest(),
        size_bytes=path.stat().st_size,
        truncated=truncated,
        content=content,
        metadata={"source_root": str(source_root.resolve())},
    )


def write_jsonl(rows: Iterable[dict], output_path: Path) -> int:
    output_path.parent.mkdir(parents=True, exist_ok=True)
    count = 0
    with output_path.open("w", encoding="utf-8") as handle:
        for row in rows:
            handle.write(json.dumps(row, ensure_ascii=True) + "\n")
            count += 1
    return count


def build_manifest(
    source_root: Path,
    output_path: Path,
    include_globs: list[str] | None = None,
    exclude_globs: list[str] | None = None,
    max_bytes_per_file: int = 256_000,
) -> ManifestResult:
    files = discover_files(
        source_root=source_root,
        include_globs=include_globs,
        exclude_globs=exclude_globs,
    )
    documents = (
        build_source_document(source_root=source_root, path=path, max_bytes_per_file=max_bytes_per_file).to_row()
        for path in files
    )
    row_count = write_jsonl(documents, output_path)
    return ManifestResult(output_path=output_path.resolve(), row_count=row_count)
