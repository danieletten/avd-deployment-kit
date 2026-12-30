# Deploy Azure VM Image Builder

Deploy the galleries, deploy a build profile, then run its template. A successful
build publishes a candidate in the non-production gallery. After [AVD acceptance
and promotion](../docs/image-lifecycle.md#perform-avd-acceptance), a new
[Compute batch](../compute/README.md#image-selection) consumes the approved version.
Core has no build or image selection step.

| Deployment | Parameter example | Result |
| --- | --- | --- |
| [Gallery](gallery.bicep) | [Non-production](env/gallery-nonprod.bicepparam) | Candidate gallery and definitions in Sweden Central |
| [Gallery](gallery.bicep) | [Production](env/gallery-prod.bicepparam) | Separate release gallery and matching definitions in North Europe |
| [Builder](main.bicep) | [Productivity](env/dev-productivity.bicepparam) | Template for `avd-productivity` with Microsoft 365 Apps |
| [Builder](main.bicep) | [Engineering](env/dev-engineering.bicepparam) | Template for `avd-engineering` with the WSL feature |

Use the [customization guide](CUSTOMIZATIONS.md) for image content and the generated
[gallery](GALLERY-REFERENCE.md) and [builder](REFERENCE.md) references for fields and outputs.

## Prerequisites

Use regular **incremental subscription deployments** for both entrypoints. Reserve
one dedicated group per gallery and a third for the builder. Both profiles can share
the builder group. Keep staging separate. If an existing stack owns these resources,
stop and review ownership, denies and retention before changing declarations.
Removing managed resources can delete versions needed for recovery.

- Check AIB availability, provider registration, build VM quota, Marketplace SKU
  availability and replica storage support in the selected regions. Review
  [definition compatibility](../docs/image-lifecycle.md#image-compatibility) before creation.
- The deployer needs subscription and nested deployment rights, group and resource
  writes, lock management, identity creation and assignment, and permission to create
  the [custom role and assignments](modules/image-builder-distribution.bicep) in the
  non-production gallery group. Allow time for RBAC propagation.
- Each template identity can read gallery definitions, read/write versions and
  read/write/delete managed images in that group. Keep unrelated resources out.
  Give production writes to the release owner only. The build operator needs template
  read and Run permissions. [Log access](../docs/image-lifecycle.md#collect-build-logs)
  requires separate data-plane permissions.

## Deploy the galleries

Run from the repository root in PowerShell 7 with Azure CLI and Bicep. Select the
intended tenant. Make private copies beside the examples, for instance
`env/gallery-nonprod.local.bicepparam` and `env/dev-productivity.local.bicepparam` under
`image-builder/`. Review names and regions before submitting. Keep definition names
and identifiers aligned between stages.

```powershell
$buildSub = '<builder-subscription-id>'
az deployment sub create --subscription $buildSub --name avd-gallery-nonprod `
  --location swedencentral --parameters ./image-builder/env/gallery-nonprod.local.bicepparam `
  --query properties.outputs -o json
if ($LASTEXITCODE -ne 0) { throw 'Non-production gallery deployment failed' }
```

Record `galleryResourceId` and `imageDefinitionResourceIds`. The production gallery
can wait until promotion. Deploy it separately with the release owner's permissions.

```powershell
$prodSub = '<production-subscription-id>'
az deployment sub create --subscription $prodSub --name avd-gallery-prod `
  --location northeurope --parameters ./image-builder/env/gallery-prod.local.bicepparam `
  --query properties.outputs -o json
if ($LASTEXITCODE -ne 0) { throw 'Production gallery deployment failed' }
```

## Configure one build profile

In the chosen private builder file, replace `subscriptionId`, `galleryResourceGroup`
and `galleryName`. The resulting `nonProductionGalleryResourceId` must match the
gallery in the builder subscription tagged `imageStage=nonProduction`. Verify
`imageDefinitionName` exists. Review [customizations and validators](CUSTOMIZATIONS.md)
or the [convenience example and script effects](CUSTOMIZATIONS.md#convenience-mode).
Include the required deployment regions in `replicationRegions`. The builder
always adds its own region. The examples request `Standard_ZRS` in both regions.
Set production replica counts during [promotion](../docs/image-lifecycle.md#promote-an-approved-image).

To label versions, set `provenance.workload` and optionally a reviewed,
nonsecret `provenance.sourceRevision`. These replace the default artifact tags. The kit does
not infer a revision from Git.

### Staging resource groups

Choose one option per `imageBuilds` entry. Each **new template** needs fresh staging.
An unchanged template reuses its group on Run.

| Setting | Creation and retirement |
| --- | --- |
| `stagingResourceGroupNamePrefix` (examples) | AIB creates `<prefix>-<8-character suffix>` and deletes the group with the template. |
| Omit both properties | AIB manages an `IT_*` group. The staging ID output is empty. |
| Replace the prefix with `stagingResourceGroupResourceId` | Supply the full ID of an existing empty group in the template subscription and region. AIB cleans up temporary resources and leaves the group. |

For service-created groups, AIB supplies the initial identity grant. Leave
`generationId` unset for new deployments. Replaying a seed can select an already
associated group. A custom name does not guarantee required tags at policy evaluation.

For [pre-created staging](https://learn.microsoft.com/azure/virtual-machines/linux/image-builder-json#properties-stagingresourcegroup),
arrange policy and tags before submission. Leave AIB association tags untouched.
Allow temporary storage, disk creation and cleanup under effective policies and locks.
The deployer needs group read, nested deployment and role assignment writes because
the builder grants its identity Contributor on this group. With an existing VNet,
the platform must also grant the [Azure Image Builder service principal](https://learn.microsoft.com/azure/virtual-machines/linux/image-builder-troubleshoot#authorization-error-occurs-with-creating-a-disk)
Contributor on this staging group for Windows builds.

### Build network

Omit `buildNetwork` for service-managed networking. For an existing build subnet,
set `buildNetwork.subnetResourceId` and arrange VNet read and subnet join rights
for the template identity. For [isolated builds](https://learn.microsoft.com/azure/virtual-machines/security-isolated-image-builds-image-builder),
set `containerInstanceSubnetResourceId` to a separate ACI-delegated subnet in the
same VNet and omit `proxyVmSize`. Verify DNS, NSGs, routing and egress for Windows
servicing, script sources and installer downloads. The kit grants no network access.

## Deploy the template

**Redeploying creates a new timestamped template.** For unchanged content, skip to
[Run](#start-a-build). For a configuration change, review [template replacement](../docs/image-lifecycle.md#replace-a-template)
first. Deploy only the selected profile, with a separate deployment name per profile.

```powershell
$buildProfile = 'dev-productivity' # Or 'dev-engineering'
$deployment = "avd-image-builder-$buildProfile"
az deployment sub create --subscription $buildSub --name $deployment `
  --location swedencentral --parameters "./image-builder/env/$buildProfile.local.bicepparam" -o none
if ($LASTEXITCODE -ne 0) { throw 'Template deployment failed' }

$profiles = az deployment sub show --subscription $buildSub --name $deployment `
  --query properties.outputs.imageBuildProfiles.value -o json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or @($profiles).Count -ne 1 -or
    !$profiles.imageTemplateResourceId -or !$profiles.imageDefinitionResourceId) {
    throw 'Check the profile outputs'
}
$profiles
$templateId = $profiles.imageTemplateResourceId
$definition = $profiles.imageDefinitionName
$definitionId = $profiles.imageDefinitionResourceId
```

Save the actual template ID, definition ID, identity and staging group before reusing
the deployment name. Check that the selected profile and target gallery match.

## Start a build

Both examples disable automatic builds and triggers. For a repeat build, use the
recorded `$templateId`. Check for a running build and [preserve the previous
evidence](../docs/image-lifecycle.md#inspect-a-build) before starting another run.

```powershell
az resource show --ids $templateId --api-version 2024-02-01 `
  --query properties.lastRunStatus -o json
if ($LASTEXITCODE -ne 0) { throw 'Cannot read prior run status' }
```

After review, use the returned `runCommand` **or** the CLI command below, once.

```powershell
az image builder run --ids $templateId --no-wait
if ($LASTEXITCODE -ne 0) { throw 'Build request failed' }
az resource show --ids $templateId --api-version 2024-02-01 `
  --query properties.lastRunStatus -o json
if ($LASTEXITCODE -ne 0) { throw 'Cannot read build status' }
```

Confirm a new `startTime`. Follow [build status, troubleshooting and candidate validation](../docs/image-lifecycle.md#inspect-a-build)
before accepting a published version.
