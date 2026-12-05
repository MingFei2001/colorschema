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

function Swatch-Cell($palette, [string]$role) {
    $name = $palette.roles[$role]
    $hex = $palette.colors[$name]
    $id = $hex.Substring(1).ToLowerInvariant()
    $swatches[$id] = $hex
    return "![${hex}](assets/swatches/$id.svg) ``$hex`` ($name)"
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
    'Select a variant for its full palette in JSON, YAML, XML, and CSS.',
    ''
) | ForEach-Object { $readme.Add($_) }

$actualFiles = @(Get-ChildItem (Join-Path $root 'palettes') -Recurse -File -Filter 'palette.json')
if ($actualFiles.Count -ne 24) { throw "Expected 24 canonical palettes; found $($actualFiles.Count)" }
foreach ($family in $families.Keys) {
    $readme.Add("## [$($families[$family][0])]($($families[$family][1]))")
    $readme.Add('')
    $readme.Add('| Variant | Primary | Secondary | Text | Background |')
    $readme.Add('| --- | --- | --- | --- | --- |')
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
        $label = [Globalization.CultureInfo]::InvariantCulture.TextInfo.ToTitleCase($variant.Replace('-', ' '))
        if ($family -eq 'nord') { $label = 'Default (dark context)' }
        $cells = foreach ($role in @('primary','secondary','text','background')) { Swatch-Cell $p $role }
        $readme.Add("| [$label]($relative/) | $($cells -join ' | ') |")
    }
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
