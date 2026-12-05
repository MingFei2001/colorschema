$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

function Assert($condition, [string]$message) {
    if (!$condition) { throw $message }
}

function Json-Scalar([string]$text) {
    return ConvertFrom-Json -InputObject $text
}

function Read-YamlSubset([string]$path) {
    $result = [ordered]@{}
    $stack = [Collections.Generic.List[object]]::new()
    $stack.Add($result)
    foreach ($line in [IO.File]::ReadAllLines($path)) {
        if ($line -eq '' -or $line.StartsWith('#')) { continue }
        $m = [regex]::Match($line, '^(?<indent> *)("(?<key>(?:\\.|[^"])*)"):(?: (?<value>null|"(?:\\.|[^"])*"))?$')
        Assert $m.Success "Invalid generated YAML: $path : $line"
        $indent = $m.Groups['indent'].Length
        Assert (($indent % 2) -eq 0) "Invalid YAML indent: $path"
        $depth = [int]($indent / 2)
        Assert ($depth -lt $stack.Count) "Invalid YAML nesting: $path"
        while ($stack.Count -gt $depth + 1) { $stack.RemoveAt($stack.Count - 1) }
        $target = $stack[$depth]
        $key = Json-Scalar ('"' + $m.Groups['key'].Value + '"')
        Assert (!$target.Contains($key)) "Duplicate YAML key $key in $path"
        if (!$m.Groups['value'].Success) {
            $child = [ordered]@{}
            $target[$key] = $child
            $stack.Add($child)
        } elseif ($m.Groups['value'].Value -eq 'null') {
            $target[$key] = $null
        } else {
            $target[$key] = Json-Scalar $m.Groups['value'].Value
        }
    }
    return ,$result
}

function Read-XmlEntries($parent) {
    $result = [ordered]@{}
    foreach ($entry in $parent.ChildNodes) {
        Assert ($entry.NodeType -eq [Xml.XmlNodeType]::Element -and $entry.LocalName -ceq 'entry') 'Unexpected XML element'
        $key = $entry.GetAttribute('name')
        Assert ($key -and !$result.Contains($key)) "Invalid or duplicate XML key $key"
        switch ($entry.GetAttribute('type')) {
            'object' { $result[$key] = Read-XmlEntries $entry }
            'null' { Assert (!$entry.HasChildNodes) "Nonempty null entry $key"; $result[$key] = $null }
            '' { $result[$key] = $entry.InnerText }
            default { throw "Unexpected XML type on $key" }
        }
    }
    return ,$result
}

function Assert-Equivalent($expected, $actual, [string]$message) {
    $left = ConvertTo-Json -InputObject $expected -Depth 30 -Compress
    $right = ConvertTo-Json -InputObject $actual -Depth 30 -Compress
    Assert ($left -ceq $right) $message
}

function Var-Name([string]$name) { '--color-' + $name.Replace('.', '-') }

& (Join-Path $PSScriptRoot 'generate.ps1') -Check
$palettes = @(Get-ChildItem (Join-Path $root 'palettes') -Recurse -Filter 'palette.json' -File)
Assert ($palettes.Count -eq 24) 'Incorrect variant count'
$readme = [IO.File]::ReadAllText((Join-Path $root 'README.md'))
$seenSwatches = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($file in $palettes) {
    $p = Get-Content -Raw -LiteralPath $file.FullName | ConvertFrom-Json -AsHashtable
    $directory = $file.DirectoryName
    $familyPage = [IO.File]::ReadAllText((Join-Path $file.Directory.Parent.FullName 'README.md'))
    Assert ($readme.Contains("palettes/$($p.family)/README.md")) "Missing family link for $($p.family)"
    foreach ($format in @('json','yaml','xml','css')) {
        Assert ($familyPage.Contains("$($p.variant)/palette.$format")) "Missing $format link for $directory"
    }
    if ($p.family -in @('gruvbox','kanagawa')) {
        $section = $familyPage
        $label = [Globalization.CultureInfo]::InvariantCulture.TextInfo.ToTitleCase($p.variant.Replace('-', ' '))
        $summary = [regex]::Match($familyPage, '(?m)^\| \[' + [regex]::Escape($label) + '\]\(' + [regex]::Escape($p.variant) + '/\) \|.*$')
        Assert $summary.Success "Missing variant summary for $directory"
        $cells = foreach ($role in @('primary','secondary','text','background')) {
            $key = $p.roles[$role]
            $hex = $p.colors[$key]
            $id = $hex.Substring(1).ToLowerInvariant()
            "![${hex}](../../assets/swatches/$id.svg) ``$hex`` ($key)"
        }
        Assert ($summary.Value -ceq "| [$label]($($p.variant)/) | $($cells -join ' | ') |") "Incorrect role summary for $directory"
    } else {
        $label = if ($p.family -eq 'nord') { 'Default (dark context)' } else {
            [Globalization.CultureInfo]::InvariantCulture.TextInfo.ToTitleCase($p.variant.Replace('-', ' '))
        }
        $match = [regex]::Match($familyPage, '(?ms)^## ' + [regex]::Escape($label) + '\r?\n(.*?)(?=^## |\z)')
        Assert $match.Success "Missing family section for $directory"
        $section = $match.Groups[1].Value
    }
    foreach ($row in [regex]::Matches($section, '(?m)^\|.*\|$')) {
        $count = [regex]::Matches($row.Value, '!\[').Count
        Assert ($count -le 14) "Crowded palette row in $directory ($count colors)"
    }
    foreach ($name in $p.colors.Keys) {
        $hex = $p.colors[$name]
        if ($null -eq $hex) { continue }
        $id = $hex.Substring(1).ToLowerInvariant()
        $entry = "![${hex}](../../assets/swatches/$id.svg)&nbsp;``$name``&nbsp;``$hex``"
        Assert (([regex]::Matches($section, [regex]::Escape($entry))).Count -eq 1) "Missing or duplicate family swatch $name in $directory"
        $swatch = Join-Path $root 'assets' 'swatches' "$id.svg"
        Assert (Test-Path -LiteralPath $swatch) "Missing family swatch $swatch"
        if ($seenSwatches.Add($id)) {
            $svg = [Xml.XmlDocument]::new()
            $svg.Load($swatch)
            $rect = $svg.SelectSingleNode("//*[local-name()='rect']")
            Assert ($null -ne $rect -and $rect.GetAttribute('fill') -ceq $hex) "Invalid swatch $swatch"
        }
    }
    $yaml = Read-YamlSubset (Join-Path $directory 'palette.yaml')
    Assert-Equivalent $p $yaml "YAML differs from JSON: $directory"
    $doc = [Xml.XmlDocument]::new()
    $doc.Load((Join-Path $directory 'palette.xml'))
    Assert ($doc.DocumentElement.Name -ceq 'palette') "Invalid XML root: $directory"
    $xml = Read-XmlEntries $doc.DocumentElement
    Assert-Equivalent $p $xml "XML differs from JSON: $directory"

    $css = [IO.File]::ReadAllText((Join-Path $directory 'palette.css'))
    $declarations = @{}
    foreach ($m in [regex]::Matches($css, '(?m)^  (?<name>--[A-Za-z0-9_-]+): (?<value>[^;]+);$')) {
        $name = $m.Groups['name'].Value
        Assert (!$declarations.ContainsKey($name)) "Duplicate CSS declaration $name"
        $declarations[$name] = $m.Groups['value'].Value
    }
    foreach ($name in $p.colors.Keys) {
        $var = Var-Name $name
        if ($null -eq $p.colors[$name]) {
            Assert (!$declarations.ContainsKey($var)) "Null color declared in CSS: $var"
        } else {
            Assert ($declarations[$var] -ceq $p.colors[$name]) "Incorrect CSS color $var in $directory"
        }
    }
    foreach ($role in @('primary','secondary','text','background')) {
        $var = Var-Name $p.roles[$role]
        Assert ($declarations["--$role"] -ceq "var($var)") "Incorrect CSS role $role in $directory"
        $hex = $p.colors[$p.roles[$role]]
        $id = $hex.Substring(1).ToLowerInvariant()
        $swatch = Join-Path $root 'assets' 'swatches' "$id.svg"
        Assert (Test-Path -LiteralPath $swatch) "Missing swatch $swatch"
        $svg = [Xml.XmlDocument]::new()
        $svg.Load($swatch)
        $rect = $svg.SelectSingleNode("//*[local-name()='rect']")
        Assert ($null -ne $rect -and $rect.GetAttribute('fill') -ceq $hex) "Invalid swatch $swatch"
        Assert ($readme.Contains("assets/swatches/$id.svg") -and $readme.Contains($hex)) "Missing README color $hex"
        $null = $seenSwatches.Add($id)
    }
    $nonNull = @($p.colors.Values | Where-Object { $null -ne $_ }).Count
    Assert ($declarations.Count -eq $nonNull + 4) "Extra or invalid CSS declarations: $directory"
    Assert ($readme.Contains("palettes/$($p.family)/$($p.variant)/")) "Missing README variant $directory"
}

$examples = @(
    @('catppuccin','mocha','base','#1E1E2E'),
    @('everforest','dark-medium','bg0','#2D353B'),
    @('everforest','light-hard','bg0','#FFFBEF'),
    @('gruvbox','dark-hard','dark0_hard','#1D2021'),
    @('gruvbox','light-soft','light0_soft','#F2E5BC'),
    @('kanagawa','wave','sumiInk3','#1F1F28'),
    @('kanagawa','lotus','lotusWhite3','#F2ECBC'),
    @('nord','default','nord8','#88C0D0'),
    @('tokyonight','day','bg','#E1E2E7'),
    @('tokyonight','night','bg','#1A1B26')
)
foreach ($example in $examples) {
    $path = Join-Path $root 'palettes' $example[0] $example[1] 'palette.json'
    $p = Get-Content -Raw $path | ConvertFrom-Json -AsHashtable
    Assert ($p.colors[$example[2]] -ceq $example[3]) "Upstream example mismatch: $path $($example[2])"
}

$temp = Join-Path ([IO.Path]::GetTempPath()) ("colorschema-test-" + [Guid]::NewGuid().ToString('N'))
try {
    [IO.Directory]::CreateDirectory($temp) | Out-Null
    foreach ($item in @('palettes','assets','scripts','README.md')) {
        Copy-Item -LiteralPath (Join-Path $root $item) -Destination $temp -Recurse
    }
    $script = Join-Path $temp 'scripts' 'generate.ps1'
    $path = Join-Path $temp 'palettes' 'catppuccin' 'mocha' 'palette.json'
    $original = [IO.File]::ReadAllText($path)
    $p = $original | ConvertFrom-Json -AsHashtable
    $p.roles.primary = 'not-a-color'
    [IO.File]::WriteAllText($path, ($p | ConvertTo-Json -Depth 20))
    $rejected = $false
    try { & $script -Check | Out-Null } catch { $rejected = $_.Exception.Message -like '*Missing role primary*' }
    Assert $rejected 'Unresolved roles must be rejected'

    $p = $original | ConvertFrom-Json -AsHashtable
    $p.colors.rosewater = '#123456'
    [IO.File]::WriteAllText($path, ($p | ConvertTo-Json -Depth 20))
    $rejected = $false
    try { & $script -Check | Out-Null } catch { $rejected = $_.Exception.Message -like '*Generated files differ*' -or $_.Exception.Message -like '*Unexpected generated files*' }
    Assert $rejected 'Check mode must reject out-of-date outputs'

    [IO.File]::WriteAllText($path, $original)
    $path = Join-Path $temp 'palettes' 'tokyonight' 'moon' 'palette.json'
    $p = Get-Content -Raw $path | ConvertFrom-Json -AsHashtable
    $p.colors['git-add'] = '#123456'
    [IO.File]::WriteAllText($path, ($p | ConvertTo-Json -Depth 20))
    $rejected = $false
    try { & $script -Check | Out-Null } catch { $rejected = $_.Exception.Message -like '*CSS variable collision*' }
    Assert $rejected 'CSS variable collisions must be rejected'
} finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
Write-Output "Validated $($palettes.Count) palettes, their exports, README links, and $($seenSwatches.Count) swatches."
