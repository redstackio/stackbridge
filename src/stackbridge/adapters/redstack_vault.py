from __future__ import annotations

import json
import re
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterable

import yaml

from stackbridge.config import resolve_path
from stackbridge.ingest import discover_files
from stackbridge.schema import IntermediateExample


@dataclass(frozen=True)
class VaultDocument:
    relative_path: str
    content: str
    truncated: bool
    metadata: dict[str, Any]

    @property
    def category(self) -> str:
        return self.relative_path.split("/", 1)[0]


@dataclass(frozen=True)
class VaultNote:
    document: VaultDocument
    frontmatter: dict[str, Any]
    title: str
    intro: str
    sections: dict[str, str]

    @property
    def category(self) -> str:
        return self.document.category


def _slug_to_title(raw: str) -> str:
    return raw.replace("-", " ").replace("_", " ").strip()


def _extract_wikilink_target(raw: str) -> str:
    if raw.startswith("[[") and raw.endswith("]]"):
        raw = raw[2:-2]
    return raw.split("|", 1)[0].strip()


def _normalize_taxonomy_label(raw: str) -> str:
    label = _extract_wikilink_target(raw) if "[[" in raw and "]]" in raw else raw
    label = _slug_to_title(label)
    label = re.sub(r"^[A-Z]{1,4}\d+(?:\.\d+)?\s*-\s*", "", label)
    label = re.sub(r"\s+", " ", label).strip()
    return label


def _unique_preserve_order(items: Iterable[str]) -> list[str]:
    seen: set[str] = set()
    result: list[str] = []
    for item in items:
        normalized = item.strip()
        if not normalized or normalized.lower() == "none":
            continue
        if normalized in seen:
            continue
        seen.add(normalized)
        result.append(normalized)
    return result


def _frontmatter_list(frontmatter: dict[str, Any], key: str) -> list[str]:
    value = frontmatter.get(key)
    if value is None:
        return []
    if isinstance(value, list):
        return [str(item) for item in value]
    return [str(value)]


def _split_frontmatter(text: str) -> tuple[dict[str, Any], str]:
    match = re.match(r"^---\n(.*?)\n---\n(.*)$", text, flags=re.DOTALL)
    if match is None:
        return {}, text

    frontmatter_block = match.group(1)
    rest = match.group(2)
    parsed = yaml.safe_load(frontmatter_block) or {}
    if not isinstance(parsed, dict):
        parsed = {}
    return parsed, rest


def _parse_sections(body: str) -> tuple[str, str, dict[str, str]]:
    lines = body.splitlines()
    title = ""
    idx = 0
    while idx < len(lines):
        line = lines[idx].strip()
        if not line or line == "---":
            idx += 1
            continue
        if line.startswith("# "):
            title = line[2:].strip()
            idx += 1
        break

    intro_lines: list[str] = []
    sections: dict[str, str] = {}
    current_heading: str | None = None
    current_lines: list[str] = []

    for raw_line in lines[idx:]:
        if raw_line.startswith("## "):
            if current_heading is None:
                intro = "\n".join(intro_lines).strip()
            else:
                sections[current_heading] = "\n".join(current_lines).strip()
            current_heading = raw_line[3:].strip()
            current_lines = []
            continue

        if current_heading is None:
            intro_lines.append(raw_line)
        else:
            current_lines.append(raw_line)

    if current_heading is None:
        intro = "\n".join(intro_lines).strip()
    else:
        sections[current_heading] = "\n".join(current_lines).strip()
        intro = "\n".join(intro_lines).strip()

    return title, intro, {key: value for key, value in sections.items() if value}


def _cleanup_text_block(text: str | None) -> str:
    if not text:
        return ""

    lines: list[str] = []
    for raw_line in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        stripped = raw_line.strip()
        if stripped == "---":
            continue
        if re.match(r"^\*Last updated:.*\*$", stripped):
            continue
        if re.match(r"^procedure:\s+", stripped, flags=re.IGNORECASE):
            continue
        if re.match(r"^-\s+(None|null)\s*$", stripped, flags=re.IGNORECASE):
            continue
        lines.append(raw_line.rstrip())

    current = "\n".join(lines)
    current = re.sub(r"(?m)^-\s+(.+?)\s+\1\s*$", r"- \1", current)
    current = re.sub(r"\n{3,}", "\n\n", current)
    return current.strip()


def _has_meaningful_content(text: str | None) -> bool:
    cleaned = _cleanup_text_block(text)
    if not cleaned:
        return False
    if re.fullmatch(r"(?:#+\s+[^\n]+\s*)+", cleaned):
        return False
    return True


def _document_from_manifest_row(row: dict[str, Any]) -> VaultDocument:
    return VaultDocument(
        relative_path=row["relative_path"],
        content=row["content"],
        truncated=bool(row.get("truncated", False)),
        metadata=dict(row.get("metadata", {})),
    )


def _load_documents_from_manifest(manifest_path: Path) -> list[VaultDocument]:
    documents: list[VaultDocument] = []
    with manifest_path.open("r", encoding="utf-8") as handle:
        for line in handle:
            if not line.strip():
                continue
            documents.append(_document_from_manifest_row(json.loads(line)))
    return documents


def _load_documents_from_vault(
    vault_root: Path,
    *,
    include_globs: list[str] | None,
    exclude_globs: list[str] | None,
) -> list[VaultDocument]:
    documents: list[VaultDocument] = []
    for path in discover_files(
        source_root=vault_root,
        include_globs=include_globs,
        exclude_globs=exclude_globs,
    ):
        documents.append(
            VaultDocument(
                relative_path=path.relative_to(vault_root).as_posix(),
                content=path.read_text(encoding="utf-8", errors="ignore"),
                truncated=False,
                metadata={"source_root": str(vault_root)},
            )
        )
    return documents


def _select_documents(
    documents: list[VaultDocument],
    *,
    allowed_categories: set[str],
    skip_truncated: bool,
) -> list[VaultDocument]:
    selected: list[VaultDocument] = []
    for document in documents:
        if not document.relative_path.endswith(".md"):
            continue
        if document.category not in allowed_categories:
            continue
        if skip_truncated and document.truncated:
            continue
        selected.append(document)
    return selected


def _parse_note(document: VaultDocument) -> VaultNote:
    frontmatter, body = _split_frontmatter(document.content)
    title, intro, sections = _parse_sections(body)
    if not title:
        title = str(frontmatter.get("name") or frontmatter.get("title") or Path(document.relative_path).stem)
    title = _slug_to_title(title)
    return VaultNote(
        document=document,
        frontmatter=frontmatter,
        title=title,
        intro=intro,
        sections=sections,
    )


def _index_notes(notes: Iterable[VaultNote]) -> dict[str, VaultNote]:
    index: dict[str, VaultNote] = {}
    for note in notes:
        rel_no_ext = str(Path(note.document.relative_path).with_suffix("")).lower()
        stem = Path(note.document.relative_path).stem.lower()
        name_only = rel_no_ext.split("/", 1)[-1]
        for key in {rel_no_ext, stem, name_only}:
            index[key] = note
    return index


def _resolve_reference(index: dict[str, VaultNote], raw_reference: str) -> VaultNote | None:
    target = _extract_wikilink_target(raw_reference).lower()
    keys = [target, target.split("/", 1)[-1]]
    for key in keys:
        note = index.get(key)
        if note is not None:
            return note
    return None


def _render_section(title: str, content: str | None) -> str:
    cleaned = _cleanup_text_block(content)
    if not _has_meaningful_content(cleaned):
        return ""
    return f"## {title}\n{cleaned}"


def _render_reference_note(note: VaultNote, *, category: str) -> str:
    parts = [f"### {note.title}"]
    if category == "commands":
        for section_name in ["Command", "Description", "Examples", "Expected Output"]:
            content = note.sections.get(section_name)
            if content:
                parts.append(_render_section(section_name, content))
    elif category == "tools":
        for section_name in ["Overview", "Description", "Basic Usage", "Examples"]:
            content = note.sections.get(section_name)
            if content:
                parts.append(_render_section(section_name, content))
    elif category == "codes":
        for section_name in ["Code", "Description", "Examples", "Usage"]:
            content = note.sections.get(section_name)
            if content:
                parts.append(_render_section(section_name, content))

    if len(parts) == 1:
        cleaned_intro = _cleanup_text_block(note.intro)
        if cleaned_intro:
            parts.append(cleaned_intro)
        else:
            for section_name, content in note.sections.items():
                parts.append(_render_section(section_name, content))
                break

    return "\n\n".join(part for part in parts if part.strip()).strip()


def _collect_reference_block(
    note: VaultNote,
    *,
    note_index: dict[str, VaultNote],
    config: dict[str, Any],
) -> str:
    max_refs = int(config.get("max_reference_notes_per_example", 3))
    if max_refs <= 0:
        return ""

    include_commands = bool(config.get("include_command_references", True))
    include_tools = bool(config.get("include_tool_references", True))
    include_codes = bool(config.get("include_code_references", False))

    references: list[tuple[str, str]] = []
    if include_commands:
        references.extend(("commands", item) for item in _frontmatter_list(note.frontmatter, "commands"))
    if include_tools:
        references.extend(("tools", item) for item in _frontmatter_list(note.frontmatter, "tools"))
    if include_codes:
        references.extend(("codes", item) for item in _frontmatter_list(note.frontmatter, "codes"))

    seen_paths: set[str] = set()
    blocks: list[str] = []
    for category, raw_reference in references:
        if len(blocks) >= max_refs:
            break
        resolved = _resolve_reference(note_index, raw_reference)
        if resolved is None or resolved.category != category:
            continue
        if resolved.document.relative_path in seen_paths:
            continue
        seen_paths.add(resolved.document.relative_path)
        blocks.append(_render_reference_note(resolved, category=category))

    if not blocks:
        return ""

    return "## Referenced Material\n" + "\n\n".join(blocks)


def _procedure_prompt(note: VaultNote) -> str:
    return f"Explain the procedure for {note.title}. Include prerequisites and step-by-step instructions."


def _attack_chain_prompt(note: VaultNote) -> str:
    return f"Explain the attack chain for {note.title}. Include prerequisites, stages, and expected outcomes."


def _render_mitre_block(note: VaultNote) -> str:
    tactics = _unique_preserve_order(
        _normalize_taxonomy_label(item)
        for item in (_frontmatter_list(note.frontmatter, "mitre_tactics") or _frontmatter_list(note.frontmatter, "tactics"))
    )
    techniques = _unique_preserve_order(
        _normalize_taxonomy_label(item)
        for item in (_frontmatter_list(note.frontmatter, "mitre_techniques") or _frontmatter_list(note.frontmatter, "techniques"))
    )
    parts: list[str] = []
    if tactics:
        parts.append("### Tactics\n" + "\n".join(f"- {item}" for item in tactics))
    if techniques:
        parts.append("### Techniques\n" + "\n".join(f"- {item}" for item in techniques))
    if not parts:
        return ""
    return "## MITRE ATT&CK Mapping\n" + "\n\n".join(parts)


def _procedure_assistant(note: VaultNote, *, note_index: dict[str, VaultNote], config: dict[str, Any]) -> str:
    parts: list[str] = []
    summary = _cleanup_text_block(note.sections.get("Summary") or note.intro)
    description = _cleanup_text_block(note.sections.get("Description") or str(note.frontmatter.get("description") or "").strip())
    for section_name, content in [
        ("Summary", summary),
        ("Description", description),
        ("Requirements", note.sections.get("Requirements")),
        ("Objectives", note.sections.get("Objectives")),
        ("Instructions", note.sections.get("Instructions")),
        ("Defense", note.sections.get("Defense")),
        ("Commands Used", note.sections.get("Commands Used")),
        ("Tools Used", note.sections.get("Tools Used")),
    ]:
        rendered = _render_section(section_name, content)
        if rendered:
            parts.append(rendered)

    mitre = _render_mitre_block(note)
    if mitre:
        parts.append(mitre)

    references = _collect_reference_block(note, note_index=note_index, config=config)
    if references:
        parts.append(references)

    if not parts:
        fallback = _cleanup_text_block(note.intro) or "\n\n".join(
            rendered
            for rendered in (_render_section(name, content) for name, content in note.sections.items())
            if rendered
        )
        return fallback.strip()

    return "\n\n".join(part for part in parts if part.strip()).strip()


def _attack_chain_assistant(note: VaultNote, *, note_index: dict[str, VaultNote], config: dict[str, Any]) -> str:
    parts: list[str] = []
    description = _cleanup_text_block(note.sections.get("Overview") or note.intro or str(note.frontmatter.get("description") or "").strip())
    if description:
        parts.append(description.strip())

    for section_name in [
        "Prerequisites & Requirements",
        "Detailed Attack Procedures",
        "Attack Chain Summary",
    ]:
        rendered = _render_section(section_name, note.sections.get(section_name))
        if rendered:
            parts.append(rendered)

    mitre = _render_mitre_block(note)
    if mitre:
        parts.append(mitre)

    references = _collect_reference_block(note, note_index=note_index, config=config)
    if references:
        parts.append(references)

    return "\n\n".join(part for part in parts if part.strip()).strip()


def _validated_ok(note: VaultNote, *, require_validated: bool, require_verified: bool) -> bool:
    if require_validated and note.frontmatter.get("validated") is not True:
        return False
    if require_verified and note.frontmatter.get("verified") is not True:
        return False
    return True


class RedstackVaultAdapter:
    def build_examples(
        self,
        adapter_config: dict,
        *,
        config_dir: Path,
    ) -> Iterable[IntermediateExample]:
        manifest_path = resolve_path(config_dir, adapter_config.get("manifest_path"))
        include_globs = adapter_config.get("include_globs")
        exclude_globs = adapter_config.get("exclude_globs")
        include_note_types = set(adapter_config.get("include_note_types", ["procedures", "attack-chains"]))
        reference_note_types = set(adapter_config.get("reference_note_types", ["commands", "tools", "codes"]))
        allowed_categories = include_note_types | reference_note_types
        skip_truncated = bool(adapter_config.get("skip_truncated", True))
        require_validated = bool(adapter_config.get("require_validated", True))
        require_verified = bool(adapter_config.get("require_verified", False))
        max_examples = adapter_config.get("max_examples")
        min_assistant_chars = int(adapter_config.get("min_assistant_chars", 200))

        if manifest_path is not None and manifest_path.exists():
            documents = _load_documents_from_manifest(manifest_path)
        else:
            vault_root = resolve_path(config_dir, adapter_config.get("vault_root"))
            if vault_root is None:
                raise ValueError("adapter_config must include either manifest_path or vault_root")
            documents = _load_documents_from_vault(
                vault_root=vault_root,
                include_globs=include_globs,
                exclude_globs=exclude_globs,
            )

        selected_documents = _select_documents(
            documents,
            allowed_categories=allowed_categories,
            skip_truncated=skip_truncated,
        )
        notes = [_parse_note(document) for document in selected_documents]
        note_index = _index_notes(notes)

        produced = 0
        for note in notes:
            if note.category not in include_note_types:
                continue
            if not _validated_ok(note, require_validated=require_validated, require_verified=require_verified):
                continue

            if note.category == "procedures":
                user = _procedure_prompt(note)
                assistant = _procedure_assistant(note, note_index=note_index, config=adapter_config)
            elif note.category == "attack-chains":
                user = _attack_chain_prompt(note)
                assistant = _attack_chain_assistant(note, note_index=note_index, config=adapter_config)
            else:
                continue

            assistant = assistant.strip()
            if len(assistant) < min_assistant_chars:
                continue

            yield IntermediateExample(
                user=user,
                assistant=assistant,
                metadata={
                    "source_type": "redstack_vault_note",
                    "note_type": note.category,
                    "source_path": note.document.relative_path,
                    "title": note.title,
                    "id": note.frontmatter.get("id"),
                    "validated": note.frontmatter.get("validated"),
                    "verified": note.frontmatter.get("verified"),
                    "platforms": _frontmatter_list(note.frontmatter, "platforms"),
                    "tags": _frontmatter_list(note.frontmatter, "tags"),
                    "tactics": _frontmatter_list(note.frontmatter, "tactics"),
                    "techniques": _frontmatter_list(note.frontmatter, "techniques"),
                },
            )
            produced += 1
            if max_examples is not None and produced >= int(max_examples):
                break
