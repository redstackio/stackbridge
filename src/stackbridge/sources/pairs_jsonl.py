from __future__ import annotations

import json
from pathlib import Path
from typing import Iterable

from stackbridge.config import resolve_path
from stackbridge.schema import IntermediateExample


class PairsJsonlAdapter:
    def build_examples(
        self,
        adapter_config: dict,
        *,
        config_dir: Path,
    ) -> Iterable[IntermediateExample]:
        input_path = resolve_path(config_dir, adapter_config["input_path"])
        assert input_path is not None

        user_field = adapter_config.get("user_field", "user")
        assistant_field = adapter_config.get("assistant_field", "assistant")
        system_field = adapter_config.get("system_field", "system")
        metadata_fields = adapter_config.get("metadata_fields", [])

        with input_path.open("r", encoding="utf-8") as handle:
            for index, line in enumerate(handle, start=1):
                if not line.strip():
                    continue
                payload = json.loads(line)
                metadata = {field: payload.get(field) for field in metadata_fields}
                metadata.update(
                    {
                        "source_type": adapter_config.get("source_type", "pairs_jsonl"),
                        "source_path": str(input_path),
                        "source_row": index,
                    }
                )
                yield IntermediateExample(
                    user=payload[user_field],
                    assistant=payload[assistant_field],
                    system=payload.get(system_field),
                    metadata=metadata,
                )
