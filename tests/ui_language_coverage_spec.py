#!/usr/bin/env python3
"""Run with: python3 tests/ui_language_coverage_spec.py"""

from __future__ import annotations

import ast
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LANGUAGE_FILE = ROOT / "lua/config/ui_language.lua"
STRING = r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\''
KEY = re.compile(r'^\s*\[("(?:\\.|[^"\\])*")\]\s*=', re.M)


def translation_keys(source: str) -> tuple[set[str], set[str], dict[str, list[str]]]:
    _, zh_source = source.split('  ["zh-CN"] = {', 1)
    zh_source, rest = zh_source.split("  ja = {", 1)
    ja_source, _ = rest.split("\n  },\n}", 1)
    lists = {
        "zh-CN": [ast.literal_eval(match.group(1)) for match in KEY.finditer(zh_source)],
        "ja": [ast.literal_eval(match.group(1)) for match in KEY.finditer(ja_source)],
    }
    duplicates = {
        locale: sorted({key for key in keys if keys.count(key) > 1})
        for locale, keys in lists.items()
    }
    return set(lists["zh-CN"]), set(lists["ja"]), duplicates


def visible_literals(path: Path, source: str) -> list[tuple[int, str, str]]:
    found: list[tuple[int, str, str]] = []
    fields = re.compile(r'\b(?:desc|group|title|prompt|label)\s*=\s*(' + STRING + r')')
    translator = re.compile(r'\bui\.(?:t|fmt)\(\s*(' + STRING + r')')
    direct_notify = re.compile(r'(?<![\w.])notify\(\s*(' + STRING + r')')
    direct_vim_notify = re.compile(r'\bvim\.notify\(\s*(' + STRING + r')')
    direct_confirm = re.compile(r'\bvim\.fn\.confirm\(\s*(' + STRING + r')')
    returned_error = re.compile(r'\breturn\s+nil\s*,\s*(' + STRING + r')')

    for line_number, line in enumerate(source.splitlines(), 1):
        if line.lstrip().startswith("--"):
            continue
        for pattern in (fields, translator, direct_notify, direct_vim_notify, direct_confirm):
            for match in pattern.finditer(line):
                value = ast.literal_eval(match.group(1))
                if value and value != "which_key_ignore":
                    found.append((line_number, match.group(1), value))

    if path.name == "markdown_image_paste.lua":
        for line_number, line in enumerate(source.splitlines(), 1):
            match = returned_error.search(line)
            if match:
                found.append((line_number, match.group(1), ast.literal_eval(match.group(1))))
    if path.name == "context_menu.lua":
        copy_arg = re.compile(r'(' + STRING + r')\s*\)\s*$')
        for line_number, line in enumerate(source.splitlines(), 1):
            if re.search(r'\bcopy\(', line):
                argument = line.rsplit(",", 1)[-1].strip()
                match = copy_arg.search(argument)
                if match:
                    literal = match.group(1)
                    found.append((line_number, literal, ast.literal_eval(literal)))
        for table_name in ("buffer_entries", "neo_entries", "editor_entries"):
            start = source.find(f"local {table_name} = {{")
            if start < 0:
                continue
            end = source.find("\n}", start)
            if end < 0:
                continue
            block = source[start:end]
            first_label = re.compile(r'^\s*\{\s*("(?:\\.|[^"\\])*")\s*,', re.M)
            base_line = source[:start].count("\n") + 1
            for match in first_label.finditer(block):
                label = ast.literal_eval(match.group(1))
                # PopUp labels begin with an icon and two spaces; ui.t translates the suffix.
                key = label.split("  ", 1)[-1]
                found.append((base_line + block[:match.start()].count("\n"), match.group(1), key))

    return found


def main() -> int:
    ui_source = LANGUAGE_FILE.read_text(encoding="utf-8")
    zh, ja, duplicates = translation_keys(ui_source)
    missing: list[str] = []
    checked = 0

    for path in sorted((ROOT / "lua/config").rglob("*.lua")) + sorted((ROOT / "lua/plugins").glob("*.lua")):
        source = path.read_text(encoding="utf-8")
        for line, literal, key in visible_literals(path, source):
            checked += 1
            if key not in zh or key not in ja:
                absent = ", ".join(locale for locale, table in (("zh-CN", zh), ("ja", ja)) if key not in table)
                missing.append(f"{path.relative_to(ROOT)}:{line}: {literal} (missing {absent})")

    for locale, duplicate_keys in duplicates.items():
        if duplicate_keys:
            missing.append(f"{locale}: duplicate dictionary keys: {', '.join(duplicate_keys)}")

    if missing:
        raise SystemExit("UI translation coverage failed:\n  " + "\n  ".join(missing))
    print(f"ui_language_coverage_spec: OK ({checked} configured UI strings, zh-CN + ja)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
