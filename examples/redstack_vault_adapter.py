from __future__ import annotations

from pathlib import Path
from typing import Iterable

from stackbridge.ingest import discover_files
from stackbridge.schema import IntermediateExample


class RedstackVaultAdapter:
    """
    Placeholder adapter for the future redstack-vault translator.

    Replace the body of `build_examples` once the vault path and layout are known.
    The output contract is simple:

    - return `IntermediateExample` for prompt/response pairs
    - or return `ChatExample` if the source already has full message history
    - let the configured sanitizer pipeline redact and normalize content before write-out
    """

    def build_examples(
        self,
        adapter_config: dict,
        *,
        config_dir: Path,
    ) -> Iterable[IntermediateExample]:
        vault_root = Path(adapter_config["vault_root"]).resolve()
        include_globs = adapter_config.get("include_globs")
        exclude_globs = adapter_config.get("exclude_globs")

        candidate_files = discover_files(
            source_root=vault_root,
            include_globs=include_globs,
            exclude_globs=exclude_globs,
        )

        raise NotImplementedError(
            "RedstackVaultAdapter is still a stub. "
            f"Found {len(candidate_files)} candidate files under {vault_root}. "
            "Once the vault location and schema are available, replace this method "
            "with logic that extracts useful records and yields IntermediateExample objects."
        )
