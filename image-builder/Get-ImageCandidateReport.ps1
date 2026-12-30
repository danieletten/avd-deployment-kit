#Requires -Version 7.0
<#
.SYNOPSIS
Collects read-only native evidence for an existing AIB distribution and exact gallery candidate.
.DESCRIPTION
Uses the current Azure CLI sign-in. Does not run builds or change Azure resources.
Null JSON values and 'unknown' terminal values mean unavailable evidence, never success.
The report does not establish build correlation, acceptance, certification or approval.
.PARAMETER InventoryPath
Local schema v1 JSON manually extracted from the matching AIB validation log. The file
is operator-supplied evidence; the report does not verify its link to the artifact.
.EXAMPLE
./Get-ImageCandidateReport.ps1 -ImageTemplateResourceId $templateId -ImageDefinitionName avd-productivity
.EXAMPLE
./Get-ImageCandidateReport.ps1 -ImageTemplateResourceId $templateId -RunOutputName avd-productivity-runOutput -CandidateVersionResourceId $candidateId -ExpectedReplicationRegions swedencentral,northeurope -OutputPath ./candidate.json
#>
[CmdletBinding(DefaultParameterSetName = 'Definition')]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('(?i)^/subscriptions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/resourceGroups/[^/\s?#]+/providers/Microsoft\.VirtualMachineImages/imageTemplates/[A-Za-z0-9_.-]{1,64}$')]
    [string] $ImageTemplateResourceId,

    [Parameter(Mandatory, ParameterSetName = 'Definition')]
    [ValidatePattern('^[A-Za-z0-9_.-]{1,54}$')]
    [string] $ImageDefinitionName,

    [Parameter(Mandatory, ParameterSetName = 'RunOutput')]
    [ValidatePattern('^[A-Za-z0-9_.-]{1,54}-runOutput$')]
    [string] $RunOutputName,

    [ValidateNotNullOrEmpty()]
    [string] $CandidateVersionResourceId,

    [ValidatePattern('^[a-zA-Z0-9]+$')]
    [string[]] $ExpectedReplicationRegions = @(),

    [ValidateNotNullOrEmpty()]
    [string] $OutputPath,

    [ValidateNotNullOrEmpty()]
    [string] $InventoryPath
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$versionIdPattern = '(?i)^/subscriptions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/resourceGroups/[^/\s?#]+/providers/Microsoft\.Compute/galleries/[A-Za-z0-9_.-]+/images/(?<definition>[A-Za-z0-9_.-]+)/versions/[0-9]+\.[0-9]+\.[0-9]+$'
if ($CandidateVersionResourceId -and $CandidateVersionResourceId -notmatch $versionIdPattern) {
    throw 'CandidateVersionResourceId must be a full Azure Compute Gallery /images/<definition>/versions/Major.Minor.Build resource ID, not latest.'
}
if ($PSCmdlet.ParameterSetName -eq 'Definition') {
    $RunOutputName = "${ImageDefinitionName}-runOutput"
} else {
    $ImageDefinitionName = $RunOutputName -replace '(?i)-runOutput$', ''
}
if ($OutputPath) {
    $reportPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
    if (Test-Path -LiteralPath $reportPath) {
        throw "OutputPath already exists: $reportPath. Choose a new file; reports are not overwritten."
    }
    if (-not [System.IO.Directory]::Exists([System.IO.Path]::GetDirectoryName($reportPath))) {
        throw 'OutputPath must be a file in an existing local directory.'
    }
}
function Invoke-AzureRead {
    param([string[]] $Arguments, [string] $EvidenceName)

    $response = & az @Arguments --only-show-errors --output json 2>&1
    if ($LASTEXITCODE -ne 0) {
        $detail = $response -join "`n"
        $action = switch -Regex ($detail) {
            'AuthorizationFailed|Forbidden|AuthorizationPermissionMismatch|\b403\b' { 'Check read permissions at this resource scope and the signed-in tenant.'; break }
            'ResourceNotFound|ResourceGroupNotFound|NotFound|\b404\b' { 'Check the exact resource ID; the resource may not exist or distribution may not have produced it.'; break }
            'az login|AADSTS|Authentication|ExpiredAuthenticationToken|\b401\b' { 'Sign in separately to the correct Azure tenant and retry.'; break }
            default { 'Check Azure CLI installation/version, sign-in, cloud, resource ID, network access and read permissions; retry the documented read command separately.' }
        }
        throw "Cannot read $EvidenceName (Azure CLI exit $LASTEXITCODE). $action Raw CLI errors are omitted to avoid exposing sensitive content."
    }
    try {
        $result = ($response -join "`n") | ConvertFrom-Json -AsHashtable
    } catch {
        throw "Cannot read $EvidenceName`: Azure CLI returned invalid JSON. Check CLI compatibility; no raw response is included."
    }
    if ($result -isnot [System.Collections.IDictionary]) {
        throw "Cannot read $EvidenceName`: Azure CLI returned no resource object. Check the exact ID and read permissions."
    }
    return $result
}

function Format-ObservedValue {
    param($Value)
    if ($null -eq $Value -or "$Value" -eq '') { return 'unknown' }
    return "$Value"
}

function Get-InventoryField($Object, [string] $Name, [System.Text.Json.JsonValueKind] $Kind, [switch] $Nullable) {
    $field = $null
    foreach ($property in $Object.EnumerateObject()) {
        if (-not $property.NameEquals($Name)) { continue }
        if ($null -ne $field) { throw "Invalid software inventory: duplicate '$Name' property." }
        $field = $property.Value
    }
    if ($null -eq $field -or
        ($field.ValueKind -ne $Kind -and -not ($Nullable -and $field.ValueKind -eq 'Null'))) {
        throw "Invalid software inventory: expected '$Name' to be $Kind$(if ($Nullable) { ' or null' })."
    }
    $field
}

function Get-InventoryText($Element, [string] $Name) {
    if ($Element.ValueKind -ne 'String' -or [string]::IsNullOrWhiteSpace($Element.GetString())) {
        throw "Invalid software inventory: expected nonempty text for '$Name'."
    }
    $Element.GetString()
}

function Get-InventoryMetadata($Object, [string[]] $Names) {
    $metadata = [ordered]@{}
    foreach ($name in $Names) {
        $field = Get-InventoryField $Object $name String -Nullable
        $metadata[$name] = if ($field.ValueKind -eq 'Null') { $null } else { Get-InventoryText $field $name }
    }
    $metadata
}

function Get-InventoryRows($Root, [string] $Name, [string[]] $Fields) {
    $array = Get-InventoryField $Root $Name Array
    foreach ($item in $array.EnumerateArray()) {
        if ($item.ValueKind -ne 'Object') { throw "Invalid software inventory: '$Name' entries must be objects." }
        Get-InventoryMetadata $item $Fields
    }
}

function Read-SoftwareInventory([string] $Path) {
    try {
        $provider = $null
        $drive = $null
        $filePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref]$provider, [ref]$drive)
        if ($provider.Name -ne 'FileSystem' -or $filePath.StartsWith('\\')) { throw 'A local filesystem path is required.' }
        $bytes = [System.IO.File]::ReadAllBytes($filePath)
    } catch {
        throw 'Cannot read InventoryPath. Supply a readable local inventory JSON file.'
    }
    try {
        $text = [System.Text.UTF8Encoding]::new($false, $true).GetString($bytes).TrimStart([char]0xFEFF)
        $document = [System.Text.Json.JsonDocument]::Parse($text, [System.Text.Json.JsonDocumentOptions]::new())
    } catch {
        throw 'Invalid software inventory JSON. Supply the extracted UTF-8 payload without log prefixes or markers.'
    }
    try {
        $root = $document.RootElement
        if ($root.ValueKind -ne 'Object') { throw 'Invalid software inventory: expected a JSON object.' }
        $schema = Get-InventoryField $root schemaVersion Number
        $version = 0
        if (-not $schema.TryGetInt32([ref]$version) -or $version -ne 1) { throw 'Unsupported software inventory schemaVersion; expected 1.' }
        $timestamp = Get-InventoryField $root collectedAtUtc String
        $collectedAt = [DateTimeOffset]::MinValue
        if ($timestamp.GetString() -cnotmatch '(Z|\+00:00)$' -or -not $timestamp.TryGetDateTimeOffset([ref]$collectedAt)) {
            throw 'Invalid software inventory collectedAtUtc: expected an ISO 8601 UTC timestamp.'
        }

        $baselineSources = 'operatingSystem', 'installedSoftware64', 'installedSoftware32', 'provisionedPackages', 'hotfixes'
        $componentNames = 'fsLogix', 'microsoft365Apps', 'microsoftEdge', 'googleChrome', 'powerShell7'
        $statusObject = Get-InventoryField $root collectionStatus Object
        $status = [ordered]@{}
        foreach ($name in $baselineSources + $componentNames) {
            $value = (Get-InventoryField $statusObject $name String).GetString()
            $validStates = if ($name -in $baselineSources) { 'collected', 'failed' } else { 'collected', 'failed', 'notInstalled', 'metadataUnavailable' }
            if ([Array]::IndexOf([string[]]$validStates, $value) -lt 0) { throw "Invalid software inventory collectionStatus for '$name'." }
            $status[$name] = $value
        }

        $missingMetadata = [System.Collections.Generic.List[string]]::new()
        $os = $null
        $osObject = Get-InventoryField $root operatingSystem Object -Nullable
        if (($osObject.ValueKind -eq 'Null') -ne ($status.operatingSystem -eq 'failed')) {
            throw 'Invalid software inventory: operatingSystem contradicts its collection status.'
        }
        if ($osObject.ValueKind -eq 'Object') {
            $os = Get-InventoryMetadata $osObject @('productName', 'edition', 'displayVersion', 'buildNumber', 'architecture')
            if ($os.buildNumber -notmatch '\A[0-9]+\z') { throw 'Invalid software inventory: expected a numeric Windows buildNumber string.' }
            $ubr = Get-InventoryField $osObject ubr Number -Nullable
            $os.ubr = $null
            if ($ubr.ValueKind -eq 'Number') {
                $revision = 0
                if (-not $ubr.TryGetInt32([ref]$revision) -or $revision -lt 0) { throw 'Invalid software inventory: expected a nonnegative integer UBR.' }
                $os.ubr = $revision
            }
            if ($os.Values -contains $null) { $missingMetadata.Add('operatingSystem') }
        }

        $componentsObject = Get-InventoryField $root components Object
        $components = [ordered]@{}
        foreach ($name in $componentNames) {
            $item = Get-InventoryField $componentsObject $name Object -Nullable
            $hasEvidence = $status[$name] -in 'collected', 'metadataUnavailable'
            if (($item.ValueKind -eq 'Object') -ne $hasEvidence) {
                throw "Invalid software inventory: '$name' contradicts its collection status."
            }
            $components[$name] = $null
            if (-not $hasEvidence) { continue }
            $component = Get-InventoryMetadata $item @('version')
            $hasMissingMetadata = $null -eq $component.version
            if ($name -eq 'microsoft365Apps') {
                $component.architecture = (Get-InventoryMetadata $item @('architecture')).architecture
                $component.productIds = @(
                    foreach ($id in (Get-InventoryField $item productIds Array).EnumerateArray()) { Get-InventoryText $id productIds }
                )
                $hasMissingMetadata = $hasMissingMetadata -or $null -eq $component.architecture -or $component.productIds.Count -eq 0
            }
            if ($hasMissingMetadata -ne ($status[$name] -eq 'metadataUnavailable')) {
                throw "Invalid software inventory: '$name' metadata contradicts its collection status."
            }
            if ($hasMissingMetadata) { $missingMetadata.Add($name) }
            $components[$name] = $component
        }

        $software = @(Get-InventoryRows $root installedSoftware @('displayName', 'displayVersion', 'publisher', 'registryView', 'registryEntryId'))
        $packages = @(Get-InventoryRows $root provisionedPackages @('name', 'version', 'architecture', 'packageName'))
        $hotfixes = @(Get-InventoryRows $root hotfixes @('hotfixId', 'description'))
        foreach ($entry in $software) {
            $viewSource = if ('Registry64'.Equals($entry.registryView)) {
                'installedSoftware64'
            } elseif ('Registry32'.Equals($entry.registryView)) {
                'installedSoftware32'
            } else {
                throw 'Invalid software inventory: unexpected software registryView.'
            }
            if ($null -eq $entry.displayName -or $null -eq $entry.registryEntryId -or $status[$viewSource] -ne 'collected') {
                throw 'Invalid software inventory: a software entry lacks identity or belongs to a failed registry view.'
            }
            if (($entry.Values -contains $null) -and $viewSource -notin $missingMetadata) { $missingMetadata.Add($viewSource) }
        }
        foreach ($name in 'provisionedPackages', 'hotfixes') {
            $rows = if ($name -eq 'provisionedPackages') { $packages } else { $hotfixes }
            if ($rows.Count -and $status[$name] -eq 'failed') { throw "Invalid software inventory: failed '$name' has entries." }
            if ($rows | Where-Object { $_.Values -contains $null } | Select-Object -First 1) { $missingMetadata.Add($name) }
        }
        $inventoryLimitations = @(
            foreach ($line in (Get-InventoryField $root limitations Array).EnumerateArray()) { Get-InventoryText $line limitations }
        )
        $evidenceStatus = if ('collected' -notin $status.Values -and 'metadataUnavailable' -notin $status.Values) {
            'unavailable'
        } elseif ('failed' -in $status.Values -or $missingMetadata.Count) {
            'incomplete'
        } else {
            'collected'
        }

        $stream = [System.IO.MemoryStream]::new($bytes)
        try { $hash = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash } finally { $stream.Dispose() }
        [ordered]@{
            schemaVersion = $version
            collectedAtUtc = $timestamp.GetString()
            evidenceStatus = $evidenceStatus
            operatingSystem = $os
            components = $components
            installedSoftware = $software
            provisionedPackages = $packages
            hotfixes = $hotfixes
            collectionStatus = $status
            metadataUnavailableSources = $missingMetadata.ToArray()
            limitations = $inventoryLimitations
            summaryCounts = [ordered]@{
                installedSoftware = if ($status.installedSoftware64 -eq 'collected' -and $status.installedSoftware32 -eq 'collected') { $software.Count } else { $null }
                provisionedPackages = if ($status.provisionedPackages -eq 'collected') { $packages.Count } else { $null }
                hotfixes = if ($status.hotfixes -eq 'collected') { $hotfixes.Count } else { $null }
            }
            inventoryFileSha256 = $hash
            inventoryToArtifactCorrelation = 'operatorSuppliedUnverified'
        }
    } finally {
        $document.Dispose()
    }
}

function Write-SoftwareInventorySummary($Inventory) {
    $os = $Inventory.operatingSystem
    $status = $Inventory.collectionStatus
    $counts = $Inventory.summaryCounts
    Write-Host "Software inventory: $($Inventory.evidenceStatus) | $($Inventory.collectedAtUtc) | operator-supplied, artifact correlation unverified"
    $windows = "Windows edition: $(Format-ObservedValue $os.edition) | release: $(Format-ObservedValue $os.displayVersion) | build: $(Format-ObservedValue $os.buildNumber) | UBR: $(Format-ObservedValue $os.ubr)"
    Write-Host ($windows -replace '[\p{Cc}\p{Cf}]', ' ')
    $labels = [ordered]@{ fsLogix = 'FSLogix'; microsoft365Apps = 'Microsoft 365 Apps'; microsoftEdge = 'Edge'; googleChrome = 'Chrome'; powerShell7 = 'PowerShell 7' }
    foreach ($name in $labels.Keys) {
        $observed = if ($status[$name] -eq 'notInstalled') { 'not installed (checked locations)' } else { Format-ObservedValue $Inventory.components[$name].version }
        Write-Host ("$($labels[$name]): $observed" -replace '[\p{Cc}\p{Cf}]', ' ')
    }
    $softwareCount = if ($null -eq $counts.installedSoftware -and 'collected' -in @($status.installedSoftware64, $status.installedSoftware32)) {
        "$($Inventory.installedSoftware.Count) observed (one registry view unavailable)"
    } else { Format-ObservedValue $counts.installedSoftware }
    Write-Host "Installed software entries: $softwareCount | provisioned packages: $(Format-ObservedValue $counts.provisionedPackages) | hotfixes: $(Format-ObservedValue $counts.hotfixes)"
    $failed = @($status.Keys | Where-Object { $status[$_] -eq 'failed' })
    if ($failed.Count) { Write-Host "Failed inventory sources: $($failed -join ', ')" }
    if ($Inventory.metadataUnavailableSources.Count) { Write-Host "Sources with missing metadata: $($Inventory.metadataUnavailableSources -join ', ')" }
    Write-Host 'Inventory limitations (file hash identifies bytes, not authenticity or artifact correlation):'
    foreach ($line in $Inventory.limitations) { Write-Host ("- $line" -replace '[\p{Cc}\p{Cf}]', ' ') }
}

$softwareInventory = if ($InventoryPath) { Read-SoftwareInventory $InventoryPath }
if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    throw 'Azure CLI (az) is required on PATH. Install it and sign in separately before collecting evidence.'
}

$startedAt = [DateTimeOffset]::UtcNow.ToString('o')
$limitations = [System.Collections.Generic.List[string]]::new()
$limitations.Add('Build-to-artifact correlation is unverified: lastRunStatus is mutable; run outputs have no immutable build-run ID. An old output can survive a newer failed/running build. Times, tags and Succeeded states do not establish correlation.')
$limitations.Add('Source and exactVersion are observed on the current template, not independently verified for this artifact or a historical build.')
$limitations.Add('Reads are sequential, not an atomic snapshot. Capture evidence before another run and correlate with retained native customization/validation logs using the Day-2 guidance.')
$limitations.Add('Free-form run/provisioning messages, regional details and raw CLI errors are omitted because they can expose script content or secrets. Message availability and native failure states/codes are reported; inspect details separately with authorized access.')
$limitations.Add('Technical publication is not certification or production approval. AVD registration, sign-in, FSLogix, security acceptance and manual release approval require separate checks.')

$templateQuery = "{id:id,name:name,provisioningState:properties.provisioningState,provisioningErrorCode:properties.provisioningError.code,provisioningMessageAvailable:not_null(properties.provisioningError.message, '') != '',lastRunStatus:{runState:properties.lastRunStatus.runState,runSubState:properties.lastRunStatus.runSubState,startTime:properties.lastRunStatus.startTime,endTime:properties.lastRunStatus.endTime,messageAvailable:not_null(properties.lastRunStatus.message, '') != ''},source:{type:properties.source.type,publisher:properties.source.publisher,offer:properties.source.offer,sku:properties.source.sku,version:properties.source.version,exactVersion:properties.source.exactVersion},distributions:properties.distribute[].{type:type,runOutputName:runOutputName,galleryImageId:galleryImageId}}"
$template = Invoke-AzureRead -EvidenceName 'image template' -Arguments @(
    'resource', 'show', '--ids', $ImageTemplateResourceId, '--api-version', '2024-02-01', '--query', $templateQuery
)
if ($template.id -ine $ImageTemplateResourceId) {
    throw 'Azure did not return the requested template ID. Check the ID and Azure CLI compatibility; no candidate was selected.'
}
$lastRun = $template.lastRunStatus ?? @{}
$source = $template.source ?? @{}
foreach ($field in @('name', 'provisioningState')) {
    if (-not $template[$field]) { $limitations.Add("Template $field is unknown.") }
}
foreach ($field in @('runState', 'runSubState', 'startTime', 'endTime')) {
    if (-not $lastRun[$field] -or "$($lastRun[$field])" -match '^0001-01-01') {
        $limitations.Add("Last-run $field is unknown (missing or Azure's unset time).")
    }
}
if ($lastRun.runState -ne 'Succeeded') {
    $limitations.Add('The observed last run is not Succeeded. Any resolved output must not be attributed to this run.')
}
foreach ($field in @('type', 'publisher', 'offer', 'sku', 'version', 'exactVersion')) {
    if (-not $source[$field]) { $limitations.Add("Template source $field is unknown; no current Marketplace latest lookup is performed.") }
}
$distribution = @($template.distributions | Where-Object { $_.runOutputName -ieq $RunOutputName })
if ($distribution.Count -ne 1 -or $distribution[0].type -ne 'SharedImage') {
    $limitations.Add('A unique SharedImage distribution matching the requested run-output name is unavailable in the current template; its configured destination is unverified.')
}

$runOutputId = "$ImageTemplateResourceId/runOutputs/$RunOutputName"
$runOutput = @{}
$gallery = @{}
$resolvedCandidateId = $null
$candidateMatches = $null
try {
    $runOutput = Invoke-AzureRead -EvidenceName "distribution run output $runOutputId" -Arguments @(
        'resource', 'show', '--ids', $runOutputId, '--api-version', '2024-02-01',
        '--query', '{id:id,provisioningState:properties.provisioningState,artifactId:properties.artifactId,createdAt:systemData.createdAt,lastModifiedAt:systemData.lastModifiedAt}'
    )
} catch {
    $limitations.Add($_.Exception.Message)
}
if ($runOutput.id -and $runOutput.id -ine $runOutputId) {
    throw 'Azure returned a different run-output ID. No candidate was selected; check CLI compatibility.'
}
if (-not $runOutput.provisioningState) { $limitations.Add('Run-output provisioning state is unknown.') }
if ($runOutput.provisioningState -and $runOutput.provisioningState -ne 'Succeeded') {
    $limitations.Add('The observed run output is not Succeeded; an artifact ID alone is not evidence of successful distribution.')
}
if (-not $runOutput.id) { $limitations.Add('Observed run-output ID is unknown.') }
if ($runOutput.artifactId) {
    if ($runOutput.artifactId -notmatch $versionIdPattern) {
        throw 'The run output artifactId is not a full numeric gallery image version ID. No fallback or latest lookup is allowed.'
    }
    if ($Matches.definition -ine $ImageDefinitionName) {
        throw 'The run output artifact belongs to another image definition. Check the selected definition/run-output name.'
    }
    $resolvedCandidateId = $runOutput.artifactId
    if ($CandidateVersionResourceId) {
        $candidateMatches = $CandidateVersionResourceId -ieq $resolvedCandidateId
        if (-not $candidateMatches) {
            throw "CandidateVersionResourceId does not match the run output. Supplied: $CandidateVersionResourceId. Resolved: $resolvedCandidateId. No alternate candidate was read."
        }
    }
    if ($distribution.Count -eq 1 -and $distribution[0].galleryImageId) {
        $destinationId = $resolvedCandidateId -replace '(?i)/versions/[^/]+$', ''
        if ($distribution[0].galleryImageId -ine $destinationId -and $distribution[0].galleryImageId -ine $resolvedCandidateId) {
            throw 'The run output artifact differs from the current template distribution gallery/definition. Investigate stale output or changed configuration.'
        }
    }
    try {
        $gallery = Invoke-AzureRead -EvidenceName "candidate version $resolvedCandidateId" -Arguments @(
            'sig', 'image-version', 'show', '--ids', $resolvedCandidateId, '--expand', 'ReplicationStatus',
            '--query', '{id:id,name:name,provisioningState:provisioningState,publishingProfile:publishingProfile,replicationStatus:{aggregatedState:replicationStatus.aggregatedState,summary:replicationStatus.summary[].{region:region,state:state,progress:progress}},tags:tags}'
        )
    } catch {
        $limitations.Add($_.Exception.Message)
    }
    if ($gallery.id -and $gallery.id -ine $resolvedCandidateId) { throw 'Azure returned a different gallery version ID. Check CLI compatibility.' }
} else {
    $limitations.Add('Run-output artifactId is unknown. No gallery version was read; an explicit candidate cannot substitute for missing distribution evidence.')
}
if ($CandidateVersionResourceId -and $null -eq $candidateMatches) {
    $limitations.Add('The supplied candidate ID could not be cross-checked against the run output.')
}
foreach ($field in @('id', 'name', 'provisioningState')) {
    if (-not $gallery[$field]) { $limitations.Add("Gallery version $field is unknown.") }
}
$publishing = $gallery.publishingProfile ?? @{}
$replication = $gallery.replicationStatus ?? @{}
$targetRegions = @($publishing.targetRegions | Where-Object { $null -ne $_ })
$regionalStatus = @($replication.summary | Where-Object { $null -ne $_ })
if (-not $publishing.publishedDate) { $limitations.Add('Gallery publishedDate is unknown.') }
if (-not $targetRegions.Count) { $limitations.Add('Gallery replication target regions are unknown.') }
if (-not $replication.aggregatedState) { $limitations.Add('Aggregate replication state is unknown.') }
if (-not $ExpectedReplicationRegions.Count) {
    $limitations.Add('Expected replication regions were not supplied; only observed target/status regions are shown, not release-region coverage.')
}
$regions = @(@($ExpectedReplicationRegions) + @($targetRegions.name) + @($regionalStatus.region) |
    Where-Object { $_ } | ForEach-Object { ($_ -replace '\s', '').ToLowerInvariant() } | Sort-Object -Unique)
$regionEvidence = @(foreach ($region in $regions) {
    $targets = @($targetRegions | Where-Object { ($_.name -replace '\s', '') -ieq $region })
    $statuses = @($regionalStatus | Where-Object { ($_.region -replace '\s', '') -ieq $region })
    $state = if ($statuses.Count -eq 1) { $statuses[0].state } else { $null }
    if (-not $state) { $limitations.Add("Replication state for $region is unknown; no unique regional status was returned.") }
    if ($targets.Count -ne 1) { $limitations.Add("No unique publishing target was returned for $region; target coverage is unverified.") }
    [pscustomobject]@{
        region = $region
        expected = if ($ExpectedReplicationRegions.Count) { $ExpectedReplicationRegions -icontains $region } else { $null }
        publishingTarget = if ($null -ne $publishing.targetRegions) { $targets.Count -eq 1 } else { $null }
        state = $state
        progress = if ($statuses.Count -eq 1) { $statuses[0].progress } else { $null }
    }
})
$provenance = [ordered]@{}
$tags = $gallery.tags ?? @{}
foreach ($tag in @('imageDefinition', 'workload', 'environment', 'sourceType', 'sourcePublisher', 'sourceOffer', 'sourceSku', 'sourceConfiguredVersion', 'aibTemplateNamePrefix', 'aibTemplateResourceGroup', 'sourceRevision', 'sourceVersion', 'creationTime')) {
    if ($tags.Contains($tag)) { $provenance[$tag] = $tags[$tag] }
}
if (-not $provenance.Count) { $limitations.Add('Known artifact provenance tags are unavailable; unrelated tags are not collected.') }

$report = [ordered]@{
    collectionStartedAtUtc = $startedAt
    collectionEndedAtUtc = [DateTimeOffset]::UtcNow.ToString('o')
    template = [ordered]@{ id = $template.id; name = $template.name; provisioningState = $template.provisioningState; provisioningErrorCode = $template.provisioningErrorCode; provisioningMessageAvailable = $template.provisioningMessageAvailable }
    lastRunStatus = $lastRun
    templateSource = $source
    runOutput = [ordered]@{ requestedId = $runOutputId; observedId = $runOutput.id; provisioningState = $runOutput.provisioningState; artifactId = $resolvedCandidateId; createdAt = $runOutput.createdAt; lastModifiedAt = $runOutput.lastModifiedAt }
    suppliedCandidateId = $CandidateVersionResourceId
    suppliedCandidateMatchesRunOutput = $candidateMatches
    buildToArtifactCorrelation = 'unverified'
    galleryVersion = [ordered]@{ id = $gallery.id; version = $gallery.name; provisioningState = $gallery.provisioningState; publishedDate = $publishing.publishedDate; excludeFromLatest = $publishing.excludeFromLatest; targetRegions = @($targetRegions | Select-Object name, regionalReplicaCount, storageAccountType); aggregatedReplicationState = $replication.aggregatedState; regions = $regionEvidence; provenanceTags = $provenance }
    evidenceLimitations = @($limitations)
}
if ($InventoryPath) { $report.softwareInventory = $softwareInventory }

Write-Host 'AIB candidate technical evidence (not certification or approval)'
Write-Host "Collected UTC: $startedAt to $($report.collectionEndedAtUtc)"
Write-Host "Template: $(Format-ObservedValue $template.name) | $(Format-ObservedValue $template.id)"
Write-Host "Template provisioning: $(Format-ObservedValue $template.provisioningState) | error code: $(Format-ObservedValue $template.provisioningErrorCode) | message available: $(Format-ObservedValue $template.provisioningMessageAvailable)"
Write-Host "Current/last run: $(Format-ObservedValue $lastRun.runState) / $(Format-ObservedValue $lastRun.runSubState) | message available: $(Format-ObservedValue $lastRun.messageAvailable)"
Write-Host "Run times: $(Format-ObservedValue $lastRun.startTime) to $(Format-ObservedValue $lastRun.endTime)"
Write-Host "Template source: $(Format-ObservedValue $source.type) | $(Format-ObservedValue $source.publisher) / $(Format-ObservedValue $source.offer) / $(Format-ObservedValue $source.sku)"
Write-Host "Configured source version: $(Format-ObservedValue $source.version) | observed exactVersion: $(Format-ObservedValue $source.exactVersion)"
Write-Host "Run output requested: $runOutputId"
Write-Host "Run output observed: $(Format-ObservedValue $runOutput.id) | provisioning: $(Format-ObservedValue $runOutput.provisioningState)"
Write-Host "Run-output artifact: $(Format-ObservedValue $resolvedCandidateId)"
Write-Host "Supplied candidate matches run output: $(Format-ObservedValue $candidateMatches)"
Write-Host "Gallery observed: $(Format-ObservedValue $gallery.id) | version: $(Format-ObservedValue $gallery.name) | provisioning: $(Format-ObservedValue $gallery.provisioningState)"
Write-Host "Published: $(Format-ObservedValue $publishing.publishedDate) | aggregate replication: $(Format-ObservedValue $replication.aggregatedState)"
if ($regionEvidence.Count) { $regionEvidence | Format-Table region, expected, publishingTarget, @{ Label = 'state'; Expression = { Format-ObservedValue $_.state } }, progress -AutoSize | Out-Host }
Write-Host "Provenance tags: $($provenance | ConvertTo-Json -Compress)"
Write-Host 'Evidence limitations:'
foreach ($limitation in $limitations) { Write-Host "- $limitation" }
if ($InventoryPath) { Write-SoftwareInventorySummary $softwareInventory }

if ($OutputPath) {
    $stream = [System.IO.File]::Open($reportPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
    $writer = [System.IO.StreamWriter]::new($stream, [System.Text.UTF8Encoding]::new($false))
    try { $writer.WriteLine(($report | ConvertTo-Json -Depth 12)) } finally { $writer.Dispose() }
    Write-Host "JSON report: $reportPath"
}