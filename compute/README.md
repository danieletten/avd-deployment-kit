# Deploy a Compute batch

[Compute](main.bicep) deploys one subscription Deployment Stack per batch into the
existing Core Compute group. Each batch joins one Standard host pool. The stack name
identifies the batch. Reserve nonoverlapping host names even across subscriptions that
share a directory or Intune tenant.

## Configuration

Copy the [environment file](env) matching the deployed [Core profile](../infra/README.md#core-profiles)
to a private `*.local.bicepparam` beside it. Each file extends [base.bicepparam](env/base.bicepparam)
and deploys directly. Replace subscription, subnet and storage placeholders. Use the
[parameter reference](REFERENCE.md) and [session host types](types.bicep) for overrides.

| Profile | Initial hosts | Image |
| --- | --- | --- |
| [dev](env/dev.bicepparam) | One, zone 1 | Windows 11 multi-session Marketplace |
| [Development Productivity](env/dev-productivity.bicepparam), [Development Engineering](env/dev-engineering.bicepparam) | One, zone 1 | Non-production gallery version |
| [Production Productivity](env/prod-productivity.bicepparam), [Production Engineering](env/prod-engineering.bicepparam) | Two, zones 1 and 2 | Approved production gallery version |
| [ALZ Productivity](env/alz-productivity.bicepparam), [ALZ Engineering](env/alz-engineering.bicepparam) | Two, external network and monitoring | Marketplace |
| [brownfield](env/brownfield.bicepparam) | Two, external network and Intune enrollment | Marketplace |

### Image selection

Gallery files read `sessionHosts.image.resourceId` at compilation. Set the corresponding
variable to an exact `.../versions/Major.Minor.Build` ID. Verify approval, deployment
identity read access and replication in the workload region.

| Profile | Development | Production |
| --- | --- | --- |
| Productivity | `AVD_PRODUCTIVITY_IMAGE_VERSION_RESOURCE_ID` | `AVD_PRODUCTIVITY_PRODUCTION_IMAGE_VERSION_RESOURCE_ID` |
| Engineering | `AVD_ENGINEERING_IMAGE_VERSION_RESOURCE_ID` | `AVD_ENGINEERING_PRODUCTION_IMAGE_VERSION_RESOURCE_ID` |

For Marketplace, supply publisher, offer and SKU. Pin `version` before first deployment
if all hosts must match. With `latest`, additions may resolve to a newer build.
Verify quota, zonal capacity, image support for Trusted Launch, Secure Boot and vTPM,
and a running FSLogix service for managed profiles. The base selects `Standard_D4as_v5`,
a 128 GiB Premium LRS OS disk and `encryptionAtHost: false`. See [image compatibility](../docs/image-lifecycle.md#image-compatibility)
when changing the source or VM family.

### Core/Compute consistency

Use PowerShell 7.4 or later with `Az.Accounts`, `Az.Resources` (9.0.0 or later),
`Az.DesktopVirtualization` and Bicep on `PATH`. From the repository root, select the
target tenant and subscription. These examples use the Productivity development profile.
Substitute your stack and pool names throughout.

```powershell
$ErrorActionPreference = 'Stop'
$DebugPreference = 'SilentlyContinue'
$null = Connect-AzAccount -Tenant '<tenant-id>' -Subscription '<workload-subscription-id>'
(Get-AzSubscriptionDeploymentStack -Name 'avd-pdt-dev-swe').Outputs | ConvertTo-Json -Depth 5
```

Compare current successful Core outputs with the file before every deployment.
Bicep checks several shapes, regions and tags but cannot establish which stack owns
a resource or whether an empty input is intentional.

| Core output | Compute input |
| --- | --- |
| `hostPoolResourceId`, `resourceGroupComputeResourceId`, `sessionHostSubnetResourceId` | Same names, full IDs |
| `diskEncryptionSetResourceId`, `dataCollectionRuleResourceId` | Same names. Empty omits disk CMK or AMA and its association. Use a platform DCR only with owner approval. |
| `fslogixProfilesShareUncPath` | `profilesShareUncPath`. Empty skips [FSLogix bootstrap](../docs/fslogix.md#session-host-bootstrap). |
| `personalVmBackupRequired` | Copy the Boolean, including `false`. |
| `personalVmBackupPolicyResourceId` | Copy the Enhanced/V2 policy ID for required Personal protection. Keep `''` for Pooled even if Core returns a policy ID for a backup-enabled workload. |

- Stop on missing dependencies. Never clear a value to bypass validation. Pool,
  Compute group, DES, DCR and vault must be in the deployment subscription.
  The subnet can be cross-subscription with read and join access. Group, VNet,
  DES, DCR and vault must match `location`.
- Match `environment` and `identityProvider` to unambiguous tags on both pool and group.
  Reserve `avdHostPoolResourceId` in every casing. The exact pool ID must fit 256
  characters and the merged tags must fit the 50-tag limit.
- Check [join and storage prerequisites](../docs/fslogix.md#identity-and-authentication),
  RDP settings and login grants. For domain joins set `sessionHosts.domain.domainName`,
  `domainJoinUsername` and optionally `organizationalUnitPath`. For Entra join with
  `intuneEnrollment: true`, verify licensing, MDM scope and enrollment restrictions.

## Secure native deployment handoff

Before provisioning, review [admission controls](../docs/core-redeployment.md#control-admission).
New hosts in an entitled pool may immediately receive users. Strict isolation requires
a separate pilot pool. Check [stack permissions](../infra/README.md#prerequisites),
VM deployment rights, dependency access and permission to retrieve registration info.

### Registration key

In the same trusted PowerShell session, check only the expiry. A failed read is a
reason to stop. Reuse a key that covers the entire deployment. Keep
[Core pool updates](../docs/core-redeployment.md#independent-core-maintenance)
outside key issuance and registration windows.

```powershell
(Get-AzWvdRegistrationInfo -ResourceGroupName 'rg-avd-pdt-dev-swe-metadata' -HostPoolName 'vdpool-avd-pdt-dev-swe').ExpirationTime
```

**Creating a key replaces the shared pool key.** Coordinate with every concurrent
batch before issuing or rotating one. Only when needed, the authorized pool owner
can [generate a key](https://learn.microsoft.com/azure/virtual-desktop/add-session-hosts-host-pool?pivots=host-pool-standard#generate-a-registration-key)
for one hour to 27 days. Use the portal or `Az.DesktopVirtualization` **6.0.0 or later**
for creation. Older cmdlets can resubmit incomplete pool settings.

```powershell
$null = New-AzWvdRegistrationInfo -ResourceGroupName 'rg-avd-pdt-dev-swe-metadata' `
    -HostPoolName 'vdpool-avd-pdt-dev-swe' -ExpirationTime ([DateTime]::UtcNow.AddHours(8).ToString('o'))
```

### Deploy

Keep debug output and transcripts off. Never print the registration object or store
credentials in files, shell environment variables, literal arguments, logs or outputs.
Azure PowerShell passes secure overrides through the short-lived Bicep child process
environment. Run only on a trusted machine. The gallery ID is nonsecret.

For `ADDS`, `EntraIDKerberos` or `EntraDS`, add
`-domainJoinPassword (Read-Host 'Domain join password' -AsSecureString)` to the stack command.
Before confirming an update, compare the complete batch with its managed inventory.
Preserve the original name, location, exclusions and child scopes.
[Stop on unexpected ownership or deny settings](../docs/core-redeployment.md#ownership-and-stack-safety).

```powershell
$env:AVD_PRODUCTIVITY_IMAGE_VERSION_RESOURCE_ID = '<approved-gallery-image-version-resource-id>'
try {
    $registration = Get-AzWvdRegistrationInfo -ResourceGroupName 'rg-avd-pdt-dev-swe-metadata' `
        -HostPoolName 'vdpool-avd-pdt-dev-swe' -ErrorAction Stop
    if ([string]::IsNullOrWhiteSpace($registration.Token)) {
        throw 'No registration token returned for the selected host pool.'
    }
    $token = ConvertTo-SecureString $registration.Token -AsPlainText -Force
    $password = Read-Host 'Local administrator password' -AsSecureString
    New-AzSubscriptionDeploymentStack -Name 'avd-pdt-dev-swe-compute' -Location swedencentral `
        -TemplateParameterFile .\compute\env\dev-productivity.local.bicepparam `
        -DenySettingsMode DenyDelete -ActionOnUnmanage DeleteResources `
        -hostPoolRegistrationToken $token -localAdminPassword $password
} finally {
    $registration = $token = $password = $null
}
```

### Registration and acceptance

[HostPoolRegistration](modules/session-hosts.bicep) runs after the corresponding VM
module completes join, applicable FSLogix bootstrap and monitoring work. Only `EntraID`
sets `AadJoin`. DSC passes the token in protected settings. Keep verbose MSI logging
off to avoid token disclosure. Treat `sessionHosts.agent.modulesUrl` as privileged code.

With `sessionHosts.agent.useAgentDownloadEndpoint: true`, the pinned package tries
the broker download endpoint first and can fall back to its
bundled agent. Verify [outbound access](../docs/architecture.md#outbound-connectivity),
guest logs, installed versions, AVD availability and [profile attachment](../docs/fslogix.md#operational-validation).
Healthy registrations can skip installation. Registered hosts use machine certificates.
See [expired registration recovery](../docs/session-host-maintenance.md#recovery-of-expired-registration).

## Scale out

[Pause active Autoscale](../docs/core-redeployment.md#capacity-expansion-and-parallel-batches)
and let operations settle. Keep existing hosts running with healthy guest agents because
extensions are resubmitted. Increase **only** `sessionHosts.count` (1–100), verify the
key and repeat [Deploy](#deploy) with the same stack, file and administrator password.
Do not rely on redeployment to rotate passwords. New hosts take consecutive indices
in the reserved range. Keep prefix, start index, zones and image fixed.

## Advanced: parallel batch

For another image or independent rollback, create a separate private file, for example
`env/dev-productivity-batch2.local.bicepparam`. Reserve its range before either batch grows.

```bicep
using '../main.bicep'
extends 'dev-productivity.local.bicepparam'

param sessionHosts = {
  ...base.sessionHosts
  count: 1
  vmStartIndex: 100
  image: {
    resourceId: readEnvironmentVariable('AVD_PRODUCTIVITY_NEXT_IMAGE_VERSION_RESOURCE_ID', '')
  }
}
```

Set that variable, change `-Name` to a distinct stack such as `avd-pdt-dev-swe-compute-batch2`
and point `-TemplateParameterFile` at the new file. Review inherited changes for both
batches. `namePrefix` allows 12 characters. Check the final `prefix-index` (at least
two index digits) fits 15 characters through `vmStartIndex + count - 1`. Never upgrade
an existing batch's image in place. Keep the prior batch until acceptance.

## Scale in and retirement

**Reducing `count` deletes the highest-numbered omitted VMs under `DeleteResources`.**
Disks, NICs, extensions, associations and protected items are at risk even with
`DenyDelete`. Get approval, pause Autoscale, drain and wait for sign-out before
[retirement](../docs/core-redeployment.md#rollback-and-explicit-retirement).
Reconcile broker and device records. Personal desktops require a separate
[recovery decision](../docs/core-redeployment.md#personal-desktops).

A failure can leave partial hosts. Reconcile all inventories, correct the cause and
[retry the same stack and file](../docs/core-redeployment.md#failed-incoming-batch-and-retry)
with a valid key. Never reuse failed VM names in another stack.
