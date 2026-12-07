#!/usr/bin/env python3
"""Validate canonical palettes and their generated outputs."""

import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate


ROOT = generate.ROOT


def read_yaml_subset(path):
    result = {}
    stack = [result]
    decoder = json.JSONDecoder()
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        indent = len(line) - len(line.lstrip(" "))
        if indent % 2:
            raise ValueError(f"Invalid YAML indent: {path}")
        depth = indent // 2
        if depth >= len(stack):
            raise ValueError(f"Invalid YAML nesting: {path}")
        del stack[depth + 1:]
        key, end = decoder.raw_decode(line[indent:])
        if not isinstance(key, str):
            raise ValueError(f"Invalid YAML key: {path}")
        rest = line[indent + end:]
        if not rest.startswith(":"):
            raise ValueError(f"Invalid YAML entry: {path}")
        target = stack[depth]
        if key in target:
            raise ValueError(f"Duplicate YAML key {key}: {path}")
        rest = rest[1:]
        if not rest:
            child = {}
            target[key] = child
            stack.append(child)
        elif rest == " {}":
            target[key] = {}
        elif rest == " null":
            target[key] = None
        elif rest.startswith(" "):
            value = json.loads(rest[1:])
            if not isinstance(value, str):
                raise ValueError(f"Invalid YAML value: {path}")
            target[key] = value
        else:
            raise ValueError(f"Invalid YAML entry: {path}")
    return result


def read_xml_entries(parent):
    result = {}
    for entry in parent:
        if entry.tag != "entry" or not entry.get("name") or entry.get("name") in result:
            raise ValueError("Invalid or duplicate XML entry")
        key = entry.get("name")
        kind = entry.get("type")
        if kind == "object":
            result[key] = read_xml_entries(entry)
        elif kind == "null":
            if len(entry) or entry.text:
                raise ValueError(f"Nonempty null entry {key}")
            result[key] = None
        elif kind is None and not len(entry):
            result[key] = entry.text or ""
        else:
            raise ValueError(f"Unexpected XML type on {key}")
    return result


class PaletteTests(unittest.TestCase):
    def test_generated_files_are_current(self):
        generate.generate(check=True)

    def test_palette_exports_and_references(self):
        palettes = sorted((ROOT / "palettes").rglob("palette.json"))
        self.assertEqual(len(palettes), 24)
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        seen_swatches = set()
        for path in palettes:
            with self.subTest(path=path):
                palette = json.loads(path.read_text(encoding="utf-8"))
                family, variant = palette["family"], palette["variant"]
                directory = path.parent
                page = (directory.parent / "README.md").read_text(encoding="utf-8")
                self.assertIn(f"palettes/{family}/README.md", readme)
                self.assertIn(f"palettes/{family}/{variant}/", readme)
                label = generate.variant_label(family, variant)
                cells = [generate.swatch_cell(palette, role, {}) for role in generate.ROLES]
                self.assertIn(f"| [{label}](palettes/{family}/{variant}/) | {' | '.join(cells)} |", readme)
                for format in ("json", "yaml", "xml", "css"):
                    self.assertIn(f"{variant}/palette.{format}", page)
                if family in ("gruvbox", "kanagawa"):
                    section = page
                    label = generate.variant_label(family, variant)
                    cells = [generate.swatch_cell(palette, role, {}, "../../assets/swatches") for role in generate.ROLES]
                    self.assertIn(f"| [{label}]({variant}/) | {' | '.join(cells)} |", page)
                else:
                    label = generate.variant_label(family, variant)
                    match = re.search(r"^## " + re.escape(label) + r"\n(.*?)(?=^## |\Z)", page, re.MULTILINE | re.DOTALL)
                    self.assertIsNotNone(match, f"Missing family section: {path}")
                    section = match.group(1)
                for row in re.findall(r"^\|.*\|$", section, re.MULTILINE):
                    self.assertLessEqual(row.count("!["), 14, f"Crowded palette row: {path}")
                for name, value in palette["colors"].items():
                    if value is None:
                        continue
                    identifier = value[1:].lower()
                    entry = f"![{value}](../../assets/swatches/{identifier}.svg)&nbsp;`{name}`&nbsp;`{value}`"
                    self.assertEqual(section.count(entry), 1, f"Missing or duplicate family swatch {name}: {path}")
                    if identifier not in seen_swatches:
                        swatch = ET.parse(ROOT / "assets" / "swatches" / f"{identifier}.svg").getroot()
                        rect = swatch.find("{http://www.w3.org/2000/svg}rect")
                        self.assertIsNotNone(rect)
                        self.assertEqual(rect.get("fill"), value)
                        seen_swatches.add(identifier)
                self.assertEqual(read_yaml_subset(directory / "palette.yaml"), palette)
                xml = ET.parse(directory / "palette.xml").getroot()
                self.assertEqual(xml.tag, "palette")
                self.assertEqual(read_xml_entries(xml), palette)
                css = (directory / "palette.css").read_text(encoding="utf-8")
                declarations = {}
                for match in re.finditer(r"^  (?P<name>--[A-Za-z0-9_-]+): (?P<value>[^;]+);$", css, re.MULTILINE):
                    name, value = match.group("name", "value")
                    self.assertNotIn(name, declarations)
                    declarations[name] = value
                for name, value in palette["colors"].items():
                    variable = generate.color_variable(name)
                    if value is None:
                        self.assertNotIn(variable, declarations)
                    else:
                        self.assertEqual(declarations.get(variable), value)
                for role in generate.ROLES:
                    key = palette["roles"][role]
                    value = palette["colors"][key]
                    self.assertEqual(declarations.get(f"--{role}"), f"var({generate.color_variable(key)})")
                    self.assertIn(f"assets/swatches/{value[1:].lower()}.svg", readme)
                    self.assertIn(value, readme)
                self.assertEqual(len(declarations), sum(value is not None for value in palette["colors"].values()) + 4)

    def test_xml_escaping_and_invalid_characters(self):
        lines = generate.xml_lines({'a"&\n': 'one & <two>\r\n', "empty": "", "null": None})
        xml = ET.fromstring("<palette>\n" + "\n".join(lines) + "\n</palette>")
        self.assertEqual(read_xml_entries(xml), {'a"&\n': 'one & <two>\r\n', "empty": "", "null": None})
        with self.assertRaisesRegex(ValueError, "Invalid XML character"):
            generate.xml_lines({"invalid": "\x00"})

    def test_yaml_preserves_empty_objects(self):
        data = {"empty": {}, "nested": {"empty": {}, "null": None}}
        lines = generate.yaml_lines(data)
        self.assertEqual(lines, ['"empty": {}', '"nested":', '  "empty": {}', '  "null": null'])
        with tempfile.TemporaryDirectory(prefix="colorschema-yaml-test-") as temp:
            path = Path(temp) / "palette.yaml"
            path.write_text("\n".join(lines) + "\n", encoding="utf-8")
            self.assertEqual(read_yaml_subset(path), data)

    def test_upstream_examples(self):
        examples = (
            ("catppuccin", "mocha", "base", "#1E1E2E"),
            ("everforest", "dark-medium", "bg0", "#2D353B"),
            ("everforest", "light-hard", "bg0", "#FFFBEF"),
            ("gruvbox", "dark-hard", "dark0_hard", "#1D2021"),
            ("gruvbox", "light-soft", "light0_soft", "#F2E5BC"),
            ("kanagawa", "wave", "sumiInk3", "#1F1F28"),
            ("kanagawa", "lotus", "lotusWhite3", "#F2ECBC"),
            ("nord", "default", "nord8", "#88C0D0"),
            ("tokyonight", "day", "bg", "#E1E2E7"),
            ("tokyonight", "night", "bg", "#1A1B26"),
        )
        for family, variant, name, value in examples:
            with self.subTest(family=family, variant=variant, name=name):
                path = ROOT / "palettes" / family / variant / "palette.json"
                palette = json.loads(path.read_text(encoding="utf-8"))
                self.assertEqual(palette["colors"][name], value)

    def test_generator_rejects_invalid_data_and_drift(self):
        with tempfile.TemporaryDirectory(prefix="colorschema-test-") as temp:
            root = Path(temp)
            for name in ("palettes", "assets", "scripts"):
                shutil.copytree(ROOT / name, root / name)
            shutil.copy2(ROOT / "README.md", root / "README.md")
            path = root / "palettes" / "catppuccin" / "mocha" / "palette.json"
            original = path.read_text(encoding="utf-8")
            palette = json.loads(original)
            palette["roles"]["primary"] = "not-a-color"
            path.write_text(json.dumps(palette), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "Missing role primary"):
                generate.generate(root, check=True)
            palette = json.loads(original)
            palette["colors"]["rosewater"] = "#123456"
            path.write_text(json.dumps(palette), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "Generated files differ|Unexpected generated files"):
                generate.generate(root, check=True)
            path.write_text(original, encoding="utf-8")
            path = root / "palettes" / "tokyonight" / "moon" / "palette.json"
            palette = json.loads(path.read_text(encoding="utf-8"))
            palette["colors"]["git-add"] = "#123456"
            path.write_text(json.dumps(palette), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "CSS variable collision"):
                generate.generate(root, check=True)

    def test_check_does_not_write_and_cli_reports_failure(self):
        with tempfile.TemporaryDirectory(prefix="colorschema-cli-test-") as temp:
            root = Path(temp)
            for name in ("palettes", "assets", "scripts"):
                shutil.copytree(ROOT / name, root / name)
            shutil.copy2(ROOT / "README.md", root / "README.md")
            path = root / "palettes" / "nord" / "default" / "palette.css"
            path.write_text("out of date\n", encoding="utf-8")
            result = subprocess.run(
                [sys.executable, str(root / "scripts" / "generate.py"), "--check"],
                capture_output=True, text=True, cwd=root,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Generated files differ", result.stderr)
            self.assertEqual(path.read_text(encoding="utf-8"), "out of date\n")
            subprocess.run([sys.executable, str(root / "scripts" / "generate.py")], check=True, capture_output=True, cwd=root)
            first = path.read_bytes()
            subprocess.run([sys.executable, str(root / "scripts" / "generate.py")], check=True, capture_output=True, cwd=root)
            self.assertEqual(path.read_bytes(), first)
            self.assertEqual(first, (ROOT / "palettes" / "nord" / "default" / "palette.css").read_bytes())


if __name__ == "__main__":
    unittest.main(verbosity=2)
