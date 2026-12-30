#Requires -Version 7.0
<#
.SYNOPSIS
Compares two local Get-ImageCandidateReport JSON files without Azure access.
.DESCRIPTION
Writes a self-contained HTML report and optionally versioned comparison JSON. Evidence
is operator-supplied and does not establish authenticity, patch compliance or approval.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string] $BaselineReportPath,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string] $CandidateReportPath,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string] $HtmlOutputPath,
    [ValidateNotNullOrEmpty()][string] $JsonOutputPath
)

$ErrorActionPreference = 'Stop'
$states = 'Added', 'Removed', 'Updated', 'Downgraded', 'Changed', 'Unchanged', 'Unknown'
$componentLabels = [ordered]@{ fsLogix = 'FSLogix'; microsoft365Apps = 'Microsoft 365 Apps'; microsoftEdge = 'Microsoft Edge'; googleChrome = 'Google Chrome'; powerShell7 = 'PowerShell 7' }
$osLabels = [ordered]@{ productName = 'Product name'; edition = 'Edition'; displayVersion = 'Release'; buildNumber = 'Build'; ubr = 'Update build revision'; architecture = 'Architecture' }
$sectionLabels = [ordered]@{ operatingSystem = 'Operating system'; components = 'Important components'; installedSoftware = 'Machine-wide software'; provisionedPackages = 'Provisioned AppX / MSIX'; hotfixes = 'Observed Windows hotfixes' }
$detailLabels = @{ displayName = 'Name'; displayVersion = 'Version'; publisher = 'Publisher'; registryView = 'View'; registryEntryId = 'Registry key'
    name = 'Name'; version = 'Version'; architecture = 'Architecture'; packageName = 'Package identity'; hotfixId = 'Hotfix ID'; description = 'Description'; productIds = 'Product IDs' }
$methodLabels = @{ fieldName = 'OS field'; componentName = 'Component'; registryViewAndEntryId = 'Registry view + key'
    publisherDisplayNameRegistryView = 'Publisher + name + view'; packageNameArchitectureResourceAndPublisher = 'Package identity'; hotfixId = 'Hotfix ID'; none = 'No match' }
$statusLabels = @{ collected = 'Collected'; failed = 'Source failed'; notSupplied = 'Inventory not supplied'; notInstalled = 'Not installed'; metadataUnavailable = 'Metadata unavailable' }
$baselineSources = 'operatingSystem', 'installedSoftware64', 'installedSoftware32', 'provisionedPackages', 'hotfixes'
$resourceGroupPattern = '(?i)\A/subscriptions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/resourceGroups/[^/\s?#]+/providers'
$versionIdPattern = "$resourceGroupPattern/Microsoft\.Compute/galleries/[A-Za-z0-9_.-]+/images/(?<definition>[A-Za-z0-9_.-]+)/versions/[0-9]+\.[0-9]+\.[0-9]+\z"
$templateIdPattern = "$resourceGroupPattern/Microsoft\.VirtualMachineImages/imageTemplates/[A-Za-z0-9_.-]{1,64}\z"

function Resolve-LocalPath([string] $Path, [string] $Label) {
    $provider = $null
    $drive = $null
    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref]$provider, [ref]$drive)
    if ($provider.Name -ne 'FileSystem' -or $resolved.StartsWith('\\') -or $resolved.StartsWith('//')) {
        throw "$Label must be a local filesystem path."
    }
    [IO.Path]::GetFullPath($resolved)
}

function Resolve-NewOutput([string] $Path, [string] $Label) {
    $resolved = Resolve-LocalPath $Path $Label
    if ((Test-Path -LiteralPath $resolved) -or (-not [IO.Directory]::Exists([IO.Path]::GetDirectoryName($resolved)))) {
        throw "$Label must name a new file in an existing directory; files are not overwritten."
    }
    $resolved
}

function Convert-ReportElement([System.Text.Json.JsonElement] $Element) {
    switch ($Element.ValueKind) {
        'Object' {
            $object = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
            foreach ($property in $Element.EnumerateObject()) {
                if ($object.Contains($property.Name)) { throw 'Duplicate JSON property.' }
                $object.Add($property.Name, (Convert-ReportElement $property.Value))
            }
            return $object
        }
        'Array' { return ,@(foreach ($item in $Element.EnumerateArray()) { Convert-ReportElement $item }) }
        'String' { return $Element.GetString() }
        'Number' {
            [long] $integer = 0
            if ($Element.TryGetInt64([ref]$integer)) { return $integer }
            return $Element.GetDouble()
        }
        'True' { return $true }
        'False' { return $false }
        'Null' { return $null }
        default { throw 'Unsupported JSON value.' }
    }
}

function Get-Shape($Object, [string] $Label, [Collections.IDictionary] $Fields) {
    if ($Object -isnot [Collections.IDictionary]) { throw "$Label must be an object." }
    $result = [ordered]@{}
    foreach ($name in $Fields.Keys) {
        $type = $Fields[$name]
        $value = $Object[$name]
        $valid = if ($null -eq $value) {
            $type.EndsWith('?')
        } else {
            switch ($type.TrimEnd('?')) {
                'string' { $value -is [string] }
                'text' { $value -is [string] -and -not [string]::IsNullOrWhiteSpace($value) }
                'object' { $value -is [Collections.IDictionary] }
                'array' { $value -is [array] }
                'integer' { $value -is [long] -and $value -ge 0 }
                'bool' { $value -is [bool] }
                'time' {
                    $time = [DateTimeOffset]::MinValue
                    $value -is [string] -and $value -match '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T.+(?:Z|[+-][0-9]{2}:[0-9]{2})\z' -and
                        [DateTimeOffset]::TryParse($value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$time)
                }
            }
        }
        if (-not $Object.Contains($name) -or -not $valid) { throw "$Label has a missing or invalid '$name' ($type)." }
        $result[$name] = $value
    }
    $result
}

function Assert-TextList([AllowEmptyCollection()][array] $Values, [string] $Label) {
    foreach ($value in $Values) {
        if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) { throw "$Label must contain only nonempty strings." }
    }
}

function Read-ComparisonInventory($Inventory, [string] $Label) {
    $data = Get-Shape $Inventory $Label ([ordered]@{
        schemaVersion = 'integer'; collectedAtUtc = 'time'; evidenceStatus = 'text'; operatingSystem = 'object?'
        components = 'object'; installedSoftware = 'array'; provisionedPackages = 'array'; hotfixes = 'array'
        collectionStatus = 'object'; metadataUnavailableSources = 'array'; limitations = 'array'; summaryCounts = 'object'
        inventoryFileSha256 = 'text'; inventoryToArtifactCorrelation = 'text'
    })
    if ($data.schemaVersion -ne 1) { throw "$Label has an unsupported inventory schemaVersion (expected 1)." }
    if ($data.collectedAtUtc -notmatch '(Z|\+00:00)\z' -or $data.inventoryFileSha256 -notmatch '\A[0-9A-Fa-f]{64}\z' -or
        -not 'operatorSuppliedUnverified'.Equals($data.inventoryToArtifactCorrelation)) {
        throw "$Label has an invalid UTC timestamp, inventory hash or correlation status."
    }
    Assert-TextList $data.limitations "$Label limitations"
    Assert-TextList $data.metadataUnavailableSources "$Label metadataUnavailableSources"
    $status = [ordered]@{}
    $missing = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($source in @($baselineSources) + @($componentLabels.Keys)) {
        $allowed = if ($source -in $baselineSources) { 'collected', 'failed' } else { 'collected', 'failed', 'notInstalled', 'metadataUnavailable' }
        $value = $data.collectionStatus[$source]
        if ($value -isnot [string] -or [Array]::IndexOf([string[]]$allowed, $value) -lt 0) {
            throw "$Label has an invalid collection status for '$source'."
        }
        $status[$source] = $value
    }
    $data.collectionStatus = $status
    if (($null -eq $data.operatingSystem) -ne ($status.operatingSystem -eq 'failed')) { throw "$Label has inconsistent OS evidence." }
    if ($null -ne $data.operatingSystem) {
        $data.operatingSystem = Get-Shape $data.operatingSystem "$Label operatingSystem" ([ordered]@{
            productName = 'text?'; edition = 'text?'; displayVersion = 'text?'; buildNumber = 'text'; ubr = 'integer?'; architecture = 'text?'
        })
        if ($data.operatingSystem.buildNumber -notmatch '\A[0-9]+\z') { throw "$Label has an invalid Windows build number." }
        if ($data.operatingSystem.Values -contains $null) { [void]$missing.Add('operatingSystem') }
    }
    $components = [ordered]@{}
    foreach ($name in $componentLabels.Keys) {
        $present = $status[$name] -in 'collected', 'metadataUnavailable'
        $component = $data.components[$name]
        if (-not $data.components.Contains($name) -or $present -ne ($null -ne $component)) { throw "$Label has inconsistent '$name' evidence." }
        if ($present) {
            $fields = [ordered]@{ version = 'text?' }
            if ($name -eq 'microsoft365Apps') { $fields.architecture = 'text?'; $fields.productIds = 'array' }
            $component = Get-Shape $component "$Label $name" $fields
            $partial = $null -eq $component.version
            if ($name -eq 'microsoft365Apps') {
                Assert-TextList $component.productIds "$Label Office productIds"
                $partial = $partial -or $null -eq $component.architecture -or $component.productIds.Count -eq 0
            }
            if ($partial -ne ($status[$name] -eq 'metadataUnavailable')) { throw "$Label has inconsistent '$name' metadata status." }
            if ($partial) { [void]$missing.Add($name) }
        }
        $components[$name] = $component
    }
    $data.components = $components

    $rowFields = [ordered]@{
        installedSoftware = [ordered]@{ displayName = 'text'; displayVersion = 'text?'; publisher = 'text?'; registryView = 'text'; registryEntryId = 'text' }
        provisionedPackages = [ordered]@{ name = 'text?'; version = 'text?'; architecture = 'text?'; packageName = 'text?' }
        hotfixes = [ordered]@{ hotfixId = 'text?'; description = 'text?' }
    }
    $counts = Get-Shape $data.summaryCounts "$Label summaryCounts" ([ordered]@{
        installedSoftware = 'integer?'; provisionedPackages = 'integer?'; hotfixes = 'integer?'
    })
    foreach ($section in $rowFields.Keys) {
        $data[$section] = @(foreach ($entry in $data[$section]) {
            $row = Get-Shape $entry "$Label $section entry" $rowFields[$section]
            $source = $section
            if ($section -eq 'installedSoftware') {
                $source = if ('Registry64'.Equals($row.registryView)) { 'installedSoftware64' }
                    elseif ('Registry32'.Equals($row.registryView)) { 'installedSoftware32' }
                    else { throw "$Label has an unknown registry view." }
            }
            if ($status[$source] -ne 'collected') { throw "$Label has entries for failed source '$source'." }
            if ($row.Values -contains $null) { [void]$missing.Add($source) }
            $row
        })
        $covered = if ($section -eq 'installedSoftware') { $status.installedSoftware64 -eq 'collected' -and $status.installedSoftware32 -eq 'collected' }
            else { $status[$section] -eq 'collected' }
        $expectedCount = if ($covered) { $data[$section].Count } else { $null }
        if ($expectedCount -ne $counts[$section]) { throw "$Label has an inconsistent count for '$section'." }
    }
    $data.summaryCounts = $counts
    $expectedStatus = if ('collected' -notin $status.Values -and 'metadataUnavailable' -notin $status.Values) { 'unavailable' }
        elseif ('failed' -in $status.Values -or $missing.Count) { 'incomplete' }
        else { 'collected' }
    if (-not $expectedStatus.Equals($data.evidenceStatus) -or -not $missing.SetEquals([string[]]$data.metadataUnavailableSources)) {
        throw "$Label has an inconsistent evidence status or missing metadata list."
    }
    $data
}

function Read-ComparisonInput([string] $Path, [string] $Label) {
    try {
        $bytes = [IO.File]::ReadAllBytes($Path)
        $text = [Text.UTF8Encoding]::new($false, $true).GetString($bytes).TrimStart([char]0xFEFF)
        $document = [System.Text.Json.JsonDocument]::Parse($text, [System.Text.Json.JsonDocumentOptions]::new())
        try { $inputReport = Convert-ReportElement $document.RootElement } finally { $document.Dispose() }
    } catch {
        throw "$Label is not a readable, strict UTF-8 candidate report JSON file."
    }
    $evidence = Get-Shape $inputReport $Label ([ordered]@{
        collectionStartedAtUtc = 'time'; collectionEndedAtUtc = 'time'; template = 'object'; lastRunStatus = 'object'
        templateSource = 'object'; runOutput = 'object'; suppliedCandidateId = 'string?'; suppliedCandidateMatchesRunOutput = 'bool?'
        buildToArtifactCorrelation = 'text'; galleryVersion = 'object'; evidenceLimitations = 'array'
    })
    $evidence.template = Get-Shape $evidence.template "$Label template" ([ordered]@{
        id = 'text'; name = 'text?'; provisioningState = 'text?'; provisioningErrorCode = 'text?'; provisioningMessageAvailable = 'bool?'
    })
    $evidence.runOutput = Get-Shape $evidence.runOutput "$Label runOutput" ([ordered]@{
        requestedId = 'text'; observedId = 'text?'; provisioningState = 'text?'; artifactId = 'text?'; createdAt = 'text?'; lastModifiedAt = 'text?'
    })
    $evidence.galleryVersion = Get-Shape $evidence.galleryVersion "$Label galleryVersion" ([ordered]@{
        id = 'text?'; version = 'text?'; provisioningState = 'text?'; publishedDate = 'text?'; excludeFromLatest = 'bool?'
        targetRegions = 'array'; aggregatedReplicationState = 'text?'; regions = 'array'; provenanceTags = 'object'
    })
    if (-not 'unverified'.Equals($evidence.buildToArtifactCorrelation)) { throw "$Label has an unsupported build-to-artifact correlation status." }
    if ($evidence.template.id -notmatch $templateIdPattern -or
        $evidence.runOutput.requestedId -notmatch ('\A' + [regex]::Escape($evidence.template.id) + '/runOutputs/[A-Za-z0-9_.-]{1,54}-runOutput\z') -or
        ($evidence.runOutput.observedId -and $evidence.runOutput.observedId -ine $evidence.runOutput.requestedId)) {
        throw "$Label contains invalid or inconsistent template and run-output resource IDs."
    }
    foreach ($id in $evidence.galleryVersion.id, $evidence.runOutput.artifactId, $evidence.suppliedCandidateId) {
        if (-not [string]::IsNullOrEmpty($id) -and $id -notmatch $versionIdPattern) { throw "$Label contains an invalid exact gallery version resource ID." }
    }
    if ($evidence.galleryVersion.id -and $evidence.galleryVersion.id -ine $evidence.runOutput.artifactId) {
        throw "$Label has conflicting gallery and run-output artifact IDs."
    }
    Assert-TextList $evidence.evidenceLimitations "$Label evidenceLimitations"
    $id = $evidence.galleryVersion.id ?? $evidence.runOutput.artifactId
    $evidence.imageVersionResourceId = $id
    $evidence.imageDefinition = if ($id -match $versionIdPattern) { $Matches.definition }
        elseif ($evidence.runOutput.requestedId -match '/runOutputs/([A-Za-z0-9_.-]+)-runOutput\z') { $Matches[1] }
        else { $null }
    $stream = [IO.MemoryStream]::new($bytes)
    try { $evidence.reportFileSha256 = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash } finally { $stream.Dispose() }
    $inventory = if ($inputReport.Contains('softwareInventory')) { Read-ComparisonInventory $inputReport.softwareInventory "$Label softwareInventory" }
    $evidence.softwareInventory = if ($null -ne $inventory) {
        $header = [ordered]@{}
        foreach ($name in 'schemaVersion', 'collectedAtUtc', 'evidenceStatus', 'collectionStatus', 'metadataUnavailableSources', 'limitations',
            'summaryCounts', 'inventoryFileSha256', 'inventoryToArtifactCorrelation') { $header[$name] = $inventory[$name] }
        $header
    } else { $null }
    @{ evidence = $evidence; inventory = $inventory }
}

function New-ComparisonRow($Scope, $Identity, $State, $Method, $Reason, $Before, $After, $BeforeStatus, $AfterStatus) {
    [ordered]@{
        scope = $Scope; identity = $Identity; changeState = $State; matchingMethod = $Method; reason = $Reason
        baselineCollectionStatus = $BeforeStatus; candidateCollectionStatus = $AfterStatus
        baseline = $Before; candidate = $After
    }
}

function Compare-VersionText($Before, $After) {
    if ($null -eq $Before -or $null -eq $After) { return 'Unknown' }
    if ([string]::Equals($Before, $After, [StringComparison]::Ordinal)) { return 'Unchanged' }
    $numeric = '\A[0-9]+(?:\.[0-9]+){0,3}\z'
    if ($Before -match $numeric -and $After -match $numeric) {
        $left = $Before.Split('.')
        $right = $After.Split('.')
        if ($left.Count -eq $right.Count) {
            for ($i = 0; $i -lt $left.Count; $i++) {
                $a = [Numerics.BigInteger]::Parse($left[$i], [Globalization.CultureInfo]::InvariantCulture)
                $b = [Numerics.BigInteger]::Parse($right[$i], [Globalization.CultureInfo]::InvariantCulture)
                $order = $a.CompareTo($b)
                if ($order -lt 0) { return 'Updated' }
                if ($order -gt 0) { return 'Downgraded' }
            }
        }
    }
    'Changed'
}

function Compare-MatchedRows($Scope, $Identity, $Left, $Right, $Method, $VersionField) {
    $state = if ($VersionField) { Compare-VersionText $Left[$VersionField] $Right[$VersionField] } else { 'Unchanged' }
    if ($state -eq 'Unchanged' -and $VersionField) {
        foreach ($key in $Left.Keys) {
            if (-not [object]::Equals($Left[$key], $Right[$key])) { $state = 'Changed'; break }
        }
    }
    $reason = if ($state -eq 'Unknown') { 'Version metadata unavailable.' } else { $null }
    New-ComparisonRow $Scope $Identity $state $Method $reason @($Left) @($Right) collected collected
}

function New-IdentityIndex($Rows, [scriptblock] $Key) {
    $groups = [Collections.Generic.Dictionary[string,Collections.Generic.List[object]]]::new([StringComparer]::Ordinal)
    $unkeyed = [Collections.Generic.List[object]]::new()
    foreach ($row in $Rows) {
        $id = & $Key $row
        if (-not $id) { $unkeyed.Add($row); continue }
        if (-not $groups.ContainsKey($id)) { $groups[$id] = [Collections.Generic.List[object]]::new() }
        $groups[$id].Add($row)
    }
    @{ groups = $groups; unkeyed = $unkeyed }
}

function Get-OrderedKeys($Left, $Right) {
    $keys = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($key in $Left.Keys) { [void]$keys.Add($key) }
    foreach ($key in $Right.Keys) { [void]$keys.Add($key) }
    [string[]] $ordered = @($keys)
    [Array]::Sort($ordered, [StringComparer]::Ordinal)
    $ordered
}

function Get-NormalizedText($Value) {
    if ($null -ne $Value) { ($Value.Trim() -replace '\s+', ' ').ToUpperInvariant() }
}

function Test-ConflictingSoftwareIdentity($Row, $Names, $Blocked, [scriptblock] $Secondary) {
    $name = Get-NormalizedText $Row.displayName
    $peers = $Names[$name]
    $identity = & $Secondary $Row
    if ($identity -and $Blocked.ContainsKey($identity)) { return $true }
    foreach ($peer in $peers) {
        if ($null -eq $Row.publisher -or $null -eq $peer.publisher) { return $true }
    }
    $false
}

function Compare-ObservedRows {
    param($Scope, [array] $Left, [array] $Right, $LeftStatus, $RightStatus,
        [scriptblock] $Key, [scriptblock] $Label, $Method, $VersionField, [scriptblock] $Secondary)

    if ($LeftStatus -ne 'collected' -or $RightStatus -ne 'collected') {
        if (-not $Left.Count -and -not $Right.Count) {
            New-ComparisonRow $Scope $Scope Unknown none 'A required collection source is unavailable.' @() @() $LeftStatus $RightStatus
        }
        foreach ($row in $Left) { New-ComparisonRow $Scope (& $Label $row) Unknown none 'Candidate source unavailable.' @($row) @() $LeftStatus $RightStatus }
        foreach ($row in $Right) { New-ComparisonRow $Scope (& $Label $row) Unknown none 'Baseline source unavailable.' @() @($row) $LeftStatus $RightStatus }
        return
    }
    $a = New-IdentityIndex $Left $Key
    $b = New-IdentityIndex $Right $Key
    $remainingLeft = [Collections.Generic.List[object]]::new()
    $remainingRight = [Collections.Generic.List[object]]::new()
    $blockedLeft = [Collections.Generic.List[object]]::new()
    $blockedRight = [Collections.Generic.List[object]]::new()
    foreach ($id in (Get-OrderedKeys $a.groups $b.groups)) {
        $l = $a.groups[$id]
        $r = $b.groups[$id]
        $labelText = & $Label (($l ?? $r)[0])
        if ($l.Count -gt 1 -or $r.Count -gt 1) {
            if ($l) { $blockedLeft.AddRange($l) }
            if ($r) { $blockedRight.AddRange($r) }
            New-ComparisonRow $Scope $labelText Unknown $Method 'Duplicate primary identity; entries were not paired.' @($l | Where-Object { $_ }) @($r | Where-Object { $_ }) collected collected
        } elseif ($l.Count -and $r.Count) {
            Compare-MatchedRows $Scope $labelText $l[0] $r[0] $Method $VersionField
        } elseif ($l.Count) { $remainingLeft.Add($l[0]) }
        else { $remainingRight.Add($r[0]) }
    }
    if ($Secondary) {
        $allLeft = (New-IdentityIndex $Left $Secondary).groups
        $allRight = (New-IdentityIndex $Right $Secondary).groups
        $blockedKeysLeft = (New-IdentityIndex $blockedLeft $Secondary).groups
        $blockedKeysRight = (New-IdentityIndex $blockedRight $Secondary).groups
        $nameKey = { param($row) Get-NormalizedText $row.displayName }
        $pendingNamesLeft = (New-IdentityIndex ($remainingLeft.ToArray() + $blockedLeft.ToArray()) $nameKey).groups
        $pendingNamesRight = (New-IdentityIndex ($remainingRight.ToArray() + $blockedRight.ToArray()) $nameKey).groups
        $la = New-IdentityIndex $remainingLeft $Secondary
        $ra = New-IdentityIndex $remainingRight $Secondary
        $remainingLeft = $la.unkeyed
        $remainingRight = $ra.unkeyed
        foreach ($id in (Get-OrderedKeys $la.groups $ra.groups)) {
            $l = $la.groups[$id]
            $r = $ra.groups[$id]
            if ($l.Count -and $r.Count) {
                $labelText = & $Label $l[0]
                if ($allLeft[$id].Count -eq 1 -and $allRight[$id].Count -eq 1 -and
                    -not (Test-ConflictingSoftwareIdentity $l[0] $pendingNamesRight $blockedKeysRight $Secondary) -and
                    -not (Test-ConflictingSoftwareIdentity $r[0] $pendingNamesLeft $blockedKeysLeft $Secondary)) {
                    Compare-MatchedRows $Scope $labelText $l[0] $r[0] publisherDisplayNameRegistryView $VersionField
                } else {
                    New-ComparisonRow $Scope $labelText Unknown publisherDisplayNameRegistryView 'Secondary identity is ambiguous (including side-by-side entries).' ($l.ToArray()) ($r.ToArray()) collected collected
                    $blockedLeft.AddRange($l)
                    $blockedRight.AddRange($r)
                }
            } elseif ($l.Count) { $remainingLeft.AddRange($l) }
            else { $remainingRight.AddRange($r) }
        }
        $pendingNamesLeft = (New-IdentityIndex ($remainingLeft.ToArray() + $blockedLeft.ToArray()) $nameKey).groups
        $pendingNamesRight = (New-IdentityIndex ($remainingRight.ToArray() + $blockedRight.ToArray()) $nameKey).groups
    }

    foreach ($row in $a.unkeyed) { New-ComparisonRow $Scope (& $Label $row) Unknown none 'Baseline identity unavailable.' @($row) @() collected collected }
    foreach ($row in $b.unkeyed) { New-ComparisonRow $Scope (& $Label $row) Unknown none 'Candidate identity unavailable.' @() @($row) collected collected }
    foreach ($row in $remainingLeft) {
        $unknown = $b.unkeyed.Count -gt 0 -or ($Secondary -and
            (Test-ConflictingSoftwareIdentity $row $pendingNamesRight $blockedKeysRight $Secondary))
        $state = if ($unknown) { 'Unknown' } else { 'Removed' }
        $why = if ($unknown) { 'An opposing entry lacks reliable identity.' } elseif (-not $VersionField) { 'No longer observed; not proof of uninstall or a missing patch.' }
        New-ComparisonRow $Scope (& $Label $row) $state $Method $why @($row) @() collected collected
    }
    foreach ($row in $remainingRight) {
        $unknown = $a.unkeyed.Count -gt 0 -or ($Secondary -and
            (Test-ConflictingSoftwareIdentity $row $pendingNamesLeft $blockedKeysLeft $Secondary))
        $state = if ($unknown) { 'Unknown' } else { 'Added' }
        $why = if ($unknown) { 'An opposing entry lacks reliable identity.' } else { $null }
        New-ComparisonRow $Scope (& $Label $row) $state $Method $why @() @($row) collected collected
    }
}

function Get-SourceStatus($Inventory, $Name) {
    if ($null -eq $Inventory) { 'notSupplied' } else { $Inventory.collectionStatus[$Name] }
}

function Compare-Inventory($Left, $Right) {
    $sections = [ordered]@{}
    $sections.operatingSystem = @(foreach ($field in $osLabels.Keys) {
        $a = $Left.operatingSystem.$field
        $b = $Right.operatingSystem.$field
        $state = if ($null -eq $a -or $null -eq $b) { 'Unknown' } elseif ([object]::Equals($a, $b)) { 'Unchanged' } else { 'Changed' }
        New-ComparisonRow Windows $osLabels[$field] $state fieldName $null $a $b (Get-SourceStatus $Left operatingSystem) (Get-SourceStatus $Right operatingSystem)
    })
    $sections.components = @(foreach ($name in $componentLabels.Keys) {
        $a = $Left.components.$name
        $b = $Right.components.$name
        $aStatus = Get-SourceStatus $Left $name
        $bStatus = Get-SourceStatus $Right $name
        $state = if ($aStatus -in 'failed', 'notSupplied' -or $bStatus -in 'failed', 'notSupplied') { 'Unknown' }
            elseif ($aStatus -eq 'notInstalled') { if ($bStatus -eq 'notInstalled') { 'Unchanged' } else { 'Added' } }
            elseif ($bStatus -eq 'notInstalled') { 'Removed' }
            else {
                $versionState = Compare-VersionText $a.version $b.version
                if ($versionState -eq 'Unchanged' -and ($aStatus -eq 'metadataUnavailable' -or $bStatus -eq 'metadataUnavailable')) { 'Unknown' }
                elseif ($versionState -eq 'Unchanged' -and $name -eq 'microsoft365Apps' -and
                    (-not [object]::Equals($a.architecture, $b.architecture) -or
                     (ConvertTo-Json -InputObject $a.productIds -Compress) -cne (ConvertTo-Json -InputObject $b.productIds -Compress))) { 'Changed' }
                else { $versionState }
            }
        New-ComparisonRow component $componentLabels[$name] $state componentName $null $a $b $aStatus $bStatus
    })
    $sections.installedSoftware = @(foreach ($scope in 'Registry64', 'Registry32') {
        $source = "installedSoftware$($scope.Substring(8))"
        Compare-ObservedRows -Scope $scope -Left @($Left.installedSoftware | Where-Object registryView -EQ $scope) `
            -Right @($Right.installedSoftware | Where-Object registryView -EQ $scope) -LeftStatus (Get-SourceStatus $Left $source) `
            -RightStatus (Get-SourceStatus $Right $source) -Key { param($row) $row.registryEntryId.ToUpperInvariant() } `
            -Label { param($row) $row.displayName } -Method registryViewAndEntryId -VersionField displayVersion -Secondary {
                param($row)
                $publisher = Get-NormalizedText $row.publisher
                if ($publisher) { "$($publisher.Length):$publisher$(Get-NormalizedText $row.displayName)" }
            }
    })
    $sections.provisionedPackages = @(Compare-ObservedRows -Scope 'Provisioned packages' -Left @($Left.provisionedPackages | Where-Object { $_ }) `
        -Right @($Right.provisionedPackages | Where-Object { $_ }) -LeftStatus (Get-SourceStatus $Left provisionedPackages) `
        -RightStatus (Get-SourceStatus $Right provisionedPackages) -Label { param($row) $row.name ?? $row.packageName ?? 'Unknown package' } `
        -Method packageNameArchitectureResourceAndPublisher -VersionField version -Key {
            param($row)
            if ($row.packageName -match '\A([^_]+)_[0-9]+(?:\.[0-9]+){3}_([A-Za-z0-9]+)_([^_]*)_([A-Za-z0-9]{13})\z') {
                "$($Matches[1])_$($Matches[2])_$($Matches[3])_$($Matches[4])".ToUpperInvariant()
            }
        })
    $sections.hotfixes = @(Compare-ObservedRows -Scope 'Hotfixes' -Left @($Left.hotfixes | Where-Object { $_ }) `
        -Right @($Right.hotfixes | Where-Object { $_ }) -LeftStatus (Get-SourceStatus $Left hotfixes) -RightStatus (Get-SourceStatus $Right hotfixes) `
        -Key { param($row) if ($row.hotfixId) { $row.hotfixId.ToUpperInvariant() } } `
        -Label { param($row) $row.hotfixId ?? 'Unknown hotfix ID' } -Method hotfixId)
    $sections
}

function Get-ComparisonWarnings($Baseline, $Candidate) {
    if ($null -eq $Baseline.inventory -or $null -eq $Candidate.inventory) { 'At least one report has no software inventory. Missing evidence is not an empty software list.' }
    if (-not $Baseline.evidence.galleryVersion.id -or -not $Candidate.evidence.galleryVersion.id) { 'At least one exact gallery version was not confirmed by a gallery read in the source report.' }
    if ($Baseline.evidence.imageDefinition -and $Candidate.evidence.imageDefinition -and
        $Baseline.evidence.imageDefinition -ine $Candidate.evidence.imageDefinition) { 'Different image definitions: this may be a cross-profile comparison.' }
    $profileDiffers = $false
    foreach ($field in 'workload', 'environment', 'imageDefinition', 'aibTemplateNamePrefix') {
        $a = $Baseline.evidence.galleryVersion.provenanceTags[$field]
        $b = $Candidate.evidence.galleryVersion.provenanceTags[$field]
        if ($a -and $b -and $a -ine $b) { $profileDiffers = $true; break }
    }
    foreach ($field in 'offer', 'sku') {
        $a = $Baseline.evidence.templateSource[$field]
        $b = $Candidate.evidence.templateSource[$field]
        if ($a -and $b -and $a -ine $b) { $profileDiffers = $true; break }
    }
    if ($profileDiffers) { 'Profile provenance or configured source labels differ. Confirm the intended baseline.' }
    $oldOs = $Baseline.inventory.operatingSystem
    $newOs = $Candidate.inventory.operatingSystem
    foreach ($field in 'productName', 'edition', 'displayVersion') {
        if ($oldOs.$field -and $newOs.$field -and $oldOs.$field -ine $newOs.$field) { 'Windows product, edition or release differs.'; break }
    }
    if ($oldOs.architecture -and $newOs.architecture -and $oldOs.architecture -ine $newOs.architecture) { 'Observed OS architectures differ.' }
}

function ConvertTo-HtmlText($Value) {
    if ($null -eq $Value) { return 'Unknown' }
    [Net.WebUtility]::HtmlEncode([string]$Value)
}

function Format-EvidenceDetails($Evidence) {
    $identity = ConvertTo-HtmlText $Evidence.imageVersionResourceId
    $template = ConvertTo-HtmlText $Evidence.template.id
    $run = ConvertTo-HtmlText $Evidence.lastRunStatus.runState
    $inventory = $Evidence.softwareInventory.evidenceStatus ?? 'not supplied'
    "<p class='artifact'>$identity</p><dl><dt>Definition</dt><dd>$(ConvertTo-HtmlText $Evidence.imageDefinition)</dd><dt>Template</dt><dd>$template</dd><dt>Last run</dt><dd>$run</dd><dt>Inventory</dt><dd>$(ConvertTo-HtmlText $inventory)</dd></dl>"
}

function Format-ObservedCell($Value, $Status) {
    if ($Value -is [array] -and -not $Value.Count -or $null -eq $Value) {
        if ($Status -eq 'notInstalled') { return 'Not installed' }
        if ($Value -is [array] -and $Status -eq 'collected') { return 'Not observed' }
        return 'Unknown'
    }
    if ($Value -isnot [array] -and $Value -isnot [Collections.IDictionary]) { return ConvertTo-HtmlText $Value }
    (@(foreach ($item in @($Value)) {
        '<dl class="cell">' + (@(foreach ($key in $item.Keys) {
            $text = if ($item[$key] -is [array]) {
                if ($item[$key].Count) { $item[$key] -join ', ' } else { 'Unknown' }
            } else { $item[$key] }
            "<dt>$(ConvertTo-HtmlText $detailLabels[$key])</dt><dd>$(ConvertTo-HtmlText $text)</dd>"
        }) -join '') + '</dl>'
    }) -join '')
}

function Format-ComparisonTable($Section, [array] $Rows) {
    $body = @(foreach ($row in $Rows) {
        $state = ConvertTo-HtmlText $row.changeState
        $label = ConvertTo-HtmlText $row.identity
        $hint = if ($row.reason) { "<p class='muted'>$(ConvertTo-HtmlText $row.reason)</p>" }
        "<tr data-state='$state'><th scope='row'>$label<small>$(ConvertTo-HtmlText $row.scope)</small></th><td><span class='badge'>$state</span>$hint</td><td>$(Format-ObservedCell $row.baseline $row.baselineCollectionStatus)<small>$(ConvertTo-HtmlText $statusLabels[$row.baselineCollectionStatus])</small></td><td>$(Format-ObservedCell $row.candidate $row.candidateCollectionStatus)<small>$(ConvertTo-HtmlText $statusLabels[$row.candidateCollectionStatus])</small></td><td>$(ConvertTo-HtmlText $methodLabels[$row.matchingMethod])</td></tr>"
    }) -join "`n"
    if (-not $Rows.Count) { $body = '<tr><td colspan="5">No entries observed on either side; both sources were collected.</td></tr>' }
    $title = ConvertTo-HtmlText $sectionLabels[$Section]
    "<div class='table-wrap' role='region' aria-label='$title' tabindex='0'><table><caption>$title</caption><thead><tr><th scope='col'>Item</th><th scope='col'>Change</th><th scope='col'>Baseline</th><th scope='col'>Candidate</th><th scope='col'>Match</th></tr></thead><tbody>$body</tbody></table></div>"
}

function Format-List($Items) {
    (@(foreach ($item in $Items) { "<li>$(ConvertTo-HtmlText $item)</li>" }) -join '')
}

function ConvertTo-ComparisonHtml($Result) {
    $template = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'scripts\image-comparison.template.html'))
    $summaryHeader = (@(foreach ($state in $states) { "<th scope='col'>$(ConvertTo-HtmlText $state)</th>" }) -join '')
    $summaryBody = (@(foreach ($section in $sectionLabels.Keys) {
        "<tr data-section='$(ConvertTo-HtmlText $section)'><th scope='row'>$(ConvertTo-HtmlText $sectionLabels[$section])</th>" +
        (@(foreach ($state in $states) { "<td data-count='$(ConvertTo-HtmlText $state)'>$(ConvertTo-HtmlText $Result.summaryCounts[$section][$state])</td>" }) -join '') + '</tr>'
    }) -join '')
    $content = @{
        Generated = ConvertTo-HtmlText $Result.generatedAtUtc
        Baseline = Format-EvidenceDetails $Result.baseline
        Candidate = Format-EvidenceDetails $Result.candidate
        Limitations = Format-List (@($Result.warnings) + @($Result.evidenceLimitations))
        Summary = "<tr><th scope='col'>Section</th>$summaryHeader</tr></thead><tbody>$summaryBody"
        Filters = (@(foreach ($state in $states) { "<option>$(ConvertTo-HtmlText $state)</option>" }) -join '')
    }
    foreach ($section in $sectionLabels.Keys) { $content[$section] = Format-ComparisonTable $section $Result.sections[$section] }
    foreach ($side in 'baseline', 'candidate') {
        $evidence = $Result[$side]
        $provenance = $evidence.galleryVersion.provenanceTags
        $details = [ordered]@{}
        foreach ($key in $evidence.Keys) { if ($key -ne 'evidenceLimitations') { $details[$key] = $evidence[$key] } }
        $content["${side}Evidence"] = '<ul>' + (Format-List (@($evidence.evidenceLimitations) + @($evidence.softwareInventory.limitations | Where-Object { $_ }))) + '</ul>' +
            "<pre>$(ConvertTo-HtmlText (ConvertTo-Json -InputObject $details -Depth 24))</pre>"
        $content["${side}Provenance"] = "<pre>$(ConvertTo-HtmlText (ConvertTo-Json -InputObject $provenance -Depth 24))</pre>"
    }
    # A single substitution pass prevents placeholder-like input from becoming markup.
    [regex]::Replace($template, '\{\{([A-Za-z]+)\}\}', { param($match) $content[$match.Groups[1].Value] })
}

function Write-NewReport([string] $Path, [string] $Content) {
    $stream = [IO.File]::Open($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
    try {
        $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
        try { $writer.WriteLine($Content) } finally { $writer.Dispose() }
    } finally { $stream.Dispose() }
}

$htmlPath = Resolve-NewOutput $HtmlOutputPath HtmlOutputPath
$jsonPath = if ($JsonOutputPath) { Resolve-NewOutput $JsonOutputPath JsonOutputPath }
if ($jsonPath -and [StringComparer]::OrdinalIgnoreCase.Equals($htmlPath, $jsonPath)) { throw 'HTML and JSON output paths must be distinct.' }
$baseline = Read-ComparisonInput (Resolve-LocalPath $BaselineReportPath BaselineReportPath) BaselineReport
$candidate = Read-ComparisonInput (Resolve-LocalPath $CandidateReportPath CandidateReportPath) CandidateReport
$sections = Compare-Inventory $baseline.inventory $candidate.inventory
$summary = [ordered]@{}
foreach ($section in $sections.Keys) {
    $counts = [ordered]@{}
    foreach ($state in $states) { $counts[$state] = 0 }
    foreach ($row in $sections[$section]) { $counts[$row.changeState]++ }
    $summary[$section] = $counts
}
$result = [ordered]@{
    schemaVersion = 1
    generatedAtUtc = [DateTimeOffset]::UtcNow.ToString('o', [Globalization.CultureInfo]::InvariantCulture)
    baseline = $baseline.evidence
    candidate = $candidate.evidence
    warnings = @(Get-ComparisonWarnings $baseline $candidate)
    evidenceLimitations = @(
        'This offline comparison does not establish authenticity, build or inventory correlation, approval, or certification.'
        'Hashes identify input bytes, not authenticity. Inventory hashes are carried from the source reports, not independently checked.'
        'Unknown includes unavailable sources, ambiguous identity and missing metadata. Counts are comparison rows, not totals across overlapping sources.'
        'Observed hotfix changes can reflect supersedence or provider limitations; removal is not proof of uninstall, regression or a missing patch.'
        'Build evidence is not a vulnerability assessment, patch compliance result or a runtime software inventory.'
    )
    summaryCounts = $summary
    sections = $sections
}
$html = ConvertTo-ComparisonHtml $result
$json = if ($jsonPath) { ConvertTo-Json -InputObject $result -Depth 32 }
Write-NewReport $htmlPath $html
if ($jsonPath) { Write-NewReport $jsonPath $json }
Write-Host "HTML comparison: $htmlPath"
if ($jsonPath) { Write-Host "JSON comparison: $jsonPath" }
