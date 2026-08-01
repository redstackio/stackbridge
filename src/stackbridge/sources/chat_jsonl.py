from __future__ import annotations

import json
from pathlib import Path
from typing import Iterable

from stackbridge.config import resolve_path
from stackbridge.schema import ChatExample, Message


class ChatJsonlAdapter:
    def build_examples(
        self,
        adapter_config: dict,
        *,
        config_dir: Path,
    ) -> Iterable[ChatExample]:
        input_path = resolve_path(config_dir, adapter_config["input_path"])
        assert input_path is not None

        with input_path.open("r", encoding="utf-8") as handle:
            for index, line in enumerate(handle, start=1):
                if not line.strip():
                    continue
                payload = json.loads(line)
                messages = payload.get("conversations") or payload.get("messages")
                if not messages:
                    raise ValueError(f"Row {index} in {input_path} is missing conversations/messages")
                normalized = [
                    Message(role=message["role"], content=message["content"])
                    for message in messages
                ]
                yield ChatExample(
                    conversations=normalized,
                    metadata={
                        "source_type": adapter_config.get("source_type", "chat_jsonl"),
                        "source_path": str(input_path),
                        "source_row": index,
                    },
                )
