#!/usr/bin/env python3
"""Check that all literal UI/error keys exist in both shipped languages."""
from __future__ import annotations

import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
STRING = r'"((?:[^"\\]|\\.)*)"'


def read_strings(language: str) -> dict[str, str]:
    path = ROOT / "Sources/Sandbox/Resources" / f"{language}.lproj/Localizable.strings"
    result = subprocess.run(
        ["plutil", "-convert", "json", "-o", "-", str(path)],
        check=True, capture_output=True, text=True,
    )
    values = json.loads(result.stdout)
    # plutil silently accepts duplicate keys. Catch those in the source as well.
    raw_keys = re.findall(r'^\s*' + STRING + r'\s*=', path.read_text(), re.MULTILINE)
    if len(raw_keys) != len(set(raw_keys)):
        raise ValueError(f"Duplicate localization key in {path.name} ({language})")
    return values


def required_keys() -> set[str]:
    keys: set[str] = set()
    for source in (ROOT / "Sources/Sandbox").glob("*.swift"):
        for key in re.findall(r'\bL\(\s*' + STRING + r'\s*\)', source.read_text()):
            keys.add(json.loads('"' + key + '"'))
    for module in ("VaultCore", "ContentTools", "NetworkPolicy"):
        for source in (ROOT / "Sources" / module).glob("*.swift"):
            for block in re.findall(
                r'var errorDescription: String\? \{(.*?)\n  \}', source.read_text(), re.DOTALL
            ):
                for key in re.findall(STRING, block):
                    key = key.replace(r"\(status)", "%d")
                    if r"\(" in key:
                        raise ValueError(f"Localize interpolated error explicitly: {source.name}: {key}")
                    keys.add(json.loads('"' + key + '"'))
    return keys


def main() -> None:
    english, chinese = read_strings("en"), read_strings("zh-Hans")
    required = required_keys()
    errors = []
    if english.keys() != chinese.keys():
        errors.append("English and Chinese catalogs have different keys.")
    for language, values in (("en", english), ("zh-Hans", chinese)):
        for key in sorted(required - values.keys()):
            errors.append(f"Missing {language} translation: {key}")
        for key, value in values.items():
            if not isinstance(value, str) or not value.strip():
                errors.append(f"Empty {language} translation: {key}")
            if sorted(re.findall(r'%[@df]', key)) != sorted(re.findall(r'%[@df]', value)):
                errors.append(f"Format placeholder mismatch ({language}): {key}")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        raise SystemExit(1)
    print(f"Localization: {len(english)} English/Chinese keys; all {len(required)} source keys covered.")


if __name__ == "__main__":
    main()
