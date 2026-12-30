<#
.SYNOPSIS
    Renders an Azure deployment what-if result as a self-contained HTML report
    plus a Markdown summary.

.DESCRIPTION
    Optional standalone utility; deploying the kit does not require it. It turns the
    JSON from an Azure CLI ARM what-if into a color-coded, self-contained HTML report
    and a compact Markdown summary:

        az deployment sub what-if --location <location> --parameters <file>.bicepparam `
            --no-pretty-print --output json > whatif.json

    A failed response, or one without a well-formed 'changes' array, is rejected
    instead of being reported as no changes. What-if is a prediction and does not show
    deployment-stack deletions on unmanage; see tools/README.md for limitations.

.PARAMETER WhatIfJsonPath
    Path to the JSON produced by 'az deployment sub what-if ... --no-pretty-print'.

.PARAMETER HtmlOutputPath
    Where to write the HTML report. Defaults to whatif-report.html next to the JSON.

.PARAMETER MarkdownOutputPath
    Optional. Where to write the Markdown summary (e.g. the pipeline step summary file).

.PARAMETER Title
    Heading shown at the top of the report (e.g. "AVD baseline - dev").

.EXAMPLE
    ./tools/ConvertTo-WhatIfReport.ps1 -WhatIfJsonPath whatif.json `
        -HtmlOutputPath whatif-report.html -MarkdownOutputPath whatif-summary.md -Title 'AVD - dev'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$WhatIfJsonPath,

    [string]$HtmlOutputPath,

    [string]$MarkdownOutputPath,

    # Literal values that MUST NOT appear in the rendered report (for example a
    # generated local administrator password). Matched case-sensitively against
    # serialized delta values in addition to the name-based redaction below.
    [string[]]$SensitiveValue = @(),

    [string]$Title = 'Azure deployment what-if'
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path $WhatIfJsonPath)) {
    throw "What-if JSON not found: $WhatIfJsonPath"
}

if (-not $HtmlOutputPath) {
    $HtmlOutputPath = Join-Path (Split-Path -Parent (Resolve-Path $WhatIfJsonPath)) 'whatif-report.html'
}

$raw = Get-Content -Raw -Path $WhatIfJsonPath
if ([string]::IsNullOrWhiteSpace($raw)) {
    throw "What-if JSON is empty: $WhatIfJsonPath"
}
# Checked on the text because ConvertFrom-Json unwraps a one-element top-level array.
if (-not $raw.TrimStart().StartsWith('{')) {
    throw "What-if JSON is not an object: $WhatIfJsonPath"
}

$result = $raw | ConvertFrom-Json

function Get-OptionalProperty {
    # What-if JSON omits absent members (leaf deltas carry no `children`, for example), and
    # reading a missing property throws when the caller has enabled StrictMode.
    param($InputObject, [string]$Name)
    if ($null -eq $InputObject) { return $null }
    $property = $InputObject.PSObject.Properties[$Name]
    if ($null -eq $property) { return $null }
    return $property.Value
}

$status = Get-OptionalProperty -InputObject $result -Name 'status'
if ((Get-OptionalProperty -InputObject $result -Name 'error') -or ($status -and $status -ne 'Succeeded')) {
    throw "What-if did not succeed; inspect 'status' and 'error' in: $WhatIfJsonPath"
}

$changesProperty = if ($null -ne $result) { $result.PSObject.Properties['changes'] }
if ($null -eq $changesProperty -or $changesProperty.Value -isnot [array]) {
    throw "What-if JSON has a missing, null or non-array 'changes' collection: $WhatIfJsonPath"
}
$changes = @($changesProperty.Value)
foreach ($change in $changes) {
    foreach ($name in 'changeType', 'resourceId') {
        # Read .Value directly: returning it from a function would unwrap a one-element array.
        $property = if ($null -ne $change) { $change.PSObject.Properties[$name] }
        if ($null -eq $property -or $property.Value -isnot [string] -or [string]::IsNullOrWhiteSpace($property.Value)) {
            throw "What-if JSON has a malformed 'changes' entry without a '$name' string: $WhatIfJsonPath"
        }
    }
}

# Colour + ordering per change type. Lower order = shown first.
$style = @{
    Create      = @{ Color = '#1a7f37'; Bg = '#dafbe1'; Order = 1; Icon = '+' }
    Modify      = @{ Color = '#9a6700'; Bg = '#fff8c5'; Order = 2; Icon = '~' }
    Deploy      = @{ Color = '#0969da'; Bg = '#ddf4ff'; Order = 3; Icon = '*' }
    Delete      = @{ Color = '#cf222e'; Bg = '#ffebe9'; Order = 4; Icon = '-' }
    Unsupported = @{ Color = '#8250df'; Bg = '#fbefff'; Order = 5; Icon = '?' }
    Ignore      = @{ Color = '#57606a'; Bg = '#f6f8fa'; Order = 6; Icon = 'o' }
    NoChange    = @{ Color = '#57606a'; Bg = '#f6f8fa'; Order = 7; Icon = '=' }
}

function Get-Style {
    param([string]$ChangeType)
    if ($style.ContainsKey($ChangeType)) { return $style[$ChangeType] }
    return @{ Color = '#24292f'; Bg = '#f6f8fa'; Order = 9; Icon = '.' }
}

# ---- Counts by change type -------------------------------------------------
$counts = [ordered]@{}
foreach ($key in ($style.Keys | Sort-Object { $style[$_].Order })) { $counts[$key] = 0 }
foreach ($c in $changes) {
    $ct = "$($c.changeType)"
    if (-not $counts.Contains($ct)) { $counts[$ct] = 0 }
    $counts[$ct]++
}

function Get-ShortName {
    param([string]$ResourceId)
    if ([string]::IsNullOrWhiteSpace($ResourceId)) { return '(unknown)' }
    return ($ResourceId -split '/')[-1]
}

function Get-ResourceType {
    param([string]$ResourceId)
    $m = [regex]::Match($ResourceId, 'providers/([^/]+/[^/]+)')
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}

# ---- Secret-safe delta rendering -------------------------------------------
# Reports may be shared, so redaction is not opt-in. What-if deltas can carry
# nested `protectedSettings`, `administratorLoginPassword`, SAS tokens and values
# derived from @secure() inputs.
$script:SecretNamePattern = '(?i)(password|secret|key|token|credential|connectionstring|sas|certificate|pfx|privatekey|protectedsettings|clientsecret|accountkey|sharedaccess|authorization|apikey)'
# Promote the bound parameter to script scope so the nested redaction helpers read one explicit
# source rather than relying on dynamic scope resolution.
$script:SensitiveLiteral = @($SensitiveValue | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

function Test-SecretBearingPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    return ($Path -match $script:SecretNamePattern)
}

function ConvertTo-RedactedNode {
    <#
    Recursively replaces any property whose NAME looks secret-bearing, so a
    secret nested far below a benign-looking path (properties.osProfile
    .windowsConfiguration... / extension protectedSettings) is still removed.
    #>
    param($Node, [int]$Depth = 0)

    if ($null -eq $Node) { return $null }
    if ($Depth -gt 16) { return '[REDACTED: max depth]' }

    if ($Node -is [string] -or $Node -is [bool] -or $Node -is [int] -or $Node -is [long] -or $Node -is [double]) {
        return $Node
    }
    if ($Node -is [System.Collections.IEnumerable] -and $Node -isnot [string]) {
        return @(foreach ($item in $Node) { ConvertTo-RedactedNode -Node $item -Depth ($Depth + 1) })
    }
    if ($Node -is [psobject] -or $Node -is [System.Collections.IDictionary]) {
        $names = if ($Node -is [System.Collections.IDictionary]) { @($Node.Keys) } else { @($Node.PSObject.Properties.Name) }
        $out = [ordered]@{}
        foreach ($name in $names) {
            $value = if ($Node -is [System.Collections.IDictionary]) { $Node[$name] } else { $Node.PSObject.Properties[$name].Value }
            if (Test-SecretBearingPath -Path ([string]$name)) { $out[[string]$name] = '[REDACTED]' }
            else { $out[[string]$name] = ConvertTo-RedactedNode -Node $value -Depth ($Depth + 1) }
        }
        return [pscustomobject]$out
    }
    return $Node
}

function ConvertTo-SafeDeltaValue {
    param([string]$Path, $Value)

    if ($null -eq $Value) { return '' }

    # 1. The delta path itself names a secret-bearing property.
    if (Test-SecretBearingPath -Path $Path) { return '[REDACTED]' }

    # 2. Any nested secret-bearing property name inside the value.
    $serialized = ConvertTo-RedactedNode -Node $Value | ConvertTo-Json -Compress -Depth 6

    # 3. Known literal values must never survive, wherever they appear.
    foreach ($sensitive in $script:SensitiveLiteral) {
        # Also match the JSON-escaped form, so quotes or backslashes cannot hide a literal.
        $escaped = ConvertTo-Json -InputObject $sensitive -Compress
        $escaped = $escaped.Substring(1, $escaped.Length - 2)
        $serialized = $serialized.Replace($escaped, '[REDACTED]').Replace($sensitive, '[REDACTED]')
    }
    return $serialized
}

function Format-Delta {
    param($Delta, [int]$Depth = 0)
    $lines = @()
    foreach ($d in @($Delta)) {
        $path = "$(Get-OptionalProperty -InputObject $d -Name 'path')"
        $ct = "$(Get-OptionalProperty -InputObject $d -Name 'propertyChangeType')"
        $before = ConvertTo-SafeDeltaValue -Path $path -Value (Get-OptionalProperty -InputObject $d -Name 'before')
        $after = ConvertTo-SafeDeltaValue -Path $path -Value (Get-OptionalProperty -InputObject $d -Name 'after')
        $lines += [pscustomobject]@{ Path = $path; Type = $ct; Before = $before; After = $after }
        $children = Get-OptionalProperty -InputObject $d -Name 'children'
        if ($children) {
            $lines += Format-Delta -Delta $children -Depth ($Depth + 1)
        }
    }
    return $lines
}

# ---- HTML ------------------------------------------------------------------
function ConvertTo-HtmlEncoded {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    return [System.Net.WebUtility]::HtmlEncode($Text)
}

$generated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
$totalRelevant = ($counts.GetEnumerator() | Where-Object { $_.Key -notin @('NoChange', 'Ignore') } | Measure-Object -Property Value -Sum).Sum

# Shared by HTML and Markdown so both reports say the same thing.
$relevant = @($changes | Where-Object { "$($_.changeType)" -notin @('NoChange', 'Ignore') } |
    Sort-Object @{ Expression = { (Get-Style "$($_.changeType)").Order } }, @{ Expression = { "$($_.resourceId)" } })
$ignored = $counts['Ignore']
$warning = "$ignored resource(s) are marked Ignore: they are not in the template or ARM did not evaluate them. Check the what-if JSON."
$emptyText = if ($ignored) { 'No actionable changes listed.' } else { 'No changes reported.' }

$sb = [System.Text.StringBuilder]::new()
[void]$sb.AppendLine('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">')
[void]$sb.AppendLine("<title>$([System.Net.WebUtility]::HtmlEncode($Title)) - what-if</title>")
[void]$sb.AppendLine(@'
<style>
  body { font-family: -apple-system, Segoe UI, Helvetica, Arial, sans-serif; margin: 24px; color: #1f2328; background: #fff; }
  h1 { font-size: 22px; margin: 0 0 4px; }
  .meta { color: #57606a; font-size: 13px; margin-bottom: 18px; }
  .badges { display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 20px; }
  .badge { border-radius: 6px; padding: 6px 12px; font-size: 13px; font-weight: 600; border: 1px solid rgba(0,0,0,.08); }
  table { border-collapse: collapse; width: 100%; font-size: 13px; }
  th, td { text-align: left; padding: 8px 10px; border-bottom: 1px solid #d0d7de; vertical-align: top; }
  th { background: #f6f8fa; position: sticky; top: 0; }
  .tag { display: inline-block; border-radius: 6px; padding: 2px 8px; font-weight: 600; font-size: 12px; }
  .res { font-family: ui-monospace, SFMono-Regular, Consolas, monospace; }
  .rtype { color: #57606a; font-size: 12px; }
  details { margin-top: 6px; }
  details summary { cursor: pointer; color: #0969da; font-size: 12px; }
  .delta { margin: 8px 0 0; border-collapse: collapse; width: 100%; }
  .delta th, .delta td { font-size: 12px; padding: 4px 8px; }
  .before { color: #cf222e; } .after { color: #1a7f37; }
  .empty { color: #57606a; font-style: italic; }
  .warning { color: #9a6700; background: #fff8c5; border-radius: 6px; padding: 8px 12px; }
  code { background: #f6f8fa; padding: 1px 4px; border-radius: 4px; }
</style>
'@)
[void]$sb.AppendLine('</head><body>')
[void]$sb.AppendLine("<h1>$([System.Net.WebUtility]::HtmlEncode($Title))</h1>")
[void]$sb.AppendLine("<div class='meta'>Azure deployment what-if &middot; generated $generated &middot; $totalRelevant resource change(s)</div>")

# Badges
[void]$sb.AppendLine("<div class='badges'>")
foreach ($kv in $counts.GetEnumerator()) {
    if ($kv.Value -eq 0) { continue }
    $s = Get-Style $kv.Key
    [void]$sb.AppendLine("<span class='badge' style='color:$($s.Color);background:$($s.Bg)'>$($s.Icon) $($kv.Key): $($kv.Value)</span>")
}
[void]$sb.AppendLine('</div>')

if ($ignored) {
    [void]$sb.AppendLine("<p class='warning'><strong>Preview may be incomplete.</strong> $warning</p>")
}

if ($relevant.Count -eq 0) {
    [void]$sb.AppendLine("<p class='empty'>$emptyText</p>")
}
else {
    [void]$sb.AppendLine('<table><thead><tr><th>Change</th><th>Resource</th><th>Details</th></tr></thead><tbody>')
    foreach ($c in $relevant) {
        $ct = "$($c.changeType)"
        $s = Get-Style $ct
        $name = ConvertTo-HtmlEncoded (Get-ShortName $c.resourceId)
        $rtype = ConvertTo-HtmlEncoded (Get-ResourceType $c.resourceId)
        [void]$sb.AppendLine('<tr>')
        [void]$sb.AppendLine("<td><span class='tag' style='color:$($s.Color);background:$($s.Bg)'>$($s.Icon) $ct</span></td>")
        [void]$sb.AppendLine("<td><span class='res'>$name</span><br><span class='rtype'>$rtype</span></td>")
        [void]$sb.Append('<td>')
        $children = Get-OptionalProperty -InputObject $c -Name 'delta'
        # The outer @() keeps zero (normal for Create) or one delta an array, so .Count works.
        $deltas = @(if ($children) { Format-Delta -Delta $children })
        if ($deltas.Count -gt 0) {
            [void]$sb.Append("<details><summary>$($deltas.Count) property change(s)</summary><table class='delta'><thead><tr><th>Path</th><th>Before</th><th>After</th></tr></thead><tbody>")
            foreach ($d in $deltas) {
                $p = ConvertTo-HtmlEncoded $d.Path
                $b = ConvertTo-HtmlEncoded $d.Before
                $a = ConvertTo-HtmlEncoded $d.After
                [void]$sb.Append("<tr><td class='res'>$p</td><td class='before'>$b</td><td class='after'>$a</td></tr>")
            }
            [void]$sb.Append('</tbody></table></details>')
        }
        else {
            [void]$sb.Append("<span class='empty'>-</span>")
        }
        [void]$sb.AppendLine('</td></tr>')
    }
    [void]$sb.AppendLine('</tbody></table>')
}
[void]$sb.AppendLine('</body></html>')

Set-Content -Path $HtmlOutputPath -Value $sb.ToString() -Encoding UTF8
Write-Host "HTML report written to $HtmlOutputPath"

# ---- Markdown summary ------------------------------------------------------
$md = [System.Text.StringBuilder]::new()
[void]$md.AppendLine("## $Title - what-if")
[void]$md.AppendLine('')
[void]$md.AppendLine("_$totalRelevant resource change(s)_")
[void]$md.AppendLine('')
if ($ignored) {
    [void]$md.AppendLine("> **Preview may be incomplete.** $warning")
    [void]$md.AppendLine('')
}
[void]$md.AppendLine('| Change | Count |')
[void]$md.AppendLine('| --- | ---: |')
foreach ($kv in $counts.GetEnumerator()) {
    if ($kv.Value -eq 0) { continue }
    [void]$md.AppendLine("| $($kv.Key) | $($kv.Value) |")
}
[void]$md.AppendLine('')

if ($relevant.Count -gt 0) {
    [void]$md.AppendLine('| Change | Resource | Type |')
    [void]$md.AppendLine('| --- | --- | --- |')
    foreach ($c in $relevant) {
        $name = (Get-ShortName $c.resourceId)
        $rtype = (Get-ResourceType $c.resourceId)
        [void]$md.AppendLine("| $($c.changeType) | ``$name`` | $rtype |")
    }
}
else {
    [void]$md.AppendLine("_${emptyText}_")
}
[void]$md.AppendLine('')
[void]$md.AppendLine("> Full detail (per-property diff) is in the HTML report ``$(Split-Path -Leaf $HtmlOutputPath)``.")

if ($MarkdownOutputPath) {
    Add-Content -Path $MarkdownOutputPath -Value $md.ToString() -Encoding UTF8
    Write-Host "Markdown summary appended to $MarkdownOutputPath"
}
else {
    Write-Output $md.ToString()
}
