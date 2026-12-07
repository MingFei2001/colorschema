# ColorSchema rebuild and quick reference

This is the historical overhaul plan. Its proposed steps and original-state
assessment describe the repository before the overhaul, not its current state.
See [the palette guide](palettes.md) for the current layout and workflow.

## Goal and decisions

Rebuild the repository as a consistent, source-backed reference for all officially documented variants of Catppuccin, Everforest, Gruvbox, Kanagawa, Nord, and Tokyo Night. The root README should answer the common question "what are the primary, secondary, text, and background colors?" without requiring readers to open a palette file.

The existing files are not the authority: replace their contents with information verified against the official projects. Preserve full official named palettes, not just the four summary colors. Use canonical JSON and generate YAML, XML, and CSS. Reorganize into family/variant directories; old paths may break. Do not retain compatibility copies. Incomplete information belongs in format files, not as incomplete entries in the README.

## First step: share the plan and branch

The user wants to work and experiment from another machine. First copy this plan into `docs/overhaul-plan.md`, commit that plan on this session's existing worktree branch, and publish that commit to a new remote branch named `colorschema-overhaul` on `origin`. The remote branch was not present when checked; recheck immediately before publishing and do not overwrite an existing branch. Keep this session on its app-managed branch; the published branch is a separate Git ref initially pointing to the same commit, not a local branch switch. Tell the user the remote branch name and that subsequent updates must be pushed explicitly, coordinating concurrent work without force-pushing over their changes. Do not begin the palette overhaul as part of this initial branch-sharing step.

## Original state

- The root README lists Catppuccin, which is absent, and omits the existing Nord folder.
- Gruvbox's four format files are empty and its README has an empty author link.
- Everforest, Kanagawa, and Tokyo Night JSON files begin with comments and therefore are not strict JSON; Everforest and Kanagawa XML place a comment before the XML declaration and do not parse as XML. Kanagawa YAML uses unresolved aliases rather than valid references.
- Formats and naming differ across schemes. Existing values need upstream verification: for example, the unlabelled Everforest `bgO` value matches upstream's hard-contrast `bg0`, not its default medium-contrast background.
- Individual README files use remote placeholder-image swatches. There is no existing build or validation framework.

## Proposed organization

```text
README.md
LICENSE
docs/
  overhaul-plan.md        # shareable implementation plan
palettes/
  catppuccin/
    mocha/
      palette.json        # canonical, hand-maintained source
      palette.yaml        # generated
      palette.xml         # generated
      palette.css         # generated
    latte/ ...
  nord/
    default/
      palette.json
      palette.yaml
      palette.xml
      palette.css
  everforest/ ...
  gruvbox/ ...
  kanagawa/ ...
  tokyonight/ ...
assets/
  swatches/               # generated, local, reusable swatches
scripts/                  # generator and validation
```

Use stable lowercase slugs. Keep each variant's files together, and link each README row to its directory and formats. Remove obsolete family READMEs and empty placeholders after migrating the information; include a concise migration note showing how old paths map to new ones. The old paths intentionally won't work.

## Data model and sources

1. Establish exact variant coverage from official documentation/source, recording a source URL, version or commit, and license/attribution for each imported family. Initial documented sets to verify at implementation: Catppuccin Latte, Frappé, Macchiato, and Mocha; Everforest dark/light each with hard/medium/soft contrast; Gruvbox dark/light each with hard/medium/soft contrast; Kanagawa Wave, Dragon, and Lotus; Tokyo Night Moon, Storm, Night, and Day; Nord's single named palette as `default`. Nord's four named color groups are not four variants. Do not invent variants or infer colors without checking upstream.
2. Verify redistribution and attribution requirements of every official source before copying data. Record provenance at family/variant level, including exact source revision and any required notices; retain this repository's license without implying that upstream assets share it.
3. Give every variant the same JSON structure: identity (`family`, `variant`, `appearance`), source metadata, a `colors` map containing all official named colors for that variant, and `roles` with `primary`, `secondary`, `text`, and `background`. Roles refer to color names rather than duplicate hex values; record mapping rationale and source provenance. Define roles as primary/secondary accent colors and default foreground/background, not necessarily application button colors.
4. Prefer roles explicitly defined upstream. Where upstream has no equivalent, select existing official colors consistently using documented per-family rationale; never claim those selections are official semantic labels. Where values depend on configuration or transformations, use the official default configuration, document it, and verify resolved values. Handle Nord as its official palette with a documented default dark-context mapping, rather than inventing official variants.
5. Represent genuinely unavailable non-core source data explicitly in format data (JSON/YAML null, XML marked unavailable, and a CSS comment with no invalid declaration). Require all four README roles to resolve to actual official palette colors; if any selected variant cannot meet that requirement, stop and surface the blocker rather than inventing hex codes or publishing an incomplete row. Use deterministic namespacing/escaping for CSS variables and detect collisions.
6. Generate each format deterministically from the JSON, preserving the same semantic data where the format supports it. Document the CSS projection (custom properties for named colors and resolved roles, metadata/absence as comments). Do not carry forward old application-specific schemas or inferred colors as though they were upstream palette definitions.

Official starting references:
- Catppuccin: https://github.com/catppuccin/palette
- Everforest: https://github.com/sainnhe/everforest/blob/master/palette.md
- Gruvbox: https://github.com/morhetz/gruvbox
- Kanagawa: https://github.com/rebelot/kanagawa.nvim
- Nord: https://www.nordtheme.com/docs/colors-and-palettes/
- Tokyo Night: https://github.com/folke/tokyonight.nvim

## README design

Lead with the quick reference: one section per family, one row per actual variant, and consistent **Variant | Primary | Secondary | Text | Background** columns. Each color cell contains an accessible local swatch and a copyable hex code; include the official color name in the cell or adjacent mapping so readers can see what was selected. Explain once that primary/secondary are comparison accents, not universally defined upstream roles. Link family headings to official sources and variant names to local files. Keep format and contribution instructions short and below the tables.

Illustrative row, using Nord's documented dark-context plain text and UI recommendations:

| Variant | Primary | Secondary | Text | Background |
|---|---|---|---|---|
| Default (dark context) | swatch `#88C0D0` (nord8) | swatch `#81A1C1` (nord9) | swatch `#ECEFF4` (nord6) | swatch `#2E3440` (nord0) |

Actual Markdown will embed local swatch assets rather than the word “swatch.” Generate these assets and the README table from canonical data to avoid drift. No placeholders, unavailable-status indicators, or speculative variants in the README; completeness is enforced before publishing.

## Implementation todos

1. Commit the shareable plan and publish the new remote overhaul branch, without implementing the overhaul.
2. When implementation is explicitly started, inventory official sources and licenses; resolve official variant sets, default configuration, color names and values, and semantic role mappings.
3. Define and document the canonical schema, output projections, missing-data representation, naming, and generation workflow.
4. Replace legacy content with verified canonical JSON for all selected families and variants; preserve source attribution and required notices.
5. Generate matching YAML, XML, CSS, local swatches, and the consistent root README; reorganize directories and document the breaking path migration.
6. Add focused automated validation and verify the generated reference and repository.

## Verification

- Check every expected official variant is present, unique, and source-backed; compare full palette names and hex values against pinned upstream references, including contrast/configuration resolution.
- Strictly parse every JSON, YAML, and XML output; validate CSS syntax/variable names and ensure required roles resolve. Round-trip/compare each output's represented colors and roles against canonical data, including missing-value handling and naming collisions.
- Confirm each README row, role name, hex code, local link, and SVG swatch matches the canonical source; exercise light and dark variants and verify GitHub Markdown rendering of the local images. No external image service should be required.
- Run generation twice and require no diff on the second run. Document the required runtime, installation, regeneration, and validation commands. Avoid introducing a framework beyond what the generator and format parsing require.

## Linux verification

Verified on 2026-12-07 with Debian GNU/Linux 13 (trixie) and Python 3.13.5:

- `bash scripts/generate.sh --check` and `bash scripts/test.sh` passed both from
  the repository root and when invoked by absolute path from another directory.
- Two consecutive runs of `bash scripts/generate.sh` left the checked-in output
  unchanged, including line endings.
- Both Bash entry points reported missing Python and invalid arguments with
  nonzero exit codes. In an isolated copy without palette data, both propagated
  their Python scripts' failure exit codes.
- In a temporary copy, check mode detected missing outputs; regeneration
  reproduced sample YAML, XML, CSS, README, and SVG files byte-for-byte.
  The generation check and all seven tests then passed in that copy.
