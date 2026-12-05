# Palette data and maintenance

Every `palettes/<family>/<variant>/palette.json` is the canonical record for a
variant. The adjacent YAML, XML, and CSS files, root and family README pages,
and local SVG swatches are generated from these records. Each family page
shows all named colors in compact grouped rows, with swatches and hex values.
Gruvbox and Kanagawa show their shared palettes once rather than repeating
them for every variant, with a summary of the variant roles above. Kanagawa's
groups use color names for navigation, not exclusive theme usage. Long groups
are split into rows of at most 14 colors to keep the visual reference readable.

## Data model

- `family`, `variant`, and `appearance` identify the palette.
- `source.url` links to the exact upstream revision used for the color values;
  `source.role_url` links to the source used for role assignments.
  `source.license` identifies the upstream license.
- `colors` maps upstream color names to uppercase six-digit RGB hex values.
  A null value means the upstream entry has no color, such as `NONE`; it is not
  a black or transparent color. Nested Tokyo Night names use dotted paths
  (for example `git.add` and `terminal.blue`); rainbow entries use one-based
  indices.
- `roles` maps `primary`, `secondary`, `text`, and `background` to keys in
  `colors`. All four must resolve to a color. `role_notes` explains the
  selection: upstream foreground and background are used where defined, while
  primary and secondary are comparison accents and are not necessarily
  upstream-defined UI roles.

Kanagawa exposes a shared named palette for all three themes, and Gruvbox
exposes a shared base palette with appearance- and contrast-dependent role
mappings. Each of their variants therefore contains that family's complete
base palette. Everforest combines the relevant background and foreground
palettes for each contrast and appearance. Tokyo Night uses upstream's
pre-resolved default exports, including derived colors; Day uses its upstream
default light settings. Nord is one palette shown in the recommended dark
context; its four color groups are not separate variants.

YAML preserves the JSON data model. XML represents each field as an `entry`
with a `name` attribute; nested maps have `type="object"`, and nulls have
`type="null"`. CSS projects color entries into `--color-<name>` custom
properties, replacing dots in names with hyphens, and roles into `--primary`,
`--secondary`, `--text`, and `--background` references. Missing colors become
comments, not CSS declarations. Metadata is available in JSON, YAML, and XML;
CSS includes the source URL in a comment.

## Regeneration

Install [Python 3.8 or newer](https://www.python.org/downloads/). No additional
packages or PowerShell installation are required. From the repository root:

```sh
python3 scripts/generate.py
python3 scripts/generate.py --check
python3 scripts/test.py
```

On Windows, use `python` instead of `python3` if that is the installed command.
Alternatively, the Bash entry points select an available Python 3 interpreter:

```bash
bash scripts/generate.sh
bash scripts/generate.sh --check
bash scripts/test.sh
```

`generate` updates generated formats, READMEs and swatches; its check mode
reports differences without writing files. `test` first checks generated
output, then validates the palettes, exports, links, swatches and regression
cases. Both commands return a nonzero exit status on errors. The Bash entry
points can also be called from another working directory.

The former `scripts/generate.ps1` and `scripts/test.ps1` commands have been
replaced by the Python commands above.

Edit canonical JSON rather than generated files. When adding a variant, update
the expected family and variant lists in the generator and tests, provide
pinned sources and license notices, and select and explain the four roles.
The generator rejects invalid colors, unresolved roles, collisions in CSS
names, missing variants, and unexpected generated files. When a color or
variant is removed, explicitly remove any reported stale generated files.

## Migration

Old paths such as `kanagawa/kanagawa.json` and `tokyonight/tokyonight.css`
were replaced by `palettes/<family>/<variant>/palette.<format>`. Choose the
variant explicitly; the old files are not maintained as compatibility copies.
The old files mixed different schemas and sometimes contained invalid JSON,
XML, or YAML, so consumers should adopt the new schema rather than only
changing the path.
