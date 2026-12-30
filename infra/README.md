# Configure and deploy Core

[Core](main.bicep) deploys the shared infrastructure for one AVD workload as a
subscription Deployment Stack. For a first standalone deployment with one host,
follow the [Quickstart](../docs/quickstart.md). For individual fields, constraints
and outputs, use the [generated configuration reference](REFERENCE.md) and
[shared types](types.bicep). The profiles below override several template defaults.

## Quick deploy

Run from the repository root in PowerShell with Azure CLI authenticated to the
intended tenant. These commands use the Productivity development profile in Sweden Central.
Replace the subscription, stack name, file and operation region for your workload.

1. Check [permissions](#prerequisites) and choose a [profile](#core-profiles).
   Configure a [private copy](#parameter-inheritance-and-local-overrides), set the
   [compilation-time inputs](#compilation-time-inputs) and confirm [names](#resource-groups-and-names).
   The Productivity development profile requires an external subscription Autoscale grant.
2. For a new stack, confirm the name is unused and limit desktop access to pilots.
   For an update, [check the existing inventory and settings](../docs/core-redeployment.md#check-existing-core-ownership)
   before preview. Use the complete accepted configuration, including the current
   Autoscale activation decision.

```powershell
az deployment sub what-if --subscription '<subscription-id>' --location swedencentral `
  --name avd-pdt-dev-swe --parameters .\infra\env\dev-productivity.local.bicepparam
```

Stop on errors, unexpected changes or uncertain ownership. **ARM what-if omits
stack-unmanage deletions.** Never apply shared-only Core to a
[VM-owning stack](../docs/core-redeployment.md#legacy-vm-owning-core-stacks).
Omitted resources can be deleted, including VMs, storage, keys and role assignments.
If Core owns App Attach resources or protection, stop for a separate
ownership and recovery review.

Deploy the same reviewed inputs. The command creates or updates the named stack.
For updates, retain the exact approved exclusions and child scopes. Stop if the
existing deny or unmanage mode differs.

```powershell
az stack sub create --subscription '<subscription-id>' --location swedencentral `
  --name avd-pdt-dev-swe --parameters .\infra\env\dev-productivity.local.bicepparam `
  --deny-settings-mode denyDelete --action-on-unmanage deleteResources
```

The file's `using` selects the template. `--location` sets the operation region only.
Wait for successful provisioning, verify effective permissions and complete
[profile access setup](../docs/fslogix.md). Hand off the [Core outputs](REFERENCE.md#outputs)
to the [matching Compute batch](../compute/README.md#corecompute-consistency).

## Prerequisites

- Azure CLI 2.75.0 or later with Bicep CLI 0.44.1 or later for `extends`.
  Confirm the Bicep version used by Azure CLI. See [local compilation](../CONTRIBUTING.md#local-compilation-checks)
  for credential-free checks.
- Subscription deployment and stack permissions, write access to selected resources,
  `Microsoft.Authorization/roleAssignments/write` at each assignment scope and
  `Microsoft.Resources/deploymentStacks/manageDenySetting/action`. General Owner
  excludes the latter. See [Deployment Stack roles](https://learn.microsoft.com/azure/azure-resource-manager/bicep/deployment-stacks#built-in-roles).
  Verify update and deletion rights separately before changing managed inventory.
- Read and join permissions on external subnets and DNS zones where applicable,
  permissions to use external identities and monitoring destinations, and the
  [power role preassignments](../docs/architecture.md#power-management) for your profile.
- Confirm provider registrations, Azure Policy, regional service and SKU availability,
  quota, nonoverlapping address space and [egress](../docs/architecture.md#outbound-connectivity).
  Follow the [AVD Private Link registration requirements](https://learn.microsoft.com/azure/virtual-desktop/private-link-setup#enable-private-link-with-azure-virtual-desktop-on-a-subscription).

## Core profiles

All examples use `EntraID`, a Standard pooled host pool, Start VM on Connect
and a scaling plan with its association initially disabled. The table shows
**subscription role ownership** separately from network ownership.

| Parameter file | `deploymentMode.mode` | VNet | Autoscale role | Example stack name |
| --- | --- | --- | --- | --- |
| [dev](env/dev.bicepparam) | `standalone` | `10.10.0.0/23` | Core | `avd-dev-swe-001` |
| [Development Productivity](env/dev-productivity.bicepparam) | `alzIntegrated` | `10.12.0.0/23` | External | `avd-pdt-dev-swe` |
| [Development Engineering](env/dev-engineering.bicepparam) | `alzIntegrated` | `10.14.0.0/23` | External | `avd-eng-dev-swe` |
| [Production Productivity](env/prod-productivity.bicepparam) | `standalone` | `10.20.0.0/23` | External | `avd-pdt-prod-swe` |
| [Production Engineering](env/prod-engineering.bicepparam) | `standalone` | `10.22.0.0/23` | External | `avd-eng-prod-swe` |
| [ALZ Productivity](env/alz-productivity.bicepparam) | `alzIntegrated` | Existing Productivity spoke | External | `avd-pdt-prod-weu` |
| [ALZ Engineering](env/alz-engineering.bicepparam) | `alzIntegrated` | Existing Engineering spoke | External | `avd-eng-prod-weu` |
| [brownfield](env/brownfield.bicepparam) | `standalone` | Existing subnet | Core | `avd-prod-swe-001` |

All use North Europe for AVD metadata. The workload runs in Sweden Central except
`alz-*`, which uses West Europe. The `alz-*` and `brownfield` files use the `prod`
environment tag but omit backup and do not require a users group. Review those
decisions explicitly. See [Private DNS ownership](#private-dns-ownership) for each
profile's DNS mode.

In standalone, `deploymentMode.standaloneAutoscaleRbacOwnership` defaults to
`stackManaged`. Use `externallyManaged` with a preassigned subscription role in
shared environments. ALZ always requires external ownership.

### Parameter inheritance and local overrides

Copy the selected file next to the original. Check the ignore rule and avoid
overwriting an existing private copy.

```powershell
git check-ignore --quiet -- infra/env/dev-productivity.local.bicepparam
if ($LASTEXITCODE -ne 0) { throw 'Check the local parameter ignore rule.' }
if (Test-Path .\infra\env\dev-productivity.local.bicepparam) { throw 'Local copy already exists.' }
Copy-Item .\infra\env\dev-productivity.bicepparam .\infra\env\dev-productivity.local.bicepparam
```

[base.bicepparam](env/base.bicepparam) defines common settings. The
[development](env/dev-base.bicepparam), [production](env/prod-base.bicepparam) and
[ALZ](env/alz-base.bicepparam) bases specialize them. These files use `using none`.
Deploy the leaf file that selects `../main.bicep`. Brownfield is self-contained.

Keep names and addresses in the leaf. Child variables cannot rebind inherited
expressions. Use `...base.<parameter>` to preserve inherited fields and keep the
objects you spread free of variable references. Replacing an array replaces the
entire inherited list. Review inherited changes before reusing a local copy.

### Compilation-time inputs

`readEnvironmentVariable()` runs during each compilation. Set the same nonsecret IDs
in the process running preview and deployment. Empty fallbacks permit offline builds.

| Variable | Required value |
| --- | --- |
| `AVD_SERVICE_PRINCIPAL_OBJECT_ID` | Tenant object ID of Azure Virtual Desktop for all examples, even if the power grant is external or the association is disabled. Find the enterprise application by app ID `9cdead84-a844-4324-93f2-b2e6bb768d07`. |
| `AVD_USERS_GROUP_OBJECT_ID` | Required by `prod-*` through `rbac.requireUsersGroup`. Start with a pilot-only security group. |

```powershell
$env:AVD_SERVICE_PRINCIPAL_OBJECT_ID = '<tenant-avd-service-principal-object-id>'
$env:AVD_USERS_GROUP_OBJECT_ID = '<pilot-group-object-id>' # prod-* only
```

Other Core examples leave `rbac.avdUsersGroupObjectId` empty and skip user grants.
For Productivity development, add this block to the private leaf. In brownfield, edit the
existing `rbac` object directly.

```bicep
param rbac = {
  ...base.rbac
  avdUsersGroupObjectId: '<pilot-group-object-id>'
}
```

Check [assignment scopes](../docs/architecture.md#user-access) before expanding group
membership. [Image version IDs](../compute/README.md#image-selection) and secure
registration credentials belong to Compute.

## Resource groups and names

Set the flat group parameters even when a conditional destination is unused.
Use workload-owned names only. Reusing an existing group can update tags and bring
it under stack management. Its immutable location must match the declaration.

| Input | When Core declares the group |
| --- | --- |
| `resourceGroupAvd`, `resourceGroupCompute` | Always, in `location` |
| `resourceGroupAvdMetadata` | Required and distinct when `avdMetadataLocation` differs from `location`. Otherwise omit it or leave it empty. |
| `resourceGroupStorage` | `storage.deployFslogix` is true |
| `resourceGroupNetwork` | Core creates a VNet or private DNS zones |

Use `<workload>-<profile>-<env>-<region>` for the stack and major resource stem,
and `rg-<stem>-<function>` for groups. Keep `profile` to 1–3 lowercase letters.
The examples use `pdt` for Productivity and `eng` for Engineering.
The profiled metadata group also uses the workload region token. Unprofiled examples
retain `instance`. Set `tags.environment` consistently with Compute's `environment`.

Replace `namingSeed` with a stable customer or subscription identifier. The profiled
files derive `globalNameToken` with `take(uniqueString(namingSeed, workload, profile, env, region), 8)`.
Check global availability and length. Storage names allow 3–24 lowercase letters and
digits. Vault names allow 3–24 letters, digits and hyphens and must start with a letter.

Supply names in the owning configuration object for each enabled feature. Keep
private endpoint names explicit to avoid index changes when adding endpoints.
Deployment mode does not disambiguate names. A different seed changes global names
only. A different stack name cannot transfer ownership or migrate profiles and keys.

## Networking and private DNS

With `network.deployVirtualNetwork: true`, set `vnetName`, `addressPrefixes`,
`sessionHostSubnet` and `networkSecurityGroupName`. For `privateEndpointSubnet`,
provide a distinct `privateEndpointNetworkSecurityGroupName`. Both NSGs start with
default rules. Check existing associations before updating a VNet. Replacing a
policy-managed NSG association can remove required controls.

With an existing network, set `deployVirtualNetwork: false` and provide full IDs for
`network.existingSessionHostSubnetResourceId` and `privateLink.privateEndpointSubnetResourceId`.
Check capacity, routes and DNS from the workload VNet. `dependencyOverrides[].resourceId`
alone does not connect a resource.

### Private DNS ownership

Set the required `privateDns` parameter explicitly. All three modes work with a new
or existing VNet, independently of `deploymentMode`.

| `privateDns.mode` | Zones and VNet links | Endpoint zone groups | Shipped profiles |
| --- | --- | --- | --- |
| `managed` | Core creates only the required workload zones and links the private endpoint VNet. | Core registers in its zones. | `dev`, `dev-productivity`, `dev-engineering`, `prod-productivity`, `prod-engineering` |
| `existing` | The zone owner provides the zones, links and forwarding. Core does not manage them. | Core registers in the supplied zones. | `brownfield` |
| `policy` | The platform provides zones, links and forwarding. | Azure Policy registers the endpoints; Core submits no associations. | `alz-productivity`, `alz-engineering` |

```bicep
param privateDns = {
  mode: 'managed'
}
```

```bicep
param privateDns = {
  mode: 'existing'
  zoneResourceIds: {
    file: '<full Azure Files private DNS zone resource ID>'
    vault: '<full Key Vault private DNS zone resource ID>'
    wvd: '<full AVD private DNS zone resource ID>'
  }
}
```

```bicep
param privateDns = {
  mode: 'policy'
}
```

In `existing` mode, supply only the IDs needed by your endpoints: `file` for
`privatelink.file.<Azure environment storage suffix>`, `vault` for
`privatelink.vaultcore.azure.net` and `wvd` for `privatelink.wvd.microsoft.com`
(shared by host pool connection and workspace feed). Existing zones can be in
another resource group or subscription where Azure supports the association and the
deployer can write the endpoint zone group and has `Microsoft.Network/privateDnsZones/join/action`
on the selected zones. Do not use `managed` to redeclare platform zones.

In `policy` mode, omit zone IDs and verify the policy assignments, permissions and
remediation with the platform team. Avoid competing zone group writes, and verify
resolution from the actual consumers in every mode. Replace all angle-bracket
placeholders in zone and endpoint subnet IDs before deployment.

### Private access

The profiles enable `privateLink.enabled` and `hostPoolConnection` with
`hostPoolPublicNetworkAccess: 'EnabledForClientsOnly'`. Workspace access remains public.

| Public access setting | Required endpoint with `privateLink.enabled: true` |
| --- | --- |
| `hostPoolPublicNetworkAccess` set to `Disabled`, `EnabledForClientsOnly` or `EnabledForSessionHostsOnly` | `hostPoolConnection: true` (default) |
| `workspacePublicNetworkAccess: 'Disabled'` | `workspaceFeed: true` (default false) |

Core rejects these restrictions when Private Link or the required endpoint is off.
Both access settings default to `Enabled`. Each endpoint needs a usable subnet.

A workload vault defaults to a private endpoint even when AVD Private Link is off.
Setting `privateLink.keyVault: false` enables public vault access regardless of
`keyVaultPublicNetworkAccess`. Keep `storage.allowPublicNetworkAccess: false` for
[private profiles](../docs/fslogix.md#private-connectivity). For fully private client
access, arrange [platform-owned global discovery](../docs/architecture.md#private-endpoints-and-dns)
before restricting client access.

## Host pool and scaling

- Set `managementPlane.workspaceName`, `hostPoolName`, `desktopApplicationGroupName`
  and `workspaceFriendlyName`. The examples start with BreadthFirst balancing and
  eight sessions per host, six for `prod-*`. Review `customRdpProperty` when changing
  identity. The Entra examples use `enablerdsaadauth:i:1`. Check the resulting value
  when overriding `identityProvider` because profiled leaves use `base.identityProvider`.
- Keep `deployScalingPlan: true`, a `scalingPlanName` and `scalingPlanEnabled: false`
  for a new pooled workload. [Activate after acceptance](../docs/core-redeployment.md#accept-hosts-and-activate-autoscale)
  and persist the approved value. To pause Autoscale without removing the plan or
  its applicable RBAC, set `scalingPlanEnabled: false` and keep `deployScalingPlan: true`.
  Disabling deployment can remove managed resources and is not a safe temporary pause.
- Omitting `scalingPlanSchedules` selects the [built-in pooled schedules](modules/scaling-plan.bicep).
  Nonempty custom lists replace them; an explicit empty list is rejected when
  `deployScalingPlan` is true. See [session-host maintenance](../docs/session-host-maintenance.md)
  for `agentUpdate`, exclusion tags and the Sunday schedules.
- The kit deploys Pooled Autoscale only. For Personal, set `hostPoolType: 'Personal'`,
  choose `Automatic` or `Direct` for `personalDesktopAssignmentType`, and explicitly
  set `deployScalingPlan: false`. Inherited Pooled schedules are then ignored.
  Start VM on Connect remains available. The module forces Persistent balancing.
  Review VM protection separately.

## Encryption and backup

`encryption.enabled` defaults to true. Name the disk encryption set and, for an owned
vault, the vault and dedicated disk identity. Managed profiles also use CMK by default
and need `storage.encryptionIdentityName`. Decide vault retention before creation.

To use external CMKs, select `{ dependency: 'keyVault', action: 'reference' }` in
`deploymentMode.dependencyOverrides`. Set `platformReferences.existingKeyVaultResourceId`
and supply versionless ARM key IDs and pre-authorized user-assigned identity IDs in
`existingKeyResourceIds` and `existingEncryptionIdentityResourceIds` for `disk` and,
when encrypted, `fslogix`. Use `existingKeyResourceId` only for a single active purpose.
Confirm each key belongs to that vault and meets the [access requirements](../docs/architecture.md#encryption-and-key-ownership).

Only `prod-*` enables `backup.enabled`. Set `vaultName`, redundancy and the `vm` and
`fileShare` schedules when enabling backup. `protectFslogix` requires managed storage.
`protectSessionHosts` applies only to Personal pools and is false in `prod-*`.
Check [recovery limits](../docs/architecture.md#backup-and-recovery) before changing protection.

## Monitoring configuration

Set `monitoring.deployLogAnalytics` and `workspaceName` for a new workspace, or set
the flag to false and use `monitoring.existingLogAnalyticsWorkspaceResourceId` for
an existing destination. `deployDiagnosticSettings` defaults on in standalone and
off in ALZ. `deployDataCollectionRule` defaults on when a workspace is available.
Either collection path requires a workspace. A Core DCR also needs `dataCollectionRuleName`
and a destination in `location`.

Development and `prod-*` enable both paths with a new workspace (30 and 90 days
respectively). Brownfield enables both with an existing workspace. The `alz-*` files
disable all three flags and supply no workspace ID. Verify [external collection and ingestion](../docs/monitoring-foundation.md)
before admitting users.
