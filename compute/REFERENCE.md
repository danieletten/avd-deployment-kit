# AVD Modern - Independent Compute

One subscription-scoped Deployment Stack per session-host batch. References shared Core resources without adopting or modifying them. Standard host pool management only.

## Navigation

- [Resource Types](#resource-types)
- [Parameters](#parameters)
- [Outputs](#outputs)
- [Cross-referenced Modules](#cross-referenced-modules)

## Resource Types

| Resource Type | Existing |
| :-- | :-- |
| `Microsoft.Compute/diskEncryptionSets@2025-01-02` | Yes |
| `Microsoft.DesktopVirtualization/hostPools@2025-03-01-preview` | Yes |
| `Microsoft.Insights/dataCollectionRules@2024-03-11` | Yes |
| `Microsoft.Network/virtualNetworks/subnets@2025-01-01` | Yes |
| `Microsoft.Network/virtualNetworks@2025-01-01` | Yes |
| `Microsoft.RecoveryServices/vaults/backupPolicies@2025-02-01` | Yes |
| `Microsoft.RecoveryServices/vaults@2025-02-01` | Yes |
| `Microsoft.Resources/resourceGroups@2025-04-01` | Yes |

## Parameters

| Name | Type | Required | Description |
| :-- | :-- | :-- | :-- |
| `dataCollectionRuleResourceId` | `string` | Yes | Required explicit choice. Existing DCR ID in this subscription/region for AMA. Empty deliberately selects external/no VM monitoring; never omit a Core-required DCR. |
| `diskEncryptionSetResourceId` | `string` | Yes | Required explicit choice. Existing DES ID in this subscription/region for CMK. Empty deliberately selects platform-managed disks; never omit a Core-required DES. |
| `domainJoinPassword` | `securestring` | No | Optional. Domain join password; required for ADDS, EntraIDKerberos and EntraDS. Supply securely in memory. |
| `environment` | `string` | Yes | Required. Environment; must match unambiguous reserved Core tags on both existing pool and Compute group, case-insensitively. |
| `hostPoolRegistrationToken` | `securestring` | No | Required. Short-lived operator-issued token for this exact host pool. In-memory secure handoff only; never persist in a parameter file. |
| `hostPoolResourceId` | `string` | Yes | Required. Full existing Standard host pool ID in this subscription. Also stored without truncation in the reserved VM inventory tag (Azure values allow 256 characters). |
| `identityProvider` | `string` | Yes | Required. Join provider; must match unambiguous reserved Core tags on both existing pool and Compute group. |
| `localAdminPassword` | `securestring` | No | Required. Local administrator password supplied securely in memory. |
| `location` | `string` | Yes | Required. Workload region, matching the existing Compute group, subnet, DES, DCR and backup vault. |
| `personalVmBackupPolicyResourceId` | `string` | No | Optional. Full Enhanced/V2 Personal VM backup policy ID in this subscription/region. Required when personalVmBackupRequired; forbidden for Pooled pools. |
| `personalVmBackupRequired` | `bool` | Yes | Required. Copy Core personalVmBackupRequired intent. True requires a Personal pool and a VM backup policy ID. False is an explicit protection decision, not a missing-input fallback. |
| `profilesShareUncPath` | `string` | Yes | Required explicit choice. Managed FSLogix share UNC from Core; empty only when FSLogix bootstrap is deliberately not applicable. |
| `resourceGroupComputeResourceId` | `string` | Yes | Required. Full ID of the existing Core-owned Compute resource group in this subscription. Never declared, adopted or retagged here. |
| `sessionHosts` | `object` | Yes | Required. VM population, image and security configuration for this batch. |
| `sessionHostSubnetResourceId` | `string` | Yes | Required. Full existing session-host subnet ID. May be in another subscription with delegated network access; must be in the workload region. |
| `tags` | `object` | No | Optional. Additional tags. avdHostPoolResourceId is reserved and cannot be supplied or overridden, in any casing. |

### `domainJoinPassword`

- Secure: Yes

- Default value: `''`

### `environment`

- Allowed values: `acc`, `dev`, `prod`, `test`

### `hostPoolRegistrationToken`

- Secure: Yes

- Default value: `''`

### `hostPoolResourceId`

- Min length: 1

- Max length: 256

### `identityProvider`

- Allowed values: `ADDS`, `EntraDS`, `EntraID`, `EntraIDKerberos`

### `localAdminPassword`

- Secure: Yes

- Default value: `''`

### `location`

- Min length: 1

### `personalVmBackupPolicyResourceId`

- Default value: `''`

### `resourceGroupComputeResourceId`

- Min length: 1

### `sessionHosts`

- Properties:
  - `agent` (`object`): Optional endpoint-first AVD agent settings.
    - `modulesUrl` (`string`): Microsoft AVD agent DSC package URL. Defaults to the pinned Configuration_1.0.03419.1309.zip artifact.
    - `useAgentDownloadEndpoint` (`bool`): Download the current agent from the host pool endpoint. Defaults to true; the package falls back to its bundled agent on failed discovery/download.
  - `availabilityZones` (`array`): Availability zones. Empty for no zone; selection uses the absolute host index.
  - `count` (`int`), required: Number of session host VMs in this batch.
    - Min value: 1
    - Max value: 100
  - `diskControllerType` (`string`): Advanced controller override. Omit for Azure-native SCSI/NVMe selection.
    - Allowed values: `NVMe`, `SCSI`
  - `domain` (`object`): Required for domain-joined identity providers.
    - `domainJoinUsername` (`string`), required: UPN of the domain join account.
      - Min length: 1
    - `domainName` (`string`), required: FQDN of the domain to join, e.g. corp.contoso.com.
      - Min length: 1
    - `organizationalUnitPath` (`string`): Optional OU distinguished name. Empty uses the default computer container.
  - `encryptionAtHost` (`bool`), required: Enable encryption at host; requires the subscription feature.
  - `image` (`object`), required: Marketplace reference or explicit approved gallery version ID. Gallery latest is not supported.
    - `offer` (`string`): Marketplace image offer, e.g. "windows-11".
    - `publisher` (`string`): Marketplace image publisher, e.g. "microsoftwindowsdesktop".
    - `resourceId` (`string`): Resource ID of a custom or Azure Compute Gallery image. Takes precedence over marketplace fields.
    - `sku` (`string`): Marketplace image SKU, e.g. "win11-26h2-avd".
    - `version` (`string`): Marketplace image version. Defaults to "latest".
  - `intuneEnrollment` (`bool`), required: Enroll Entra ID-joined hosts in Intune; requires licensing and MDM scope.
  - `localAdminUsername` (`string`), required: Local administrator username.
    - Min length: 1
  - `namePrefix` (`string`), required: VM/computer prefix. The complete name including hyphen and padded index must fit 15 characters.
    - Min length: 1
    - Max length: 12
  - `osDiskSizeGb` (`int`): OS disk size in GB. Defaults to 128.
  - `osDiskType` (`string`), required: OS disk storage account type.
    - Allowed values: `Premium_LRS`, `Premium_ZRS`, `StandardSSD_LRS`, `StandardSSD_ZRS`, `Standard_LRS`
  - `securityType` (`string`): VM security type. Defaults to TrustedLaunch.
    - Allowed values: `ConfidentialVM`, `Standard`, `TrustedLaunch`
  - `vmSize` (`string`), required: VM size, e.g. Standard_D4as_v5.
  - `vmStartIndex` (`int`): First index in <prefix>-NN names. Defaults to 0. Reserve nonoverlapping ranges across stacks; retries retain the range.
    - Min value: 0
    - Max value: 999

### `sessionHostSubnetResourceId`

- Min length: 1

### `tags`

- Default value: `{}`

- Properties:
  - `>Any_other_property<` (`string`)

## Outputs

| Name | Type | Description |
| :-- | :-- | :-- |
| `hostPoolResourceId` | `string` | Explicit host pool binding for inventory reconciliation. |
| `sessionHostNames` | `array` | Names requested and deployed by this Compute stack; use stack inventory too after partial failure. |
| `sessionHostResourceIds` | `array` | Resource IDs of this batch VM population. |

## Cross-referenced Modules

| Symbolic Name | Path | Description |
| :-- | :-- | :-- |
| `sessionHostsDeployment` | `modules/session-hosts.bicep` | Deploys AVD session host VMs using the AVM compute/virtual-machine module. Supports Entra ID join or AD/Entra DS domain join, Trusted Launch, encryption at host, and native host pool agent registration. |
