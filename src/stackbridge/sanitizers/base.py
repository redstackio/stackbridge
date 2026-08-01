from __future__ import annotations

from pathlib import Path
from typing import Any, Callable, Iterable, Protocol

from stackbridge.schema import ChatExample, IntermediateExample, Message

ExampleType = ChatExample | IntermediateExample


class ExampleSanitizer(Protocol):
    def sanitize(self, example: ExampleType, *, config_dir: Path) -> ExampleType:
        ...


def _instantiate_sanitizer(factory: Callable[..., Any], config: dict[str, Any]) -> ExampleSanitizer:
    try:
        return factory(config)
    except TypeError:
        pass

    try:
        return factory(**config)
    except TypeError:
        pass

    instance = factory()
    configure = getattr(instance, "configure", None)
    if callable(configure):
        configure(config)
    elif config:
        raise TypeError(f"Sanitizer {factory} does not accept config: {config}")
    return instance


def build_sanitizer_pipeline(
    sanitizer_specs: list[dict[str, Any]],
    *,
    loader: Callable[[str], Any],
) -> list[ExampleSanitizer]:
    pipeline: list[ExampleSanitizer] = []
    for spec in sanitizer_specs:
        factory = loader(spec["callable"])
        config = dict(spec.get("config", {}))
        pipeline.append(_instantiate_sanitizer(factory, config))
    return pipeline


def apply_sanitizers(
    examples: Iterable[ExampleType],
    pipeline: list[ExampleSanitizer],
    *,
    config_dir: Path,
) -> list[ExampleType]:
    sanitized: list[ExampleType] = []
    for example in examples:
        current = example
        for sanitizer in pipeline:
            current = sanitizer.sanitize(current, config_dir=config_dir)
        sanitized.append(current)
    return sanitized


def transform_strings(value: Any, transform: Callable[[str], str]) -> Any:
    if isinstance(value, str):
        return transform(value)
    if isinstance(value, list):
        return [transform_strings(item, transform) for item in value]
    if isinstance(value, dict):
        return {key: transform_strings(item, transform) for key, item in value.items()}
    return value


def map_example_strings(example: ExampleType, transform: Callable[[str], str]) -> ExampleType:
    if isinstance(example, IntermediateExample):
        return IntermediateExample(
            user=transform(example.user),
            assistant=transform(example.assistant),
            system=transform(example.system) if example.system is not None else None,
            metadata=transform_strings(example.metadata, transform),
        )

    return ChatExample(
        conversations=[
            Message(role=message.role, content=transform(message.content))
            for message in example.conversations
        ],
        metadata=transform_strings(example.metadata, transform),
    )
