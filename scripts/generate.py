#!/usr/bin/env python3
"""Generate palette exports and visual references from canonical JSON."""

import argparse
import json
import re
import sys
from pathlib import Path
from xml.sax.saxutils import escape


ROOT = Path(__file__).resolve().parent.parent
ROLES = ("primary", "secondary", "text", "background")
FAMILIES = {
    "catppuccin": ("Catppuccin", "https://github.com/catppuccin/palette", ("latte", "frappe", "macchiato", "mocha")),
    "everforest": ("Everforest", "https://github.com/sainnhe/everforest", ("dark-hard", "dark-medium", "dark-soft", "light-hard", "light-medium", "light-soft")),
    "gruvbox": ("Gruvbox", "https://github.com/morhetz/gruvbox", ("dark-hard", "dark-medium", "dark-soft", "light-hard", "light-medium", "light-soft")),
    "kanagawa": ("Kanagawa", "https://github.com/rebelot/kanagawa.nvim", ("wave", "dragon", "lotus")),
    "nord": ("Nord", "https://www.nordtheme.com/docs/colors-and-palettes/", ("default",)),
    "tokyonight": ("Tokyo Night", "https://github.com/folke/tokyonight.nvim", ("moon", "storm", "night", "day")),
}

FAMILY_INTRODUCTIONS = {
    "catppuccin": "Catppuccin is a community-driven pastel theme with four flavors, from light Latte to dark Mocha.",
    "everforest": "Everforest is a warm, green-based color scheme maintained by [Sainnhe Park](https://github.com/sainnhe) and fellow maintainers. Its inspirations include Spring Night, Sacred Forest, Gruvbox, and Solarized.",
    "gruvbox": "Gruvbox is a retro-inspired Vim color scheme by [morhetz](https://github.com/morhetz), influenced by Badwolf, Jellybeans, and Solarized.",
    "kanagawa": "Kanagawa is a Neovim color scheme maintained by [rebelot](https://github.com/rebelot), inspired by the colors of Katsushika Hokusai's Great Wave.",
    "nord": "Nord is the Nord project's arctic-inspired palette, drawing on the colors of ice and the aurora borealis.",
    "tokyonight": "Tokyo Night is a dark and light Neovim theme maintained by [folke](https://github.com/folke), ported from [enkia's TokyoNight theme for Visual Studio Code](https://github.com/enkia/tokyo-night-vscode-theme).",
}


def yaml_lines(mapping, indent=0):
    lines = []
    for key, value in mapping.items():
        prefix = " " * indent + json.dumps(key, ensure_ascii=False) + ":"
        if isinstance(value, dict):
            if value:
                lines.append(prefix)
                lines.extend(yaml_lines(value, indent + 2))
            else:
                lines.append(prefix + " {}")
        elif value is None:
            lines.append(prefix + " null")
        elif isinstance(value, str):
            lines.append(prefix + " " + json.dumps(value, ensure_ascii=False))
        else:
            raise ValueError(f"Unsupported YAML value at {key}")
    return lines


def xml_escape(value, attribute=False):
    for char in value:
        code = ord(char)
        if code not in (0x9, 0xA, 0xD) and not (0x20 <= code <= 0xD7FF or 0xE000 <= code <= 0xFFFD or 0x10000 <= code <= 0x10FFFF):
            raise ValueError(f"Invalid XML character U+{code:04X}")
    entities = {"\r": "&#xD;"}
    if attribute:
        entities.update({'"': "&quot;", "\n": "&#xA;", "\t": "&#x9;"})
    return escape(value, entities)


def xml_lines(mapping, indent=1):
    lines = []
    for key, value in mapping.items():
        name = xml_escape(key, attribute=True)
        prefix = "  " * indent + f'<entry name="{name}"'
        if isinstance(value, dict):
            if value:
                lines.append(prefix + ' type="object">')
                lines.extend(xml_lines(value, indent + 1))
                lines.append("  " * indent + "</entry>")
            else:
                lines.append(prefix + ' type="object" />')
        elif value is None:
            lines.append(prefix + ' type="null" />')
        elif isinstance(value, str):
            if value:
                lines.append(prefix + ">" + xml_escape(value) + "</entry>")
            else:
                lines.append(prefix + " />")
        else:
            raise ValueError(f"Unsupported XML value at {key}")
    return lines


def color_variable(name):
    if not re.fullmatch(r"[A-Za-z0-9_.-]+", name):
        raise ValueError(f"Unsupported color name: {name}")
    return "--color-" + name.replace(".", "-")


def to_css(palette):
    lines = [f"/* Generated from palette.json. Source: {palette['source']['url']} */", ":root {"]
    seen = set()
    for name, value in palette["colors"].items():
        variable = color_variable(name)
        if variable in seen:
            raise ValueError(f"CSS variable collision: {variable}")
        seen.add(variable)
        if value is None:
            lines.append(f"  /* {variable} has no color (null). */")
        else:
            lines.append(f"  {variable}: {value};")
    for role in ROLES:
        lines.append(f"  --{role}: var({color_variable(palette['roles'][role])});")
    return "\n".join(lines + ["}", ""])


def variant_label(family, variant):
    return "Default (dark context)" if family == "nord" else variant.replace("-", " ").title()


def color_group(family, name):
    lower = name.lower()
    if family == "catppuccin":
        if lower.startswith(("text", "subtext", "overlay")):
            return "Text and overlays"
        if lower.startswith(("surface", "base", "mantle", "crust")):
            return "Surfaces"
        return "Accents"
    if family == "everforest":
        if re.match(r"^bg(_dim|\d+)$", lower):
            return "Backgrounds"
        if lower.startswith("bg_"):
            return "Background accents"
        if lower.startswith(("fg", "statusline")):
            return "Foreground and status"
        return "Grays" if lower.startswith("grey") else "Accents"
    if family == "gruvbox":
        match = re.match(r"^(dark|light|gray)", lower)
        if match:
            return match.group(1).title()
        match = re.match(r"^(bright|neutral|faded)_", lower)
        if match:
            return match.group(1).title() + " accents"
    if family == "kanagawa":
        prefix = "Dragon" if lower.startswith("dragon") else "Lotus" if lower.startswith("lotus") else "Wave and shared"
        if any(hue in lower for hue in ("blue", "aqua", "cyan", "teal")):
            hue = "Blues and aquas"
        elif "green" in lower:
            hue = "Greens"
        elif "red" in lower or "pink" in lower:
            hue = "Reds and pinks"
        elif "yellow" in lower or "orange" in lower:
            hue = "Yellows and oranges"
        elif "violet" in lower:
            hue = "Violets"
        else:
            hue = "Neutrals"
        return f"{prefix}: {hue}"
    if family == "nord":
        number = int(name[4:])
        return "Polar Night" if number <= 3 else "Snow Storm" if number <= 6 else "Frost" if number <= 10 else "Aurora"
    if family == "tokyonight":
        if lower.startswith("terminal."):
            return "Terminal bright" if lower.endswith("_bright") else "Terminal normal"
        match = re.match(r"^(diff|git|rainbow)\.", lower)
        if match:
            return match.group(1).title()
        if lower.startswith("bg"):
            return "Backgrounds"
        if lower.startswith("fg"):
            return "Foregrounds"
        if lower.startswith(("border", "dark", "comment", "terminal_black")) or lower == "black":
            return "Interface details"
        if lower in ("error", "warning", "info", "hint", "todo"):
            return "Diagnostics"
        if lower.startswith(("blue", "cyan", "teal")):
            return "Blues and aquas"
        if lower.startswith("green"):
            return "Greens"
        if lower.startswith(("red", "pink")):
            return "Reds and pinks"
        if lower.startswith(("yellow", "orange")):
            return "Yellows and oranges"
        if lower.startswith(("magenta", "purple")):
            return "Violets"
        return "Other palette colors"
    raise ValueError(f"No group for {family} color {name}")


def swatch_cell(palette, role, swatches, asset_path="assets/swatches"):
    name = palette["roles"][role]
    value = palette["colors"][name]
    identifier = value[1:].lower()
    swatches[identifier] = value
    return f"![{value}]({asset_path}/{identifier}.svg) `{value}` ({name})"


def color_table(palette, swatches):
    groups = {}
    for name, value in palette["colors"].items():
        if value is None:
            continue
        group = color_group(palette["family"], name)
        identifier = value[1:].lower()
        swatches[identifier] = value
        groups.setdefault(group, []).append(
            f"![{value}](../../assets/swatches/{identifier}.svg)&nbsp;`{name}`&nbsp;`{value}`"
        )
    order = []
    if palette["family"] == "kanagawa":
        order = [f"{prefix}: {hue}" for prefix in ("Wave and shared", "Dragon", "Lotus")
                 for hue in ("Neutrals", "Blues and aquas", "Greens", "Reds and pinks", "Yellows and oranges", "Violets")]
    elif palette["family"] == "tokyonight":
        order = ["Backgrounds", "Foregrounds", "Interface details", "Blues and aquas", "Greens",
                 "Reds and pinks", "Yellows and oranges", "Violets", "Other palette colors",
                 "Diagnostics", "Diff", "Git", "Rainbow", "Terminal normal", "Terminal bright"]
    ordered_groups = [group for group in order if group in groups]
    ordered_groups.extend(group for group in groups if group not in order)
    lines = ["| Group | Colors |", "| --- | --- |"]
    for group in ordered_groups:
        entries = groups[group]
        pages = (len(entries) + 13) // 14
        for offset in range(0, len(entries), 14):
            label = f"{group} ({offset // 14 + 1}/{pages})" if pages > 1 else group
            lines.append(f"| {label} | {' &middot; '.join(entries[offset:offset + 14])} |")
    return lines + [""]


def read_palette(path, family, variant):
    def unique_object(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError(f"Duplicate JSON key {key}: {path}")
            result[key] = value
        return result

    with path.open(encoding="utf-8") as file:
        palette = json.load(file, object_pairs_hook=unique_object)
    if palette.get("family") != family or palette.get("variant") != variant:
        raise ValueError(f"Identity mismatch: {path}")
    if palette.get("appearance") not in ("dark", "light"):
        raise ValueError(f"Invalid appearance: {path}")
    source = palette.get("source", {})
    if not all(source.get(key) for key in ("url", "role_url", "license")) or not palette.get("role_notes"):
        raise ValueError(f"Missing provenance: {path}")
    colors = palette.get("colors", {})
    if not colors:
        raise ValueError(f"Empty palette: {path}")
    for key, value in colors.items():
        if value is not None and (not isinstance(value, str) or not re.fullmatch(r"#[0-9A-F]{6}", value)):
            raise ValueError(f"Invalid color {key}: {path}")
    for role in ROLES:
        key = palette.get("roles", {}).get(role)
        if not key or not colors.get(key):
            raise ValueError(f"Missing role {role}: {path}")
    return palette


def generate(root=ROOT, check=False):
    root = Path(root)
    expected = {}
    swatches = {}

    def add_output(path, content):
        if path in expected:
            raise ValueError(f"Duplicate output: {path}")
        expected[path] = content.replace("\r\n", "\n")

    actual = list((root / "palettes").rglob("palette.json"))
    if len(actual) != sum(len(item[2]) for item in FAMILIES.values()):
        raise ValueError(f"Unexpected canonical palette count: {len(actual)}")
    readme = [
        "# ColorSchema", "",
        "ColorSchema is a quick reference for exploring and comparing color palettes. Browse the key colors below, or explore each family's full palette and downloadable formats.", "",
        "Primary and secondary are selected accents for comparison, not necessarily official UI roles. Text and background reflect each variant's default context.", "",
    ]
    for family, (title, upstream, variants) in FAMILIES.items():
        readme.extend([f"## [{title}](palettes/{family}/README.md)", "",
                       "| Variant | Primary | Secondary | Text | Background |",
                       "| --- | --- | --- | --- | --- |"])
        page = [f"# {title}", "", f"[Quick reference](../../README.md) &middot; [Upstream source]({upstream})", "",
                FAMILY_INTRODUCTIONS[family], ""]
        shared = family in ("gruvbox", "kanagawa")
        if shared:
            page.extend(["These variants share the same named palette; their selected text, background, and accents differ.", "",
                         "## Variants", "", "| Variant | Primary | Secondary | Text | Background |",
                         "| --- | --- | --- | --- | --- |"])
        shared_colors = None
        downloads = []
        for variant in variants:
            relative = f"palettes/{family}/{variant}"
            path = root / relative / "palette.json"
            palette = read_palette(path, family, variant)
            add_output(f"{relative}/palette.yaml", "# Generated from palette.json; do not edit.\n" + "\n".join(yaml_lines(palette)) + "\n")
            add_output(f"{relative}/palette.xml", "\n".join(['<?xml version="1.0" encoding="utf-8"?>', "<palette>"] + xml_lines(palette) + ["</palette>", ""]))
            add_output(f"{relative}/palette.css", to_css(palette))
            label = variant_label(family, variant)
            cells = [swatch_cell(palette, role, swatches) for role in ROLES]
            readme.append(f"| [{label}]({relative}/) | {' | '.join(cells)} |")
            links = " &middot; ".join(f"[{format.upper()}]({variant}/palette.{format})" for format in ("json", "yaml", "xml", "css"))
            if shared:
                if shared_colors is None:
                    shared_colors = palette["colors"]
                    shared_palette = palette
                elif list(shared_colors.items()) != list(palette["colors"].items()):
                    raise ValueError(f"Shared palette differs: {path}")
                cells = [swatch_cell(palette, role, swatches, "../../assets/swatches") for role in ROLES]
                page.append(f"| [{label}]({variant}/) | {' | '.join(cells)} |")
                downloads.append(f"- {label}: {links}")
            else:
                page.extend([f"## {label}", "", links, ""])
                page.extend(color_table(palette, swatches))
        if shared:
            page.extend(["", "### Download formats", ""] + downloads + ["", "## Full palette", ""])
            if family == "kanagawa":
                page.extend(["Groups follow the color names, not exclusive variant usage; colors may be shared across themes.", ""])
            page.extend(color_table(shared_palette, swatches))
        add_output(f"palettes/{family}/README.md", "\n".join(page).rstrip() + "\n")
        readme.append("")
    readme.extend([
        "## Using and maintaining the palettes", "",
        "- Canonical JSON, generated formats, provenance, and role mappings are documented in [the palette guide](docs/palettes.md).",
        "- Existing pre-overhaul paths changed; see the [migration guide](docs/palettes.md#migration).",
        "- Project and upstream license notices are listed in [licenses](licenses/README.md).",
    ])
    add_output("README.md", "\n".join(readme) + "\n")
    for identifier, value in swatches.items():
        add_output(f"assets/swatches/{identifier}.svg", f'<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16"><rect width="16" height="16" rx="3" fill="{value}"/></svg>\n')

    generated = [path for path in (root / "palettes").rglob("*")
                 if path.is_file() and (path.name in ("palette.yaml", "palette.xml", "palette.css")
                                        or (path.name == "README.md" and path.parent.parent == root / "palettes"))]
    generated.extend((root / "assets" / "swatches").glob("*.svg"))
    stale = sorted(str(path.relative_to(root)) for path in generated if path.relative_to(root).as_posix() not in expected)
    if stale:
        raise ValueError("Unexpected generated files; remove them explicitly: " + ", ".join(stale))
    differences = []
    for relative, content in expected.items():
        path = root / relative
        if not path.is_file() or path.read_bytes() != content.encode("utf-8"):
            if check:
                differences.append(relative)
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(content.encode("utf-8"))
    if differences:
        raise ValueError("Generated files differ: " + ", ".join(sorted(differences)))
    print(f"{'Checked' if check else 'Generated'} {len(expected)} files from {len(actual)} palettes.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="check generated files without writing")
    args = parser.parse_args()
    try:
        generate(check=args.check)
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
