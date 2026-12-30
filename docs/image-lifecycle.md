# Release and replace AVD images

Build once in non-production. Qualify the same numeric gallery version through
development, test and acceptance. Copy the approved artifact to production, then
roll it out in a separate Compute batch. Keep the previous version and hosts
available for rollback.

| Task | Start here |
| --- | --- |
| First build | [Deploy galleries and a template](../image-builder/README.md) |
| Repeat a build | [Inspect the existing template](#inspect-a-build) |
| Change content | [Customize the profile](../image-builder/CUSTOMIZATIONS.md), then [replace the template](#replace-a-template) |
| Review a candidate | [Resolve the version](#resolve-the-candidate), [collect evidence](#candidate-report) and [record acceptance](#release-checklist) |
| Release or recover | [Promote](#promote-an-approved-image), [replace hosts](#deploy-a-replacement-compute-batch) or [roll back](#rollback-and-retirement) |

## Image compatibility

The [gallery entrypoint](../image-builder/gallery.bicep) creates generalized Windows
x64 Gen2 definitions with Trusted Launch. Match source capabilities and definition
metadata across both galleries. The kit disables feature updates on existing
definitions. If an identifier or incompatible feature must change, create matching
new definitions, update the build profile and retain the old definitions and versions
for rollback.

Both included gallery profiles declare support for SCSI and NVMe. Compute leaves
disk controller selection to Azure by default. When using a custom source image or
a different VM family, verify image and VM compatibility before deployment.

## Inspect a build

Use PowerShell 7 from the repository root with the intended Azure CLI tenant and
builder subscription. For an existing template, recover the values below from the
saved [deployment outputs](../image-builder/README.md#deploy-the-template).
Use the actual timestamped ID. Skip these assignments if continuing in that session.
For Productivity, use `avd-productivity`. For Engineering, use `avd-engineering`.

```powershell
$buildSub = '<builder-subscription-id>'
$templateId = '<imageTemplateResourceId>'
$definition = 'avd-productivity'
$definitionId = '<imageDefinitionResourceId>'
```

For an unchanged build, [start the existing template once](../image-builder/README.md#start-a-build).
For a submitted or triggered build, repeat only this read until the run ends.

```powershell
$template = az resource show --ids $templateId --api-version 2024-02-01 `
  --query '{state:properties.provisioningState,error:properties.provisioningError,run:properties.lastRunStatus,source:properties.source,staging:properties.stagingResourceGroup}' `
  -o json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or !$template) { throw 'Cannot read the template' }
$template | ConvertTo-Json -Depth 6
```

Compare `run.startTime` with the request. Inspect `runState`, `runSubState`,
`message` and `endTime`. Template provisioning and asynchronous submission can
succeed before the build fails. Stop on a failed, canceled or unexpected run.

**Capture evidence before another run.** The last-run status changes and an old
run output can survive a failed build. `az image builder show-runs` lists distribution
outputs. Use the Activity Log for operation times and correlation IDs.

```powershell
az monitor activity-log list --subscription $buildSub --resource-id $templateId --offset 7d `
  --query '[].{time:eventTimestamp,operation:operationName.value,status:status.value,correlation:correlationId}' -o table
if ($LASTEXITCODE -ne 0) { throw 'Cannot read template activity' }
```

### Collect build logs

Use the staging ID from the deployment or `$template.staging`. If absent, locate
the native group by its association tags. Confirm **both** the template name and
group. During a run, [ACI logs](https://learn.microsoft.com/azure/virtual-machines/linux/image-builder-troubleshoot#customization-log)
can help before the files are available.

```powershell
$templateName = ($templateId -split '/')[-1]
az group list --subscription $buildSub --tag "imageTemplateName=$templateName" `
  --query '[].{group:name,builder:tags.imageTemplateResourceGroupName}' -o table
if ($LASTEXITCODE -ne 0) { throw 'Cannot locate staging' }

$stagingGroup = '<confirmed-staging-group-name>'
az storage account list --subscription $buildSub --resource-group $stagingGroup `
  --query '[].name' -o tsv
if ($LASTEXITCODE -ne 0) { throw 'Cannot list staging accounts' }
```

Use a permitted network path and Storage Blob Data Reader or equivalent. Keep
messages, scripts, logs and reports in a restricted per-run directory outside Git.
Do not retrieve account keys or change storage controls for diagnostics.

```powershell
$logAccount = '<staging-account-name>'
az storage blob list --account-name $logAccount --container-name packerlogs --auth-mode login `
  --query "[?ends_with(name, 'customization.log') || ends_with(name, 'validation.log')].{name:name,modified:properties.lastModified}" -o table
if ($LASTEXITCODE -ne 0) { throw 'Cannot list build logs' }
```

Match the folder to the run times and operation evidence before downloading.
Use a fresh directory to keep logs from different runs separate.

```powershell
$evidence = '<existing-restricted-directory>'
$folder = '<matching-run-folder>'
foreach ($log in 'customization.log', 'validation.log') {
    az storage blob download --account-name $logAccount --container-name packerlogs `
      --auth-mode login --name "$folder/$log" --file (Join-Path $evidence $log) `
      --overwrite false --no-progress -o none
    if ($LASTEXITCODE -ne 0) { throw "Cannot retrieve $log" }
}
```

### Troubleshoot failures

| Symptom | Likely cause and first check |
| --- | --- |
| Template submission fails | Read the deployment error. Check gallery ID, stage tag, definition, staging association and effective role assignments before retrying. |
| Staging group already associated | Identify the owning template. Run that template unchanged or allocate fresh [staging](../image-builder/README.md#staging-resource-groups). Never clear association tags to force reuse. |
| Key-based authentication denied | Inspect effective storage policy, including Shared Key and public network modifications. Agree a compatible staging arrangement with the platform owner before submission. A naming prefix alone cannot fix policy. |
| Disk creation or subnet join denied | Check the template identity and, for Windows with pre-created staging and an existing VNet, the distinct [AIB service principal grant](../image-builder/README.md#staging-resource-groups). |
| Download, servicing or restart timeout | Find the last customizer in `customization.log`. Check [build networking](../image-builder/README.md#build-network), artifact reachability, checksum, installer result and pending reboot. |
| Validation fails or no version appears | Read the named check in `validation.log`. Compare the expected and observed FSLogix versions, service configuration and required inventory sources. An early failure can leave no validation log. |
| Distribution fails after validation | Check the exact definition, version collision, gallery role propagation, replica regions and storage type. Inspect the run output before retrying. |

Customization and validation failures request native cleanup and block distribution.
Preserve available logs before retiring the template. Correct external dependencies
before rerunning unchanged content. For a profile change, [replace the template](#replace-a-template).

## Resolve the candidate

Confirm the requested build and its logs match before using the distribution output.
If another run started, stop and reconcile the retained evidence first.
Use the saved definition ID to check the destination. Never select the newest version
from a list or use `/versions/latest`.

```powershell
if ($template.run.runState -ne 'Succeeded') { throw 'Confirm a successful build first' }
$runOutputId = "$templateId/runOutputs/${definition}-runOutput"
$output = az resource show --ids $runOutputId --api-version 2024-02-01 `
  --query '{id:id,state:properties.provisioningState,artifact:properties.artifactId}' `
  -o json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or $output.id -ine $runOutputId -or $output.state -ne 'Succeeded') {
    throw 'Missing or unsuccessful distribution'
}
$candidateId = $output.artifact
if ($candidateId -notmatch ('^' + [regex]::Escape($definitionId) + '/versions/\d+\.\d+\.\d+$')) {
    throw 'Unexpected gallery, definition or version'
}
az sig image-version show --ids $candidateId --expand ReplicationStatus `
  --query '{id:id,state:provisioningState,publishing:publishingProfile,replication:replicationStatus,tags:tags}' -o json
if ($LASTEXITCODE -ne 0) { throw 'Cannot inspect candidate' }
```

Require version provisioning `Succeeded` and replication `Completed` in **each**
expected region. Compare publishing targets and regional status with the profile,
including the builder, pilot and planned copy-source regions. Check storage type
and `excludeFromLatest`. An aggregate status alone cannot establish coverage.

Record the configured Marketplace source and observed `$template.source.exactVersion`
separately. If absent, record it as unknown. Looking up today's `latest` cannot
recover the build input. Optional profile `provenance` tags describe configured
inputs, a template prefix and optional operator-supplied revision. They are mutable
and persist across runs of that template. Keep the actual IDs and logs.

## Build-time software inventory

In the matched `validation.log`, find `Collect-ImageInventory`. Extract only the JSON
between `AVD_IMAGE_INVENTORY_JSON_BEGIN` and `AVD_IMAGE_INVENTORY_JSON_END`, stripping
log prefixes. Save the complete schema v1 object as UTF-8 `inventory.json` beside
the original log. No file is written to the image by the collector.

| Source | Interpretation |
| --- | --- |
| OS, both machine uninstall registry views, provisioned AppX/MSIX and observed hotfixes | Required reads. A required read failure fails validation even if JSON was emitted. Per-user installs are outside this inventory. |
| FSLogix, Microsoft 365 Apps, Edge, Chrome and PowerShell 7 | Optional metadata probes. `notInstalled` means no evidence at the checked locations. `metadataUnavailable` means some fields were missing. |
| `failed`, missing markers or truncated JSON | Investigate the source or log. Never replace missing evidence with an empty list. |

`Win32_QuickFixEngineering` exposes only some updates. This is a build-time snapshot.
Assess patch compliance independently and verify the actual deployed software.

### Candidate report

Run [Get-ImageCandidateReport.ps1](../image-builder/Get-ImageCandidateReport.ps1)
with Azure CLI read access to the template, run output and version. Adjust expected
regions to your profile. Use a new output filename in the existing evidence directory.

```powershell
$report = Join-Path $evidence 'candidate.json'
./image-builder/Get-ImageCandidateReport.ps1 -ImageTemplateResourceId $templateId `
  -ImageDefinitionName $definition -CandidateVersionResourceId $candidateId `
  -ExpectedReplicationRegions swedencentral,northeurope `
  -InventoryPath (Join-Path $evidence 'inventory.json') -OutputPath $report
```

- Alternatively pass `-RunOutputName avd-productivity-runOutput` in place of
  `-ImageDefinitionName` for Productivity. The optional candidate ID
  cross-checks the output. It cannot replace missing distribution evidence.
- Omit `-InventoryPath` when unavailable and record the gap. Invalid inventory,
  an unreadable template or a mismatched candidate stops the report. Downstream
  read failures can instead appear in `evidenceLimitations`. Check each expected
  region's publishing target, state and progress. Treat null values as unknown.
- For `incomplete` or `unavailable` inventory, inspect `collectionStatus` and
  `limitations`. A null count means unknown. One failed registry view leaves the
  combined count unknown even when rows from the other view are available.
- The script reads Azure sequentially. `buildToArtifactCorrelation` remains
  `unverified` and supplied inventory remains `operatorSuppliedUnverified`.
  Correlate both manually with the retained logs. Stop if evidence is ambiguous.

### Compare candidate evidence

Use [Compare-ImageCandidateReports.ps1](../image-builder/Compare-ImageCandidateReports.ps1)
offline with two saved **candidate reports**. Select the accepted baseline for the
same profile. Use distinct new paths for the self-contained HTML and optional JSON.

```powershell
./image-builder/Compare-ImageCandidateReports.ps1 `
  -BaselineReportPath '<accepted-baseline-report.json>' -CandidateReportPath $report `
  -HtmlOutputPath (Join-Path $evidence 'comparison.html') `
  -JsonOutputPath (Join-Path $evidence 'comparison.json')
```

Review warnings for differing profiles, OS releases and architectures before using
the comparison. Retain the source reports and inventory files. Hashes identify
file bytes. They establish neither authorship nor association with the build.

- Software matches by registry view and key, then by unique normalized publisher
  and name in that view. Ambiguous matches and unavailable sources produce
  `Unknown`. A successful registry view remains usable if the other fails.
- Numeric versions with one to four parts and equal part counts can be ordered.
  Other differences can appear as `Changed`. Missing versions are unknown.
- Provisioned packages match by identity excluding version. Hotfixes match by
  observed ID. A missing hotfix can reflect supersedence or collection limits.
  Investigate unexpected removals or downgrades against the original evidence.

## Perform AVD acceptance

1. Select the [Development Compute profile](../compute/README.md#image-selection)
   for [Productivity](../compute/env/dev-productivity.bicepparam) or
   [Engineering](../compute/env/dev-engineering.bicepparam). Set the environment variable
   read by the selected parameter file to `$candidateId` in place of the Compute
   example's placeholder assignment. For Productivity, the standard profile
   reads `AVD_PRODUCTIVITY_IMAGE_VERSION_RESOURCE_ID` and the parallel batch example reads
   `AVD_PRODUCTIVITY_NEXT_IMAGE_VERSION_RESOURCE_ID`. Leave the previous batch's image selection
   unchanged. Grant the Compute deployment identity gallery read access.
2. Use [pilot-only access](core-redeployment.md#control-admission) with Autoscale disabled.
   For an existing workload, [pause Autoscale](core-redeployment.md#capacity-expansion-and-parallel-batches)
   before deploying a [parallel batch](../compute/README.md#advanced-parallel-batch).
   **An entitled pool can admit users immediately.** Strict isolation requires a
   separate pilot-only Standard pool. Drain after registration has a race.
3. Check every pilot VM's `imageReference.id` against the exact candidate. Keep
   the same artifact through all acceptance environments.

```powershell
az vm show --ids '<session-host-vm-resource-id>' `
  --query '{vm:id,imageReference:storageProfile.imageReference}' -o json
if ($LASTEXITCODE -ne 0) { throw 'Cannot confirm deployed image' }
```

### Release checklist

Keep one record per numeric candidate. A successful build, inventory or comparison
cannot establish AVD acceptance. Resolve material gaps and obtain release approval
before copying the tested artifact.

| Owner | Record |
| --- | --- |
| Build operator | Profile, template and run-output IDs, run times, log folder, configured and observed source, script revisions/checksums, validator results, inventory, comparison and exceptions |
| Build operator | Exact candidate ID, provisioning, completed regional replicas and distribution correlation |
| AVD tester | Host IDs, actual image IDs, boot, [registration and sign-in](../compute/README.md#registration-and-acceptance), reconnect and [FSLogix attach, persistence and isolation](fslogix.md#operational-validation) |
| Workload owner | Application launch, licensing, time-zone behavior, profile-specific features, updates, security, monitoring, performance and any exceptions |
| Release owner | Decision, approver, date, accepted scope, previous known-good version and available rollback capacity |
| Operator after copy | Production ID, source match, regional replicas, deployed batch and host IDs, validation outcome and retirement decision |

## Promote an approved image

Use a separate authorized identity with source read and production version read/write
permissions. Confirm the [production definition](../image-builder/README.md#deploy-the-galleries)
matches and the candidate has a completed replica in the version creation region.
Verify the target version number is unused. **Never overwrite an existing release.**

The following [gallery version copy](https://learn.microsoft.com/azure/virtual-machines/image-version)
uses the example production gallery and requests three ZRS replicas in each region.
Adapt the regions, storage and replica counts to supported capacity and deployment load.

```powershell
$prodSub = '<production-subscription-id>'
$prodGroup = 'rg-avd-gallery-prod-neu-001'
$prodGallery = 'gal_avd_prod_neu_001'
$release = ($candidateId -split '/')[-1]
$productionId = az sig image-version create --subscription $prodSub `
  --resource-group $prodGroup --gallery-name $prodGallery `
  --gallery-image-definition $definition --gallery-image-version $release `
  --image-version $candidateId --location northeurope `
  --replica-count 3 --storage-account-type Standard_ZRS `
  --target-regions northeurope=3=Standard_ZRS swedencentral=3=Standard_ZRS `
  --exclude-from-latest true --allow-replicated-location-deletion false `
  --query id -o tsv
if ($LASTEXITCODE -ne 0 -or !$productionId) { throw 'Production copy failed' }

az sig image-version show --ids $productionId --expand ReplicationStatus `
  --query '{id:id,source:storageProfile.source,state:provisioningState,publishing:publishingProfile,replication:replicationStatus}' -o json
if ($LASTEXITCODE -ne 0) { throw 'Cannot verify production copy' }
```

Confirm the ID belongs to the intended production subscription, gallery, definition
and version. Match the copy source to `$candidateId` using the returned source or
the retained copy request and operation record. Verify storage, replica counts
and `excludeFromLatest`. Wait for `Succeeded` and every required
regional replica to reach `Completed`. Repeat the read only. Preserve the copy
operation and approval record independently of tags. If the copy fails, inspect
the target version and replication before attempting another write.

## Deploy a replacement Compute batch

1. [Pause active Autoscale and settle power actions](core-redeployment.md#capacity-expansion-and-parallel-batches).
   Confirm rollback capacity and agree admission and drain controls before registration.
2. Prepare a [parallel Compute batch](../compute/README.md#advanced-parallel-batch)
   with a distinct stack, private file and nonoverlapping names. Set the variable
   read by **that file** to `$productionId`. The shipped [Production profile variables](../compute/README.md#image-selection)
   differ from the parallel batch example's override. For example, a file extending
   `prod-productivity.local.bicepparam` can set its own image using the parallel example's
   `AVD_PRODUCTIVITY_NEXT_IMAGE_VERSION_RESOURCE_ID`. Leave the old batch's variable intact.
   Verify the effective `sessionHosts.image.resourceId` and gallery read access.
3. Compare [Core outputs](../compute/README.md#corecompute-consistency) and use the
   [secure deployment procedure](../compute/README.md#secure-native-deployment-handoff).
   Keep the prior batch and its image unchanged. Increasing its count adds capacity
   on that batch's image.
4. Verify the actual production ID on each VM using the [VM query](#perform-avd-acceptance).
   Confirm registration, profiles, applications and operational health. Only then
   shift users, drain the previous hosts and wait for sign-out. Restore the approved
   Autoscale state through Core after acceptance.

## Rollback and retirement

- **Failed rollout.** Stop admission to the incoming hosts, protect active sessions
  and verify the previous batch can serve users before directing them back.
  Reconcile partial deployments and [retry the same stack](core-redeployment.md#failed-incoming-batch-and-retry)
  for a corrected deployment. Keep Autoscale paused until explicitly approved.
- **Previous batch unavailable.** Provision a separate batch from the retained
  known-good production version. Changing an existing VM's image input does not
  roll it back. Check application and profile compatibility before readmission.
- **Retire hosts.** Follow [owner-stack retirement](core-redeployment.md#rollback-and-explicit-retirement).
  Reducing `count` can delete VMs. Obtain separate [Personal desktop recovery approval](core-redeployment.md#personal-desktops)
  before changing assignments, protected items or recovery assets.
- **Retire versions.** Inventory every pool, batch, pending rollout, rebuild and
  recovery dependency across subscriptions. Retain the last known-good version
  and evidence through the rollback window. Obtain explicit deletion approval
  before removing inherited gallery locks. Restore protection on retained assets.
  The kit never prunes versions.

## Replace a template

For a changed source, customization or validator, deploy only the affected profile
with [fresh staging](../image-builder/README.md#staging-resource-groups). Reusing the
deployment name does not update the existing template in place. Record the new
template and staging IDs before switching operators to the new Run target.

- `autoBuild: true` can start a build for each new template. A
  [SourceImage trigger](https://learn.microsoft.com/azure/virtual-machines/image-builder-triggers-how-to)
  requires `rebuildOnNewSourceImage: true`, source `latest` and no fixed `imageVersion`.
  It reacts to source changes only. A fixed target requires a fresh version number
  and a replacement template for the next publication.
- Incremental deployments retain previous templates, locks and triggers. Old
  triggers can still build duplicates after the new profile disables them.
  Inspect every active template before scheduling runs.
- Preserve logs first. Retire obsolete triggers and templates only after approval.
  Template `CanNotDelete` locks also protect their triggers. Omitting a lock leaves
  existing protection in place. Restore locks after authorized maintenance and
  confirm staging cleanup with the group owner.

Regional replicas support deployment where replication completed. They do not
provide gallery metadata recovery or automatic [build failover](https://learn.microsoft.com/azure/reliability/reliability-image-builder).
Use an approved recovery gallery if required. Never substitute an unapproved candidate.
