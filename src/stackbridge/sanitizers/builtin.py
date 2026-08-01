from __future__ import annotations

import re
from pathlib import Path

from .base import ExampleType, map_example_strings


class WhitespaceNormalizerSanitizer:
    def __init__(self, config: dict | None = None) -> None:
        self.config = dict(config or {})

    def sanitize(self, example: ExampleType, *, config_dir: Path) -> ExampleType:
        del config_dir

        def transform(text: str) -> str:
            normalized = text.replace("\r\n", "\n").replace("\r", "\n")
            normalized = "\n".join(line.rstrip() for line in normalized.split("\n"))
            normalized = re.sub(r"\n{3,}", "\n\n", normalized)
            return normalized.strip()

        return map_example_strings(example, transform)


class ObsidianLinkSanitizer:
    _pattern = re.compile(r"(?P<embed>!?)\[\[(?P<inner>[^\]]+)\]\]")

    def __init__(self, config: dict | None = None) -> None:
        self.replace_hyphens = True
        if config:
            self.replace_hyphens = bool(config.get("replace_hyphens", True))

    def sanitize(self, example: ExampleType, *, config_dir: Path) -> ExampleType:
        del config_dir

        def render_link(inner: str) -> str:
            target, _, alias = inner.partition("|")
            if alias.strip():
                return alias.strip()
            label = target.strip().split("/")[-1]
            if self.replace_hyphens:
                label = label.replace("-", " ").replace("_", " ")
            return label

        def transform(text: str) -> str:
            def replace_match(match: re.Match[str]) -> str:
                inner = match.group("inner")
                rendered = render_link(inner)
                if match.group("embed") == "!":
                    return ""
                return rendered

            return self._pattern.sub(replace_match, text)

        return map_example_strings(example, transform)


class RegexReplacementSanitizer:
    def __init__(self, config: dict | None = None) -> None:
        config = dict(config or {})
        self.patterns: list[tuple[re.Pattern[str], str]] = []
        for item in config.get("patterns", []):
            flags = 0
            for flag_char in item.get("flags", ""):
                flags |= {
                    "i": re.IGNORECASE,
                    "m": re.MULTILINE,
                    "s": re.DOTALL,
                }.get(flag_char, 0)
            self.patterns.append((re.compile(item["pattern"], flags), item["replacement"]))

    def sanitize(self, example: ExampleType, *, config_dir: Path) -> ExampleType:
        del config_dir

        def transform(text: str) -> str:
            current = text
            for pattern, replacement in self.patterns:
                current = pattern.sub(replacement, current)
            return current

        return map_example_strings(example, transform)


class SecurityRedactionSanitizer:
    def __init__(self, config: dict | None = None) -> None:
        config = dict(config or {})
        self.redact_emails = bool(config.get("redact_emails", True))
        self.redact_jwts = bool(config.get("redact_jwts", True))
        self.redact_bearer_tokens = bool(config.get("redact_bearer_tokens", True))
        self.redact_aws_access_keys = bool(config.get("redact_aws_access_keys", True))
        self.redact_assignment_values = bool(config.get("redact_assignment_values", True))
        self.assignment_placeholders = {
            key.lower(): value
            for key, value in config.get(
                "assignment_placeholders",
                {
                    "password": "[PASSWORD]",
                    "passwd": "[PASSWORD]",
                    "token": "[TOKEN]",
                    "secret": "[SECRET]",
                    "secretaccesskey": "[AWS_SECRET_ACCESS_KEY]",
                    "accesskeyid": "[AWS_ACCESS_KEY_ID]",
                    "api_key": "[API_KEY]",
                    "apikey": "[API_KEY]",
                    "client_secret": "[CLIENT_SECRET]",
                },
            ).items()
        }
        self.extra_patterns: list[tuple[re.Pattern[str], str]] = []
        for item in config.get("patterns", []):
            flags = 0
            for flag_char in item.get("flags", ""):
                flags |= {
                    "i": re.IGNORECASE,
                    "m": re.MULTILINE,
                    "s": re.DOTALL,
                }.get(flag_char, 0)
            self.extra_patterns.append((re.compile(item["pattern"], flags), item["replacement"]))

    def _redact_assignments(self, text: str) -> str:
        pattern = re.compile(
            r'(?P<prefix>"?(?P<key>password|passwd|token|secret|secretaccesskey|accesskeyid|api_key|apikey|client_secret)"?\s*[:=]\s*["\']?)(?P<value>[^"\',\s}{]{4,})(?P<suffix>["\']?)',
            re.IGNORECASE,
        )

        def replace_match(match: re.Match[str]) -> str:
            key = match.group("key").lower()
            placeholder = self.assignment_placeholders.get(key, "[REDACTED]")
            return f"{match.group('prefix')}{placeholder}{match.group('suffix')}"

        return pattern.sub(replace_match, text)

    def sanitize(self, example: ExampleType, *, config_dir: Path) -> ExampleType:
        del config_dir

        def transform(text: str) -> str:
            current = text
            if self.redact_emails:
                current = re.sub(r"\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b", "[EMAIL]", current, flags=re.IGNORECASE)
            if self.redact_jwts:
                current = re.sub(r"\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9._-]+\.[A-Za-z0-9._-]+\b", "[JWT]", current)
            if self.redact_bearer_tokens:
                current = re.sub(r"(?i)\b(Bearer\s+)[A-Za-z0-9._-]{12,}", r"\1[TOKEN]", current)
            if self.redact_aws_access_keys:
                current = re.sub(r"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b", "[AWS_ACCESS_KEY_ID]", current)
            if self.redact_assignment_values:
                current = self._redact_assignments(current)
            for pattern, replacement in self.extra_patterns:
                current = pattern.sub(replacement, current)
            return current

        return map_example_strings(example, transform)
