param([switch]$Check)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$utf8 = [Text.UTF8Encoding]::new($false)
$expected = @{}
$swatches = @{}

function Add-Output([string]$path, [string]$content) {
    $full = Join-Path $root $path
    if ($expected.ContainsKey($full)) { throw "Duplicate output: $path" }
    $expected[$full] = $content.Replace("`r`n", "`n")
}

function Quote-Yaml([string]$value) {
    return ConvertTo-Json -InputObject $value -Compress
}

function To-Yaml($value, [int]$indent = 0) {
    $lines = [Collections.Generic.List[string]]::new()
    foreach ($key in $value.Keys) {
        $prefix = (' ' * $indent) + (Quote-Yaml $key) + ':'
        $item = $value[$key]
        if ($item -is [Collections.IDictionary]) {
            $lines.Add($prefix)
            $lines.Add((To-Yaml $item ($indent + 2)))
        } elseif ($null -eq $item) {
            $lines.Add("$prefix null")
        } elseif ($item -is [string]) {
            $lines.Add("$prefix $(Quote-Yaml $item)")
        } else {
            throw "Unsupported YAML value at $key"
        }
    }
    return $lines -join "`n"
}

function Write-XmlEntries($writer, $value) {
    foreach ($key in $value.Keys) {
        $writer.WriteStartElement('entry')
        $writer.WriteAttributeString('name', $key)
        $item = $value[$key]
        if ($item -is [Collections.IDictionary]) {
            $writer.WriteAttributeString('type', 'object')
            Write-XmlEntries $writer $item
        } elseif ($null -eq $item) {
            $writer.WriteAttributeString('type', 'null')
        } elseif ($item -is [string]) {
            $writer.WriteString($item)
        } else {
            throw "Unsupported XML value at $key"
        }
        $writer.WriteEndElement()
    }
}

function To-Xml($palette) {
    $stream = [IO.MemoryStream]::new()
    $settings = [Xml.XmlWriterSettings]::new()
    $settings.Encoding = $utf8
    $settings.Indent = $true
    $settings.IndentChars = '  '
    $settings.NewLineChars = "`n"
    $writer = [Xml.XmlWriter]::Create($stream, $settings)
    try {
        $writer.WriteStartDocument()
        $writer.WriteStartElement('palette')
        Write-XmlEntries $writer $palette
        $writer.WriteEndElement()
        $writer.WriteEndDocument()
        $writer.Flush()
        return $utf8.GetString($stream.ToArray()) + "`n"
    } finally {
        $writer.Dispose()
        $stream.Dispose()
    }
}

function Color-Variable([string]$name) {
    if ($name -notmatch '^[A-Za-z0-9_.-]+$') { throw "Unsupported color name: $name" }
    return '--color-' + $name.Replace('.', '-')
}

function To-Css($palette) {
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add("/* Generated from palette.json. Source: $($palette.source.url) */")
    $lines.Add(':root {')
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($name in $palette.colors.Keys) {
        $variable = Color-Variable $name
        if (!$seen.Add($variable)) { throw "CSS variable collision: $variable" }
        if ($null -eq $palette.colors[$name]) {
            $lines.Add("  /* $variable has no color (null). */")
        } else {
            $lines.Add("  ${variable}: $($palette.colors[$name]);")
        }
    }
    foreach ($role in @('primary','secondary','text','background')) {
        $variable = Color-Variable $palette.roles[$role]
        $lines.Add("  --${role}: var($variable);")
    }
    $lines.Add('}')
    return ($lines -join "`n") + "`n"
}

function Swatch-Cell($palette, [string]$role, [string]$assetPath = 'assets/swatches') {
    $name = $palette.roles[$role]
    $hex = $palette.colors[$name]
    $id = $hex.Substring(1).ToLowerInvariant()
    $swatches[$id] = $hex
    return "![${hex}]($assetPath/$id.svg) ``$hex`` ($name)"
}

function Variant-Label([string]$family, [string]$variant) {
    if ($family -eq 'nord') { return 'Default (dark context)' }
    return [Globalization.CultureInfo]::InvariantCulture.TextInfo.ToTitleCase($variant.Replace('-', ' '))
}

function Color-Group([string]$family, [string]$name) {
    switch ($family) {
        'catppuccin' {
            if ($name -match '^(text|subtext|overlay)') { return 'Text and overlays' }
            if ($name -match '^(surface|base|mantle|crust)') { return 'Surfaces' }
            return 'Accents'
        }
        'everforest' {
            if ($name -match '^bg(_dim|\d+)$') { return 'Backgrounds' }
            if ($name -match '^bg_') { return 'Background accents' }
            if ($name -match '^(fg|statusline)') { return 'Foreground and status' }
            if ($name -match '^grey') { return 'Grays' }
            return 'Accents'
        }
        'gruvbox' {
            if ($name -match '^(dark|light|gray)') {
                return [Globalization.CultureInfo]::InvariantCulture.TextInfo.ToTitleCase($Matches[1])
            }
            if ($name -match '^(bright|neutral|faded)_') {
                return [Globalization.CultureInfo]::InvariantCulture.TextInfo.ToTitleCase($Matches[1]) + ' accents'
            }
        }
        'kanagawa' {
            $prefix = if ($name -match '^dragon') { 'Dragon' }
                elseif ($name -match '^lotus') { 'Lotus' }
                else { 'Wave and shared' }
            $hue = if ($name -match 'blue|aqua|cyan|teal') { 'Blues and aquas' }
                elseif ($name -match 'green') { 'Greens' }
                elseif ($name -match 'red|pink') { 'Reds and pinks' }
                elseif ($name -match 'yellow|orange') { 'Yellows and oranges' }
                elseif ($name -match 'violet') { 'Violets' }
                else { 'Neutrals' }
            return "${prefix}: $hue"
        }
        'nord' {
            $number = [int]$name.Substring(4)
            if ($number -le 3) { return 'Polar Night' }
            if ($number -le 6) { return 'Snow Storm' }
            if ($number -le 10) { return 'Frost' }
            return 'Aurora'
        }
        'tokyonight' {
            if ($name -match '^terminal\..*_bright$') { return 'Terminal bright' }
            if ($name -match '^terminal\.') { return 'Terminal normal' }
            if ($name -match '^(diff|git|rainbow)\.') {
                return [Globalization.CultureInfo]::InvariantCulture.TextInfo.ToTitleCase($Matches[1])
            }
            if ($name -match '^bg') { return 'Backgrounds' }
            if ($name -match '^fg') { return 'Foregrounds' }
            if ($name -match '^(border|dark|comment|terminal_black|black$)') { return 'Interface details' }
            if ($name -match '^(error|warning|info|hint|todo)$') { return 'Diagnostics' }
            if ($name -match '^(blue|cyan|teal)') { return 'Blues and aquas' }
            if ($name -match '^green') { return 'Greens' }
            if ($name -match '^(red|pink)') { return 'Reds and pinks' }
            if ($name -match '^(yellow|orange)') { return 'Yellows and oranges' }
            if ($name -match '^(magenta|purple)') { return 'Violets' }
            return 'Other palette colors'
        }
    }
    throw "No group for $family color $name"
}

function Add-Color-Table($lines, $palette) {
    $groups = [ordered]@{}
    foreach ($name in $palette.colors.Keys) {
        $hex = $palette.colors[$name]
        if ($null -eq $hex) { continue }
        $group = Color-Group $palette.family $name
        if (!$groups.Contains($group)) { $groups[$group] = [Collections.Generic.List[string]]::new() }
        $id = $hex.Substring(1).ToLowerInvariant()
        $swatches[$id] = $hex
        $groups[$group].Add("![${hex}](../../assets/swatches/$id.svg)&nbsp;``$name``&nbsp;``$hex``")
    }
    $lines.Add('| Group | Colors |')
    $lines.Add('| --- | --- |')
    $preferredOrder = switch ($palette.family) {
        'kanagawa' {
            foreach ($prefix in @('Wave and shared', 'Dragon', 'Lotus')) {
                foreach ($hue in @('Neutrals', 'Blues and aquas', 'Greens', 'Reds and pinks', 'Yellows and oranges', 'Violets')) {
                    "${prefix}: $hue"
                }
            }
        }
        'tokyonight' {
            'Backgrounds', 'Foregrounds', 'Interface details', 'Blues and aquas', 'Greens',
            'Reds and pinks', 'Yellows and oranges', 'Violets', 'Other palette colors',
            'Diagnostics', 'Diff', 'Git', 'Rainbow', 'Terminal normal', 'Terminal bright'
        }
    }
    $orderedGroups = @($preferredOrder | Where-Object { $groups.Contains($_) }) +
        @($groups.Keys | Where-Object { $_ -notin $preferredOrder })
    foreach ($group in $orderedGroups) {
        $entries = $groups[$group]
        $pages = [int][Math]::Ceiling($entries.Count / 14)
        for ($offset = 0; $offset -lt $entries.Count; $offset += 14) {
            $label = if ($pages -gt 1) { "$group ($([int]($offset / 14) + 1)/$pages)" } else { $group }
            $chunk = $entries.GetRange($offset, [Math]::Min(14, $entries.Count - $offset))
            $lines.Add("| $label | $($chunk -join ' &middot; ') |")
        }
    }
    $lines.Add('')
}

$families = [ordered]@{
    catppuccin = @('Catppuccin', 'https://github.com/catppuccin/palette')
    everforest = @('Everforest', 'https://github.com/sainnhe/everforest')
    gruvbox = @('Gruvbox', 'https://github.com/morhetz/gruvbox')
    kanagawa = @('Kanagawa', 'https://github.com/rebelot/kanagawa.nvim')
    nord = @('Nord', 'https://www.nordtheme.com/docs/colors-and-palettes/')
    tokyonight = @('Tokyo Night', 'https://github.com/folke/tokyonight.nvim')
}
$variantSets = [ordered]@{
    catppuccin = @('latte','frappe','macchiato','mocha')
    everforest = @('dark-hard','dark-medium','dark-soft','light-hard','light-medium','light-soft')
    gruvbox = @('dark-hard','dark-medium','dark-soft','light-hard','light-medium','light-soft')
    kanagawa = @('wave','dragon','lotus')
    nord = @('default')
    tokyonight = @('moon','storm','night','day')
}
$readme = [Collections.Generic.List[string]]::new()
@(
    '# ColorSchema',
    '',
    'A quick reference for official color palettes. Each swatch includes a copyable hex code and its upstream color name.',
    '',
    '**Primary** and **secondary** are comparison accents, not universal upstream UI roles. Text and background represent each variant''s default context. See each JSON file for the exact source and mapping rationale.',
    '',
    'Select a family for its full visual palette, or a variant for JSON, YAML, XML, and CSS files.',
    ''
) | ForEach-Object { $readme.Add($_) }

$actualFiles = @(Get-ChildItem (Join-Path $root 'palettes') -Recurse -File -Filter 'palette.json')
if ($actualFiles.Count -ne 24) { throw "Expected 24 canonical palettes; found $($actualFiles.Count)" }
foreach ($family in $families.Keys) {
    $readme.Add("## [$($families[$family][0])](palettes/$family/README.md)")
    $readme.Add('')
    $readme.Add('| Variant | Primary | Secondary | Text | Background |')
    $readme.Add('| --- | --- | --- | --- | --- |')
    $familyPage = [Collections.Generic.List[string]]::new()
    $familyPage.Add("# $($families[$family][0])")
    $familyPage.Add('')
    $familyPage.Add("[Quick reference](../../README.md) &middot; [Upstream source]($($families[$family][1]))")
    $familyPage.Add('')
    $familyPage.Add('Each group is one row. Swatches show the named colors and copyable hex values from the canonical palettes.')
    $familyPage.Add('')
    $shared = $family -in @('gruvbox','kanagawa')
    if ($shared) {
        $familyPage.Add('These variants share the same named palette; their selected text, background, and accents differ.')
        $familyPage.Add('')
        $familyPage.Add('## Variants')
        $familyPage.Add('')
        $familyPage.Add('| Variant | Primary | Secondary | Text | Background |')
        $familyPage.Add('| --- | --- | --- | --- | --- |')
    }
    $sharedPalette = $null
    $sharedDownloads = [Collections.Generic.List[string]]::new()
    foreach ($variant in $variantSets[$family]) {
        $relative = "palettes/$family/$variant"
        $path = Join-Path $root "$($relative.Replace('/', [IO.Path]::DirectorySeparatorChar))\palette.json"
        if (!(Test-Path -LiteralPath $path)) { throw "Missing $path" }
        $p = Get-Content -Raw -LiteralPath $path | ConvertFrom-Json -AsHashtable
        if ($p.family -cne $family -or $p.variant -cne $variant) { throw "Identity mismatch: $path" }
        if ($p.appearance -notin @('dark','light')) { throw "Invalid appearance: $path" }
        if (!$p.source.url -or !$p.source.role_url -or !$p.source.license -or !$p.role_notes) { throw "Missing provenance: $path" }
        if ($p.colors.Count -eq 0) { throw "Empty palette: $path" }
        foreach ($key in $p.colors.Keys) {
            $value = $p.colors[$key]
            if ($null -ne $value -and $value -cnotmatch '^#[0-9A-F]{6}$') { throw "Invalid color ${key}: $path" }
        }
        foreach ($role in @('primary','secondary','text','background')) {
            $key = $p.roles[$role]
            if (!$key -or !$p.colors.Contains($key) -or !$p.colors[$key]) { throw "Missing role ${role}: $path" }
        }
        Add-Output "$relative/palette.yaml" ("# Generated from palette.json; do not edit.`n" + (To-Yaml $p) + "`n")
        Add-Output "$relative/palette.xml" (To-Xml $p)
        Add-Output "$relative/palette.css" (To-Css $p)
        $label = Variant-Label $family $variant
        $cells = foreach ($role in @('primary','secondary','text','background')) { Swatch-Cell $p $role }
        $readme.Add("| [$label]($relative/) | $($cells -join ' | ') |")
        if ($shared) {
            if ($null -eq $sharedPalette) {
                $sharedPalette = $p
            } elseif ((ConvertTo-Json -InputObject $p.colors -Depth 10 -Compress) -cne (ConvertTo-Json -InputObject $sharedPalette.colors -Depth 10 -Compress)) {
                throw "Shared palette differs: $path"
            }
            $familyCells = foreach ($role in @('primary','secondary','text','background')) { Swatch-Cell $p $role '../../assets/swatches' }
            $familyPage.Add("| [$label]($variant/) | $($familyCells -join ' | ') |")
            $sharedDownloads.Add("- $label`: [JSON]($variant/palette.json) &middot; [YAML]($variant/palette.yaml) &middot; [XML]($variant/palette.xml) &middot; [CSS]($variant/palette.css)")
        } else {
            $familyPage.Add("## $label")
            $familyPage.Add('')
            $familyPage.Add("[JSON]($variant/palette.json) &middot; [YAML]($variant/palette.yaml) &middot; [XML]($variant/palette.xml) &middot; [CSS]($variant/palette.css)")
            $familyPage.Add('')
            Add-Color-Table $familyPage $p
        }
    }
    if ($shared) {
        $familyPage.Add('')
        $familyPage.Add('### Download formats')
        $familyPage.Add('')
        foreach ($download in $sharedDownloads) { $familyPage.Add($download) }
        $familyPage.Add('')
        $familyPage.Add('## Full palette')
        $familyPage.Add('')
        if ($family -eq 'kanagawa') {
            $familyPage.Add('Groups follow the color names, not exclusive variant usage; colors may be shared across themes.')
            $familyPage.Add('')
        }
        Add-Color-Table $familyPage $sharedPalette
    }
    Add-Output "palettes/$family/README.md" (($familyPage -join "`n").TrimEnd() + "`n")
    $readme.Add('')
}
@(
    '## Using and maintaining the palettes',
    '',
    '- Canonical JSON, generated formats, provenance, and role mappings are documented in [the palette guide](docs/palettes.md).',
    '- Existing pre-overhaul paths changed; see the [migration guide](docs/palettes.md#migration).',
    '- Project and upstream license notices are listed in [licenses](licenses/README.md).'
) | ForEach-Object { $readme.Add($_) }
Add-Output 'README.md' (($readme -join "`n") + "`n")
foreach ($id in $swatches.Keys) {
    $hex = $swatches[$id]
    Add-Output "assets/swatches/$id.svg" "<svg xmlns=`"http://www.w3.org/2000/svg`" width=`"16`" height=`"16`" viewBox=`"0 0 16 16`"><rect width=`"16`" height=`"16`" rx=`"3`" fill=`"$hex`"/></svg>`n"
}

$generated = @(
    Get-ChildItem (Join-Path $root 'palettes') -Recurse -File | Where-Object { $_.Name -in @('palette.yaml','palette.xml','palette.css') }
    Get-ChildItem (Join-Path $root 'palettes') -Directory | ForEach-Object { Get-ChildItem $_.FullName -File -Filter 'README.md' }
    if (Test-Path (Join-Path $root 'assets/swatches')) { Get-ChildItem (Join-Path $root 'assets/swatches') -File -Filter '*.svg' }
)
$stale = @($generated | Where-Object { !$expected.ContainsKey($_.FullName) })
if ($stale.Count) { throw "Unexpected generated files; remove them explicitly: $($stale.FullName -join ', ')" }
$differences = [Collections.Generic.List[string]]::new()
foreach ($path in $expected.Keys) {
    if (!(Test-Path -LiteralPath $path) -or [IO.File]::ReadAllText($path) -cne $expected[$path]) {
        if ($Check) {
            $differences.Add([IO.Path]::GetRelativePath($root, $path))
        } else {
            $parent = Split-Path -Parent $path
            [IO.Directory]::CreateDirectory($parent) | Out-Null
            [IO.File]::WriteAllText($path, $expected[$path], $utf8)
        }
    }
}
if ($differences.Count) { throw "Generated files differ: $($differences -join ', ')" }
Write-Output "$(if ($Check) {'Checked'} else {'Generated'}) $($expected.Count) files from $($actualFiles.Count) palettes."
