from __future__ import annotations

from pathlib import Path
from typing import Iterable, Protocol

from stackbridge.schema import ChatExample, IntermediateExample


class ExampleAdapter(Protocol):
    def build_examples(
        self,
        adapter_config: dict,
        *,
        config_dir: Path,
    ) -> Iterable[ChatExample | IntermediateExample]:
        ...
