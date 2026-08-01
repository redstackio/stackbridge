from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

VALID_ROLES = {"system", "user", "assistant"}


@dataclass(frozen=True)
class Message:
    role: str
    content: str

    def __post_init__(self) -> None:
        if self.role not in VALID_ROLES:
            raise ValueError(f"Unsupported role: {self.role}")
        if not isinstance(self.content, str) or not self.content.strip():
            raise ValueError("Message content must be a non-empty string")

    def to_dict(self) -> dict[str, str]:
        return {"role": self.role, "content": self.content}


@dataclass
class IntermediateExample:
    user: str
    assistant: str
    system: str | None = None
    metadata: dict[str, Any] = field(default_factory=dict)

    def __post_init__(self) -> None:
        if not self.user.strip():
            raise ValueError("IntermediateExample.user must not be empty")
        if not self.assistant.strip():
            raise ValueError("IntermediateExample.assistant must not be empty")


@dataclass
class ChatExample:
    conversations: list[Message]
    metadata: dict[str, Any] = field(default_factory=dict)

    def __post_init__(self) -> None:
        if len(self.conversations) < 2:
            raise ValueError("ChatExample must contain at least two messages")
        if self.conversations[-1].role != "assistant":
            raise ValueError("ChatExample must end with an assistant message")

    def to_dataset_row(self) -> dict[str, Any]:
        return {"conversations": [message.to_dict() for message in self.conversations]}

    def to_metadata_row(self) -> dict[str, Any]:
        return dict(self.metadata)


@dataclass
class SourceDocument:
    absolute_path: str
    relative_path: str
    sha256: str
    size_bytes: int
    truncated: bool
    content: str
    metadata: dict[str, Any] = field(default_factory=dict)

    def to_row(self) -> dict[str, Any]:
        return {
            "absolute_path": self.absolute_path,
            "relative_path": self.relative_path,
            "sha256": self.sha256,
            "size_bytes": self.size_bytes,
            "truncated": self.truncated,
            "content": self.content,
            "metadata": self.metadata,
        }
