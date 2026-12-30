# Quickstart: Deploy one Azure Virtual Desktop session host

Deploy a new standalone development environment in Azure Public. You'll use the
[`infra/env/dev.bicepparam`](../infra/env/dev.bicepparam) and
[`compute/env/dev.bicepparam`](../compute/env/dev.bicepparam) examples to create a Standard
pooled host pool and one Microsoft Entra ID-joined Windows 11 Enterprise multi-session
Marketplace VM. You don't need a custom image, Image Builder, or App Attach.

## 1. Check prerequisites

- **Tools:** Git, PowerShell 7.4 or later, Azure CLI 2.75.0 or later, and Bicep CLI 0.44.1
  or later. Azure PowerShell needs Bicep on `PATH`, plus `Az.Accounts`, `Az.Resources`
  (9.0.0 or later), and `Az.DesktopVirtualization` (6.0.0 or later for key creation).
- **Azure permissions:** Use a dedicated, non-production subscription. Your deployment
  identity needs subscription-scoped Deployment Stack and resource deployment permissions,
  `Microsoft.Resources/deploymentStacks/manageDenySetting/action`, and
  `Microsoft.Authorization/roleAssignments/write` at the scopes this profile manages.
  General Owner does not include the deny-setting action; see
  [Core prerequisites](../infra/README.md#prerequisites).
  Confirm no other workload owns or depends on the
  [subscription-level AVD power role assignment](architecture.md#power-management).
  Verify provider registration
  for the services in the preview; [re-register `Microsoft.DesktopVirtualization` for Private Link](https://learn.microsoft.com/azure/virtual-desktop/private-link-setup#enable-private-link-with-azure-virtual-desktop-on-a-subscription).
  You also need authorized Entra and storage administrators for the manual steps below.
- **Capacity and licensing:** Check regional total and D-family vCPU quota and capacity
  for one `Standard_D4as_v5` VM (four vCPUs) in Sweden Central, zone 1, plus Azure Policy
  and Marketplace restrictions. Core places AVD metadata in North Europe. Use two
  same-tenant cloud-only pilot users with [eligible AVD licences](https://learn.microsoft.com/azure/virtual-desktop/licensing)
  and [FSLogix entitlement](https://learn.microsoft.com/fslogix/overview-prerequisites).
- **Connectivity:** The pilot clients use [Windows App](https://learn.microsoft.com/windows-app/get-started-connect-devices-desktops-apps)
  and can use public AVD endpoints. The VM uses the private host-pool connection endpoint
  and needs DNS, SMB TCP 445 to private Azure Files, and outbound access to
  [required AVD endpoints](https://learn.microsoft.com/azure/virtual-desktop/required-fqdn-endpoint),
  Entra/Kerberos, Azure Monitor, and Windows activation/updates. Plan approved outbound
  connectivity and a network path for the storage administrator. Core creates the VNet
  and private endpoints, not a NAT gateway or firewall. Do not rely on
  [implicit default outbound access](https://learn.microsoft.com/azure/virtual-network/ip-services/default-outbound-access)
  or open inbound RDP.
- **Cost:** Estimate VM compute, disks, provisioned Azure Files capacity, Private Link,
  Key Vault, Log Analytics, and any separately provisioned egress in the
  [Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/).
  Autoscale is initially disabled. Deallocation stops VM compute charges, not all charges.

## 2. Clone and make local copies

Clone this repository and open a PowerShell session in its root directory.
Run all remaining examples from that directory in the same session.
Keep the copies in their original directories so Bicep can resolve `using` and `extends`.
The repository ignores `*.local.bicepparam` files. If either ignore check fails, stop
before copying and use an up-to-date clone. The commands overwrite existing local
copies. Preserve any private changes first and keep personalized files out of Git.

```powershell
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$DebugPreference = 'SilentlyContinue'

$coreParams = '.\infra\env\dev.local.bicepparam'
$computeParams = '.\compute\env\dev.local.bicepparam'
git check-ignore --quiet -- $coreParams
git check-ignore --quiet -- $computeParams
Copy-Item .\infra\env\dev.bicepparam $coreParams
Copy-Item .\compute\env\dev.bicepparam $computeParams
```

## 3. Configure Core and check the Marketplace image

In the Core copy, replace `namingSeed` with your subscription ID (or another stable
customer seed). Keep `001` if these names are unused. If you change the instance or name
inputs, reserve matching distinct stack names and a nonoverlapping Compute VM name prefix.
Check the generated storage account and Key Vault names for global availability and
use a nonoverlapping VNet address range if connecting it to other networks.

Create a dedicated Entra security group containing only the two licensed pilot users.
Add this block to the Core copy, replacing the placeholder with the group's **object ID**.
It preserves the inherited service principal setting and limits the desktop, VM login,
and profile share grants to your pilot group.

```bicep
param rbac = {
  ...base.rbac
  avdUsersGroupObjectId: '<pilot-security-group-object-id>'
}
```

Replace the tenant and subscription placeholders below. Look up the **Azure Virtual
Desktop** enterprise application's object ID in that tenant; the public application ID
in the lookup is not the value Bicep uses. If the lookup fails, have the tenant
administrator confirm the enterprise application before proceeding. The environment
variable is a nonsecret compile-time input required even while Autoscale is disabled.

```powershell
$tenantId = '<tenant-id>'
$subscriptionId = '<workload-subscription-id>'
$location = 'swedencentral'
$coreStack = 'avd-dev-swe-001'
$computeStack = 'avd-dev-swe-001-compute'
$avdAppId = '9cdead84-a844-4324-93f2-b2e6bb768d07'

az login --tenant $tenantId --output none
az account set --subscription $subscriptionId
$env:AVD_SERVICE_PRINCIPAL_OBJECT_ID = az ad sp show --id $avdAppId --query id --output tsv
if (-not $env:AVD_SERVICE_PRINCIPAL_OBJECT_ID) {
    throw 'The target tenant did not return an Azure Virtual Desktop service principal object ID.'
}

az vm image show --subscription $subscriptionId --location $location `
  --urn 'microsoftwindowsdesktop:windows-11:win11-26h2-avd:latest'
```

Stop if either lookup fails or returns no usable result. Confirm that the exact image
resolves in your subscription and region, is compatible with Trusted Launch, and meets
the [OS and patch requirements for cloud-only Kerberos](https://learn.microsoft.com/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable#operating-system-and-domain-prerequisites).
Microsoft includes FSLogix in Windows multi-session Marketplace images, but the
kit doesn't install it: check the selected version against
[Microsoft's FSLogix guidance](https://learn.microsoft.com/fslogix/overview-faq#installation).
If the exact SKU is unavailable, stop and explicitly review a supported Windows 11
multi-session Marketplace image before changing your local Compute copy. Do not disable
Trusted Launch or FSLogix to get past a deployment error.

## 4. Preview and deploy Core

Confirm both stack names are unused with the list command. This is a new deployment,
not an update to an existing stack. Keep the scaling plan deployed with its association
disabled until workload acceptance.

```powershell
az stack sub list --subscription $subscriptionId --query '[].name' --output table
az deployment sub what-if --subscription $subscriptionId --location $location `
  --name $coreStack --parameters $coreParams
```

Stop on an error, a name collision, or any unexpected change. What-if does not preview
deletions caused by stack unmanage. When the expected new resources are the only changes,
deploy the same Core copy:

```powershell
az stack sub create --subscription $subscriptionId --location $location `
  --name $coreStack --parameters $coreParams `
  --deny-settings-mode denyDelete --action-on-unmanage deleteResources
```

Here `--location` is the stack operation location; it doesn't override either region
configured in Bicep. Wait for successful provisioning before continuing.

## 5. Finish identity, storage, and network setup

1. **Desktop sign-in:** The example enables Entra authentication in the pool's RDP
   properties. Have the Entra administrator configure
   [Windows Cloud Login for AVD single sign-on](https://learn.microsoft.com/azure/virtual-desktop/configure-single-sign-on)
   and review Conditional Access for the pilot. Verify both pilot users have the desktop
   application group and VM login grants through the pilot group.
2. **Azure Files authentication.** Complete the [manual Entra Kerberos setup](fslogix.md#manual-entra-kerberos-setup)
   for the Core storage account, including consent, cloud-group SIDs, Private Link
   identifiers and Conditional Access review. Keep MFA for AVD sign-in.
3. **Profile share access.** Verify the pilot group has Storage File Data SMB Share
   Contributor on the `profiles` share and keep
   default share permission at `None`. Have a storage administrator apply the
   [root ACLs for cloud-only users](fslogix.md#directory-and-file-isolation).
4. **Connectivity:** Ensure the host subnet's approved outbound path is in place
   before deploying Compute. Validate private DNS and reachability from the VNet,
   including the normal Azure Files hostname resolving to its private IP. Allow time
   for Entra and Azure RBAC grants to propagate before testing.

## 6. Copy the Core outputs into Compute

Connect Azure PowerShell to the same tenant and subscription, independently of Azure CLI:

```powershell
$null = Connect-AzAccount -Tenant $tenantId -Subscription $subscriptionId
$coreOutputs = (Get-AzSubscriptionDeploymentStack -Name $coreStack).Outputs
$coreOutputs | ConvertTo-Json -Depth 5
```

These are nonsecret outputs. In the Compute copy, replace the `subscriptionId`
placeholder and verify the resulting IDs against the table below. If you use literal
IDs from the outputs instead of the shipped expressions, remove the now-unused
`subscriptionId` variable. Replace the placeholder UNC with the exact output;
when typing it into Bicep, escape each backslash (`'\\\\account.file.core.windows.net\\profiles'`).

| Core output | Compute parameter |
| --- | --- |
| `hostPoolResourceId`, `resourceGroupComputeResourceId`, `sessionHostSubnetResourceId` | Same names |
| `diskEncryptionSetResourceId`, `dataCollectionRuleResourceId` | Same names |
| `fslogixProfilesShareUncPath` | `profilesShareUncPath` |
| `personalVmBackupRequired`, `personalVmBackupPolicyResourceId` | Confirm `false` and empty for this pooled scenario; keep the Compute defaults. |

Do not clear the share, encryption, or monitoring values to bypass an error. Keep
`EntraID`, environment `dev`, Sweden Central, and the one-host configuration. If an
expected output is missing or doesn't match, resolve it before deploying.

## 7. Register and deploy Compute

Read the metadata resource group and host pool name from `hostPoolResourceId`.
The values below match the unrenamed Core example; update them if you changed names.
This prints only the current registration key's expiry time.

```powershell
$metadataGroup = 'rg-avd-metadata-dev-neu-001'
$hostPool = 'vdpool-avd-dev-swe-001'
(Get-AzWvdRegistrationInfo -SubscriptionId $subscriptionId `
  -ResourceGroupName $metadataGroup -HostPoolName $hostPool).ExpirationTime
```

Reuse a key that will remain valid through deployment. **Only if no usable key exists**,
coordinate with anyone else deploying to the pool before creating one: it replaces the
existing key. Do not interpret a failed lookup as an absent key.

```powershell
$null = New-AzWvdRegistrationInfo -SubscriptionId $subscriptionId `
  -ResourceGroupName $metadataGroup -HostPoolName $hostPool `
  -ExpirationTime ([DateTime]::UtcNow.AddHours(8).ToString('o'))
```

Use the [native Compute handoff](../compute/README.md#secure-native-deployment-handoff).
Run on a trusted workstation with debug logging off. Do not print the registration
object or put the token or local administrator password in a file, an environment
variable, or a literal command argument. Enter the password only at the secure prompt.

```powershell
try {
    $registration = Get-AzWvdRegistrationInfo -SubscriptionId $subscriptionId `
      -ResourceGroupName $metadataGroup -HostPoolName $hostPool
    if ([string]::IsNullOrWhiteSpace($registration.Token)) {
        throw 'No registration token returned for the selected host pool.'
    }

    $token = ConvertTo-SecureString $registration.Token -AsPlainText -Force
    $password = Read-Host 'Local administrator password' -AsSecureString
    New-AzSubscriptionDeploymentStack -Name $computeStack -Location $location `
      -TemplateParameterFile $computeParams `
      -DenySettingsMode DenyDelete -ActionOnUnmanage DeleteResources `
      -hostPoolRegistrationToken $token -localAdminPassword $password
} finally {
    $registration = $token = $password = $null
}
```

## 8. Verify the desktop

1. In the Azure portal, verify the VM and its Entra join, `FSLogixBootstrap`, and
   `HostPoolRegistration` extensions succeeded. In the host pool's **Session hosts**,
   expect one available host that accepts new sessions. Keep entitlement pilot-only.
   If FSLogix Apps (`frxsvc`) is missing or stopped, bootstrap fails before registration;
   investigate the image or service, not the share setting.
2. As a normal pilot user, subscribe to **AVD Workspace (Dev)** in Windows App and open
   its desktop. Confirm the Azure Files Kerberos ticket and profile attachment, not
   just a successful logon. Follow the [FSLogix runtime checks](fslogix.md#operational-validation):
   create a test file in the user's profile, sign out completely, and confirm the same
   VHDX reattaches and the file is still there at the next sign-in. Verify a second pilot
   user cannot read or modify the first user's container.
3. In the Core Log Analytics workspace, verify fresh VM `Heartbeat`, `Perf` and `Event`
   data and AVD connection records after the test session. If data is missing, verify
   the Azure Monitor Agent, DCR association, and diagnostic settings, and allow for
   ingestion delay. See [monitoring acceptance](monitoring-foundation.md#azure-runtime-acceptance).

## 9. Clean up safely

If you're finished, get approval to delete the pilot. Confirm the tenant and subscription,
inspect both stacks with `az stack sub show --subscription $subscriptionId --name <stack-name>`,
and check their managed resources and deny/unmanage settings. Stop on an ownership mismatch
or failed read. If Autoscale was enabled later, pause it and let in-flight actions settle
before draining the host. Wait for users to sign out and preserve any data you need;
this profile does not deploy backup.

Delete the Compute stack **first**, with the native confirmation intact:

```powershell
az stack sub delete --subscription $subscriptionId --name $computeStack `
  --action-on-unmanage deleteResources
```

Verify deletion and reconcile any remaining session-host registration, Entra device
record, or unmanaged VM, disk, or NIC. Only delete Core when no batch, App Attach
deployment, retained recovery asset, or other workload depends on Core resources or
its subscription-level grant. Coordinate removal of any external egress dependency
on the workload subnet before Core deletion.

```powershell
az stack sub delete --subscription $subscriptionId --name $coreStack `
  --action-on-unmanage deleteResources
```

`DeleteResources` detaches resource groups rather than deleting them. Inspect remaining
groups, separately provisioned networking, tenant-side group/app/Conditional Access
changes, and soft-deleted resources such as Key Vault before declaring the pilot cleaned
up. Review remaining charges; don't bulk-delete groups or purge protected data.
See [ownership and stack safety](core-redeployment.md#ownership-and-stack-safety).

## 10. Next steps

- [Scale out](../compute/README.md#scale-out) or follow the
  [post-acceptance Autoscale procedure](core-redeployment.md#accept-hosts-and-activate-autoscale).
- [Use an approved gallery image](image-lifecycle.md#deploy-a-replacement-compute-batch) for a parallel batch.
- [Integrate with an Azure Landing Zone](../infra/README.md#networking-and-private-dns).
