# AVD Modern - Baseline

Modern, lean Azure Virtual Desktop baseline deployed at subscription scope and intended to be deployed as a deployment stack. Composes Azure Verified Modules from the public registry.

## Navigation

- [Resource Types](#resource-types)
- [Parameters](#parameters)
- [Outputs](#outputs)
- [Cross-referenced Modules](#cross-referenced-modules)

## Resource Types

| Resource Type | Existing |
| :-- | :-- |
| `Microsoft.Resources/resourceGroups@2025-04-01` | No |

## Parameters

| Name | Type | Required | Description |
| :-- | :-- | :-- | :-- |
| `avdMetadataLocation` | `string` | Yes | Required. Geographical AVD metadata region. When different from location, metadata uses resourceGroupAvdMetadata. Does not enable Regional Host Pools. |
| `backup` | `object` | No | Optional. Azure Backup for Personal session hosts and the FSLogix share; Pooled hosts are excluded. Disabled by default. Vault redundancy defaults to ZoneRedundant; Files snapshots remain in the source account. |
| `deploymentMode` | `object` | No | Optional. Integration mode; defaults to alzIntegrated. Active CMK purposes use a workload-owned Key Vault in either mode unless a keyVault reference override is selected. |
| `encryption` | `object` | No | Optional. Customer-managed key encryption for session host OS disks and, by default, FSLogix storage. Enabled by default; set enabled to false for platform-managed keys. |
| `identityProvider` | `string` | No | Optional. Identity provider for session hosts and Azure Files. Defaults to EntraID. |
| `location` | `string` | Yes | Required. Primary Azure region for the AVD workload (session hosts, storage, networking). |
| `managementPlane` | `object` | Yes | Required. Management plane configuration (workspace, host pool, application groups, scaling plan). |
| `monitoring` | `object` | Yes | Required. Explicit monitoring configuration. Choose whether to deploy or reference a Log Analytics workspace. Diagnostic settings, including audit logs for a Core-owned Key Vault, default to enabled in standalone and disabled in alzIntegrated. Disable all three features for platform-managed monitoring without a workspace reference. |
| `network` | `object` | Yes | Required. Networking configuration (greenfield VNet or brownfield existing subnet). |
| `platformReferences` | `object` | No | Optional. Full IDs of externally owned dependencies. Key Vault, key and encryption-identity references are consumed only with an active CMK purpose and a keyVault reference override. Diagnostics select their workspace through monitoring. |
| `privateDns` | `object` | Yes | Required. Select managed workload zones, existing zones by full ID, or Azure Policy endpoint registration. |
| `privateLink` | `object` | No | Optional. AVD control-plane Private Link, disabled by default. Workload Key Vault private endpoints are independent and enabled by default; FSLogix private connectivity uses network and storage. Private client paths require VPN/ExpressRoute and DNS. |
| `rbac` | `object` | No | Optional. User access and AVD service-principal RBAC configuration. An empty avdUsersGroupObjectId skips user grants unless requireUsersGroup applies. |
| `resourceGroupAvd` | `string` | Yes | Required. Workload-owned AVD control group. Existing workload groups may be redeclared and stack-managed. |
| `resourceGroupAvdMetadata` | `string` | No | Optional when regions match. Required, distinct workload-owned AVD metadata group when avdMetadataLocation differs from location. Declared in avdMetadataLocation only in that case. |
| `resourceGroupCompute` | `string` | Yes | Required. Workload-owned Compute group, always retained by Core for independent Compute stacks. |
| `resourceGroupNetwork` | `string` | Yes | Required. Workload-owned Network group; not declared when network resources are all external. Never supply a platform group. |
| `resourceGroupStorage` | `string` | Yes | Required. Workload-owned Storage group; declared only when needed. |
| `storage` | `object` | Yes | Required. FSLogix Azure Files storage configuration. |
| `tags` | `object` | No | Optional. Tags applied to all deployed resources. |

### `avdMetadataLocation`

- Allowed values: `australiaeast`, `canadacentral`, `canadaeast`, `centralindia`, `centralus`, `eastasia`, `eastus`, `eastus2`, `japaneast`, `japanwest`, `koreacentral`, `northcentralus`, `northeurope`, `southafricanorth`, `southcentralus`, `southeastasia`, `uksouth`, `ukwest`, `westcentralus`, `westeurope`, `westus`, `westus2`, `westus3`

### `backup`

- Default value:

```bicep
{
  enabled: false
}
```

- Properties:
  - `crossRegionRestore` (`bool`): Enable Cross Region Restore (restore in the Azure paired region). Only valid with GeoRedundant. Defaults to false.
  - `enabled` (`bool`), required: Deploy the Recovery Services Vault and protect the in-scope resources.
  - `fileShare` (`object`): Schedule + retention for the Azure File Share backup policy. Defaults: 23:30 W. Europe, 30 days daily.
    - `dailyRetentionDays` (`int`): Number of days daily recovery points are retained. Defaults to 30.
      - Min value: 7
      - Max value: 9999
    - `time` (`string`): Local time the daily backup runs, "HH:mm" (minutes must be 00 or 30). VM default "23:00", file share default "23:30".
    - `timeZone` (`string`): Time zone the schedule runs in (Windows time-zone id). Defaults to "W. Europe Standard Time".
    - `weeklyRetentionWeeks` (`int`): Optional weekly (Sunday) recovery-point retention in weeks for longer-term keeps. 0 (default) disables the weekly tier.
      - Min value: 0
      - Max value: 5163
  - `fileSharePolicyName` (`string`): Azure Files backup policy name. Defaults to "avd-fileshare-daily"; used for FSLogix protection.
    - Min length: 1
  - `protectFslogix` (`bool`): Back up the FSLogix profiles Azure Files share. Applies when FSLogix storage is deployed. Defaults to true.
  - `protectSessionHosts` (`bool`): Require Personal VM protection in independent Compute batches. Core publishes this intent and owns the policy, not VM enrollment. Pooled hosts are never backed up. Defaults to true.
  - `redundancy` (`string`): Vault redundancy. Defaults to ZoneRedundant. GeoRedundant enables paired-region vault replication, not off-site replication of Azure Files snapshots.
    - Allowed values: `GeoRedundant`, `LocallyRedundant`, `ZoneRedundant`
  - `softDeleteRetentionDays` (`int`): Soft-delete retention for deleted backup data, in days (14-180). Defaults to 14.
    - Min value: 14
    - Max value: 180
  - `vaultName` (`string`): Explicit Recovery Services Vault name, required when enabled.
  - `vm` (`object`): Schedule + retention for the VM (Personal host) backup policy. Defaults: 23:00 W. Europe, 30 days daily.
    - `dailyRetentionDays` (`int`): Number of days daily recovery points are retained. Defaults to 30.
      - Min value: 7
      - Max value: 9999
    - `time` (`string`): Local time the daily backup runs, "HH:mm" (minutes must be 00 or 30). VM default "23:00", file share default "23:30".
    - `timeZone` (`string`): Time zone the schedule runs in (Windows time-zone id). Defaults to "W. Europe Standard Time".
    - `weeklyRetentionWeeks` (`int`): Optional weekly (Sunday) recovery-point retention in weeks for longer-term keeps. 0 (default) disables the weekly tier.
      - Min value: 0
      - Max value: 5163
  - `vmPolicyName` (`string`): Enhanced VM backup policy name. Defaults to "avd-vm-daily"; used for Personal VM protection.
    - Min length: 1

### `deploymentMode`

- Default value:

```bicep
{
  mode: 'alzIntegrated'
}
```

- Properties:
  - `dependencyOverrides` (`array`): Dependency intent overrides. keyVault reference selects external CMK dependencies.
    - `action` (`string`), required: reference consumes existing resources; provision requests workload ownership. Platform-owned infrastructure is never created.
      - Allowed values: `provision`, `reference`
    - `dependency` (`string`), required: Which dependency this override applies to.
      - Allowed values: `identity`, `keyVault`
    - `resourceId` (`string`): Optional resource ID recording dependency intent. Concrete resource selection uses network and platformReferences; this field does not wire a resource by itself.
  - `mode` (`string`), required: Primary deployment mode. When applied as a parameter in orchestration it defaults to alzIntegrated; the existing standalone baseline sets standalone explicitly.
    - Allowed values: `alzIntegrated`, `standalone`
  - `standaloneAutoscaleRbacOwnership` (`string`): Standalone only. Defaults to stackManaged. Choose externallyManaged when the subscription-scope Desktop Virtualization Power On Off Contributor assignment is provisioned before pooled autoscale and owned outside the Core stacks. ALZ always requires external ownership.
    - Allowed values: `externallyManaged`, `stackManaged`

### `encryption`

- Default value:

```bicep
{
  enabled: true
}
```

- Properties:
  - `autoRotationEnabled` (`bool`): Enable automatic rotation to the latest key version. Defaults to true.
  - `diskEncryptionIdentityName` (`string`): Explicit dedicated disk CMK identity name, required when this workload provisions keys.
  - `diskEncryptionSetName` (`string`): Explicit DES name, required when encryption is enabled.
  - `diskEncryptionType` (`string`): Disk Encryption Set encryption type. Defaults to EncryptionAtRestWithPlatformAndCustomerKeys (double encryption).
    - Allowed values: `EncryptionAtRestWithCustomerKey`, `EncryptionAtRestWithPlatformAndCustomerKeys`
  - `diskKeyName` (`string`): Owned disk CMK key name. Defaults to "avd-disk-cmk"; ignored for external key references.
    - Min length: 1
    - Max length: 127
  - `enabled` (`bool`), required: Enable customer-managed key encryption with per-purpose identities and keys, a Disk Encryption Set for OS disks and (by default) CMK encryption of FSLogix storage. Externally managed keys/identities are referenced when selected.
  - `encryptFslogixStorage` (`bool`): Also encrypt the FSLogix storage account with a customer-managed key. Defaults to true when encryption is enabled and FSLogix is deployed.
  - `fslogixKeyName` (`string`): Owned FSLogix CMK key name. Defaults to "avd-storage-cmk"; ignored for external key references.
    - Min length: 1
    - Max length: 127
  - `keyExpiry` (`string`): Expiry for each key version as an ISO 8601 duration. Drives expiry-based auto-rotation. Defaults to P2Y (2 years).
  - `keySize` (`int`): RSA key size in bits for the customer-managed keys. Defaults to 4096.
    - Allowed values: `2048`, `3072`, `4096`
  - `keyVaultName` (`string`): Explicit globally unique Key Vault name; required when this workload provisions the vault.
    - Min length: 3
    - Max length: 24
  - `notifyBeforeExpiry` (`string`): Notify this long before expiry (ISO 8601 duration). Defaults to P30D (30 days).
  - `privateEndpointName` (`string`): Workload-owned Key Vault private endpoint name. Omit to retain the pinned AVM parent/service/index-derived name. Ignored for an external vault.
    - Min length: 2
    - Max length: 64
  - `rotateBeforeExpiry` (`string`): Rotate the key this long before expiry (ISO 8601 duration). Defaults to P90D (90 days).
  - `softDeleteRetentionInDays` (`int`): Soft-delete and purge-protection retention for a workload-provisioned Key Vault. Defaults to 7 days; production uses 90. Immutable after vault creation; ignored for external vault references.
    - Min value: 7
    - Max value: 90

### `identityProvider`

- Default value: `'EntraID'`

- Allowed values: `ADDS`, `EntraDS`, `EntraID`, `EntraIDKerberos`

### `managementPlane`

- Properties:
  - `agentUpdate` (`object`): Optional. Scheduled Agent Updates for the host pool. Omit to keep the host pool AVM default (Scheduled, Sunday 12:00 in session host local time). Align maintenanceWindowTimeZone with scalingPlanTimeZone when using a Maintenance scaling schedule.
    - `maintenanceWindows` (`array`): One or two maintenance windows, required for Scheduled. Session hosts must be running during a window; the broker retries up to four times, then forces the update.
      - Min length: 1
      - Max length: 2
      - `dayOfWeek` (`string`), required: Day of the week the maintenance window starts.
        - Allowed values: `Friday`, `Monday`, `Saturday`, `Sunday`, `Thursday`, `Tuesday`, `Wednesday`
      - `hour` (`int`), required: Start hour (0-23). The window covers this hour and the next.
        - Min value: 0
        - Max value: 23
    - `maintenanceWindowTimeZone` (`string`): Windows time-zone ID for the maintenance windows, required when useSessionHostLocalTime is false. Use the scaling plan time zone to align both schedules.
    - `type` (`string`), required: Default lets the AVD agent update service update components at any time. Scheduled restricts non-critical updates to the maintenance windows.
      - Allowed values: `Default`, `Scheduled`
    - `useSessionHostLocalTime` (`bool`): Use the local time zone of each session host (VM images default to UTC). When false, set maintenanceWindowTimeZone so all hosts share one time zone.
  - `customRdpProperty` (`string`): Custom RDP properties string. Leave null for AVM defaults.
  - `deployScalingPlan` (`bool`), required: Deploy an autoscale scaling plan for the host pool. Keep true to retain stack ownership when pausing autoscale.
  - `desktopApplicationGroupName` (`string`), required: Required. Desktop application group name.
    - Min length: 1
  - `hostPoolName` (`string`), required: Required. Host pool name.
    - Min length: 1
  - `hostPoolType` (`string`), required: Host pool type.
    - Allowed values: `Personal`, `Pooled`
  - `loadBalancerType` (`string`), required: Load balancing algorithm. Ignored for Personal host pools.
    - Allowed values: `BreadthFirst`, `DepthFirst`, `Persistent`
  - `maxSessionLimit` (`int`), required: Maximum sessions per session host (Pooled only).
    - Min value: 1
    - Max value: 999999
  - `personalDesktopAssignmentType` (`string`): Assignment type for Personal host pools.
    - Allowed values: `Automatic`, `Direct`
  - `scalingPlanEnabled` (`bool`): Enable the deployed scaling plan association. Defaults to false for greenfield pilot acceptance. An authorized Core update enables it after independent Compute acceptance. False retains the plan and RBAC; keep deployScalingPlan true.
  - `scalingPlanExclusionTag` (`string`): Optional. Tag key that excludes tagged session host VMs from the scaling plan, for example "AVDMaintenance". Not applied to VMs by the kit; the tag value is ignored. Excluded hosts are neither started nor stopped by Autoscale, can affect minimum-capacity calculations and need an operational owner to remove the tag. Omit for no exclusions.
    - Min length: 1
  - `scalingPlanName` (`string`): Explicit scaling plan name, required for enabled Pooled autoscale.
  - `scalingPlanSchedules` (`array`): Pooled autoscale schedules (ramp-up, peak, ramp-down, off-peak). Omitted schedules default to weekday and weekend business hours for Pooled pools.
    - `daysOfWeek` (`array`), required: Days of the week this schedule applies to.
      - Allowed values: `Friday`, `Monday`, `Saturday`, `Sunday`, `Thursday`, `Tuesday`, `Wednesday`
      - Min length: 1
    - `name` (`string`), required: Name of the schedule.
    - `offPeakLoadBalancingAlgorithm` (`string`), required: Load balancing during off-peak hours.
      - Allowed values: `BreadthFirst`, `DepthFirst`, `Persistent`
    - `offPeakStartTime` (`object`), required: Off-peak phase start time.
      - `hour` (`int`), required: Hour (0-23).
        - Min value: 0
        - Max value: 23
      - `minute` (`int`), required: Minute (0-59).
        - Min value: 0
        - Max value: 59
    - `peakLoadBalancingAlgorithm` (`string`), required: Load balancing during peak hours.
      - Allowed values: `BreadthFirst`, `DepthFirst`, `Persistent`
    - `peakStartTime` (`object`), required: Peak phase start time.
      - `hour` (`int`), required: Hour (0-23).
        - Min value: 0
        - Max value: 23
      - `minute` (`int`), required: Minute (0-59).
        - Min value: 0
        - Max value: 59
    - `rampDownCapacityThresholdPct` (`int`), required: Capacity threshold (%) below which hosts are deallocated during ramp-down.
      - Min value: 1
      - Max value: 100
    - `rampDownForceLogoffUsers` (`bool`), required: Force users to log off when ramping down.
    - `rampDownLoadBalancingAlgorithm` (`string`), required: Load balancing during ramp-down. DepthFirst packs users onto fewer hosts so others can be deallocated.
      - Allowed values: `BreadthFirst`, `DepthFirst`, `Persistent`
    - `rampDownMinimumHostsPct` (`int`), required: Minimum percentage of hosts to keep powered on during ramp-down.
      - Min value: 0
      - Max value: 100
    - `rampDownNotificationMessage` (`string`), required: Notification message shown to users before forced log off.
    - `rampDownStartTime` (`object`), required: Ramp-down phase start time.
      - `hour` (`int`), required: Hour (0-23).
        - Min value: 0
        - Max value: 23
      - `minute` (`int`), required: Minute (0-59).
        - Min value: 0
        - Max value: 59
    - `rampDownStopHostsWhen` (`string`), required: When to stop hosts during ramp-down: ZeroSessions (no sessions) or ZeroActiveSessions (only disconnected sessions remain).
      - Allowed values: `ZeroActiveSessions`, `ZeroSessions`
    - `rampDownWaitTimeMinutes` (`int`), required: Minutes to wait before forcing log off during ramp-down.
      - Min value: 0
    - `rampUpCapacityThresholdPct` (`int`), required: Capacity threshold (%) that triggers powering on more hosts during ramp-up.
      - Min value: 1
      - Max value: 100
    - `rampUpLoadBalancingAlgorithm` (`string`), required: Load balancing during ramp-up. BreadthFirst spreads users across hosts (faster logon).
      - Allowed values: `BreadthFirst`, `DepthFirst`, `Persistent`
    - `rampUpMinimumHostsPct` (`int`), required: Minimum percentage of hosts to keep powered on during ramp-up.
      - Min value: 0
      - Max value: 100
    - `rampUpStartTime` (`object`), required: Ramp-up phase start time.
      - `hour` (`int`), required: Hour (0-23).
        - Min value: 0
        - Max value: 23
      - `minute` (`int`), required: Minute (0-59).
        - Min value: 0
        - Max value: 59
  - `scalingPlanTimeZone` (`string`): Windows time-zone ID for scaling schedules. Defaults to "W. Europe Standard Time".
  - `startVmOnConnect` (`bool`), required: Allow users to start a deallocated session host on connect.
  - `validationEnvironment` (`bool`), required: Place the host pool in the validation ring (preview features).
  - `workspaceFriendlyName` (`string`), required: Friendly name shown to users in the AVD client.
  - `workspaceName` (`string`), required: Required. AVD workspace name.
    - Min length: 1

### `monitoring`

- Properties:
  - `dailyQuotaGb` (`string`): Daily ingestion cap in GB as a string for a newly deployed workspace. "-1" disables the cap.
  - `dataCollectionRuleName` (`string`): Explicit Insights DCR name, required when a DCR is deployed.
  - `deployDataCollectionRule` (`bool`): Deploy the shared AVD Insights Data Collection Rule independently of diagnostic settings. Compute installs AMA using its explicit DCR ID. Defaults to true when a workspace is available. Explicit true requires a workspace in the workload region.
  - `deployDiagnosticSettings` (`bool`): Deploy resource diagnostic settings. Defaults to true in standalone and false in alzIntegrated, independently of Private Endpoint DNS ownership and DCR/AMA. Requires a deployed or referenced workspace.
  - `deployLogAnalytics` (`bool`), required: Deploy a new Log Analytics workspace in the AVD Control resource group. Set false to reference an existing workspace or disable workload monitoring.
  - `existingLogAnalyticsWorkspaceResourceId` (`string`): Single existing workspace reference when deployLogAnalytics is false. Required only when diagnostic settings or DCR collection are enabled. A DCR destination must be in the workload region; external destinations require appropriate permissions.
  - `retentionInDays` (`int`): Retention in days for a newly deployed workspace. Ignored when reusing an existing workspace.
    - Min value: 30
    - Max value: 730
  - `workspaceName` (`string`): Explicit workspace name, required when deployLogAnalytics is true.

### `network`

- Properties:
  - `addressPrefixes` (`array`): Address space of the virtual network (greenfield).
  - `deployVirtualNetwork` (`bool`), required: Create a new virtual network and per-subnet NSGs (greenfield). When false, set existingSessionHostSubnetResourceId.
  - `existingSessionHostSubnetResourceId` (`string`): Existing session host subnet resource ID (brownfield).
  - `networkSecurityGroupName` (`string`): Explicit NSG name, required when deployVirtualNetwork is true.
  - `privateEndpointNetworkSecurityGroupName` (`string`): Distinct workload NSG name required when Core creates a private endpoint subnet.
  - `privateEndpointSubnet` (`object`): Optional private endpoint subnet (greenfield).
    - `addressPrefix` (`string`), required: CIDR address prefix of the subnet.
    - `name` (`string`), required: Name of the subnet.
  - `sessionHostSubnet` (`object`): Session host subnet (greenfield).
    - `addressPrefix` (`string`), required: CIDR address prefix of the subnet.
    - `name` (`string`), required: Name of the subnet.
  - `vnetName` (`string`): Name of the virtual network (greenfield).

### `platformReferences`

- Default value: `{}`

- Properties:
  - `existingEncryptionIdentityResourceIds` (`object`): Existing encryption identity IDs keyed by disk or fslogix. Each must already hold Key Vault Crypto Service Encryption User on its corresponding key. No external key RBAC is created.
    - `>Any_other_property<` (`string`)
  - `existingKeyResourceId` (`string`): Backward-compatible single customer-managed key resource ID. Used only as a fallback when exactly one CMK purpose is active; when multiple purposes are enabled each MUST be addressed distinctly via existingKeyResourceIds (no shared key).
  - `existingKeyResourceIds` (`object`): Existing CMK key IDs keyed by disk or fslogix. Required per active purpose with a keyVault reference override; takes precedence over existingKeyResourceId.
    - `>Any_other_property<` (`string`)
  - `existingKeyVaultResourceId` (`string`): Existing Key Vault ID for active CMK purposes with a keyVault reference override. Otherwise a workload-owned vault is provisioned in either mode.
  - `existingUserAssignedIdentityResourceIds` (`array`): User-assigned identity reference metadata. Core does not consume this list; CMK identities use existingEncryptionIdentityResourceIds.
  - `hubVirtualNetworkResourceId` (`string`): Hub VNet reference metadata. Core does not create peering or otherwise consume this field.

### `privateDns`

- Discriminator: `mode`
  - `existing`:
    - `mode` (`string`), required
      - Allowed values: `existing`
    - `zoneResourceIds` (`object`), required: Full resource IDs of the existing private DNS zones. Only services with a private endpoint need an ID.
      - `file` (`string`): Azure Files private DNS zone: privatelink.file.<Azure environment storage suffix>.
        - Min length: 1
      - `vault` (`string`): Key Vault private DNS zone: privatelink.vaultcore.azure.net.
        - Min length: 1
      - `wvd` (`string`): Shared host pool connection and workspace feed zone: privatelink.wvd.microsoft.com.
        - Min length: 1
  - `managed`:
    - `mode` (`string`), required
      - Allowed values: `managed`
  - `policy`:
    - `mode` (`string`), required
      - Allowed values: `policy`

### `privateLink`

- Default value:

```bicep
{
  enabled: false
}
```

- Properties:
  - `enabled` (`bool`), required: Enable AVD control-plane private endpoints. Does not control the independently enabled workload Key Vault endpoint.
  - `hostPoolConnection` (`bool`): Create the host pool connection endpoint for the in-VNet session host reverse-connect path. Defaults to true when AVD Private Link is enabled.
  - `hostPoolConnectionPrivateEndpointName` (`string`): Host pool connection private endpoint name. Omit to retain the pinned AVM parent/service/index-derived name.
    - Min length: 2
    - Max length: 64
  - `hostPoolPublicNetworkAccess` (`string`): Host pool public access. Defaults to Enabled. EnabledForClientsOnly makes only the session host path private; Disabled also requires private client connectivity.
    - Allowed values: `Disabled`, `Enabled`, `EnabledForClientsOnly`, `EnabledForSessionHostsOnly`
  - `keyVault` (`bool`): Create the workload Key Vault endpoint. Defaults to true when the vault is provisioned, independently of enabled. Requires a subnet and the selected DNS integration; false explicitly opts out of private-by-default.
  - `keyVaultPublicNetworkAccess` (`string`): Workload Key Vault public access. Defaults to Disabled with a vault endpoint, Enabled without one. Explicit Enabled reopens public access when an endpoint is present.
    - Allowed values: `Disabled`, `Enabled`
  - `privateEndpointSubnetResourceId` (`string`): Brownfield: resource ID of an existing private endpoint subnet. Used when network.deployVirtualNetwork is false. Greenfield uses network.privateEndpointSubnet instead.
  - `workspaceFeed` (`bool`): Create the client-facing workspace feed endpoint. Requires client VPN/ExpressRoute and DNS. Defaults to false.
  - `workspaceFeedPrivateEndpointName` (`string`): Workspace feed private endpoint name. Omit to retain the pinned AVM parent/service/index-derived name.
    - Min length: 2
    - Max length: 64
  - `workspacePublicNetworkAccess` (`string`): Public network access for the workspace. Default Enabled. Private clients need access to the feed and platform-owned global discovery endpoints.
    - Allowed values: `Disabled`, `Enabled`

### `rbac`

- Default value:

```bicep
{
  assignVmUserLogin: false
}
```

- Properties:
  - `assignVmUserLogin` (`bool`), required: Assign "Virtual Machine User Login" to the users principal. Only applied for Entra ID-joined hosts (identityProvider EntraID).
  - `avdServicePrincipalObjectId` (`string`): Tenant object ID of the Azure Virtual Desktop service principal. Required for autoscale/Start VM. Standalone manages subscription autoscale RBAC; ALZ requires a platform-owned assignment.
  - `avdUsersGroupObjectId` (`string`): Object ID of the Entra ID group (or user) granted AVD desktop access. Use pilot-only entitlement for greenfield acceptance. Leave null/empty to skip users grants unless requireUsersGroup is enabled.
  - `principalType` (`string`): Principal type of the users principal. Defaults to Group.
    - Allowed values: `Group`, `ServicePrincipal`, `User`
  - `requireUsersGroup` (`bool`): Require a nonempty users principal in Core. Production enables this; use a pilot group before production admission. Defaults to false for other scenarios.

### `resourceGroupAvd`

- Min length: 1

### `resourceGroupAvdMetadata`

- Default value: `''`

### `resourceGroupCompute`

- Min length: 1

### `resourceGroupNetwork`

- Min length: 1

### `resourceGroupStorage`

- Min length: 1

### `storage`

- Properties:
  - `accountName` (`string`): Explicit globally unique account name, lowercase letters/numbers; required when FSLogix is deployed.
    - Min length: 3
    - Max length: 24
  - `adProperties` (`object`): Active Directory properties. Required only when identityProvider is ADDS.
    - `>Any_other_property<` (`any`)
  - `allowPublicNetworkAccess` (`bool`), required: Allow public network access. Disable to require private endpoints.
  - `defaultSharePermission` (`string`): Default permission for all authenticated identities. Defaults to None for explicit group RBAC. Reader/Contributor are deliberate AD DS/Entra Domain Services exceptions for unsynced or computer-account access; restrictive NTFS ACLs remain required.
    - Allowed values: `None`, `StorageFileDataSmbShareContributor`, `StorageFileDataSmbShareReader`
  - `deployFslogix` (`bool`), required: Deploy the FSLogix Azure Files storage account and profiles share.
  - `encryptionIdentityName` (`string`): Explicit dedicated identity name, required for workload-provisioned FSLogix CMK encryption.
  - `fileShareQuotaGb` (`int`), required: Profiles file share quota in GB.
    - Min value: 100
  - `privateEndpointName` (`string`): FSLogix private endpoint name. Omit to retain the pinned AVM parent/service/index-derived name.
    - Min length: 2
    - Max length: 64
  - `shareName` (`string`): FSLogix Azure Files share name. Defaults to "profiles"; also used for share RBAC, UNC outputs and backup protection.
    - Min length: 3
    - Max length: 63
  - `shareSoftDeleteRetentionDays` (`int`): Azure Files deleted-share retention in days. Defaults to 7; independent of snapshot backup, vault and Key Vault retention.
    - Min value: 1
    - Max value: 365
  - `skuName` (`string`), required: Storage SKU. Premium_ZRS provides zonal resilience where supported; Premium_LRS is a lower-cost non-zonal option.
    - Allowed values: `Premium_LRS`, `Premium_ZRS`, `Standard_GRS`, `Standard_LRS`, `Standard_ZRS`

### `tags`

- Default value: `{}`

- Properties:
  - `>Any_other_property<` (`string`)

## Outputs

| Name | Type | Description |
| :-- | :-- | :-- |
| `assignedUserRoles` | `array` | Roles assigned to the AVD users principal. |
| `avdPrivateDnsZoneResourceId` | `string` | Resource ID of the AVD control plane (privatelink.wvd.microsoft.com) private DNS zone, when used. |
| `backupEnabled` | `bool` | Whether Azure Backup (Recovery Services Vault) is enabled. |
| `backupProtectsFslogix` | `bool` | Whether the FSLogix profiles file share is protected by Azure Backup. |
| `backupRedundancy` | `string` | Vault storage redundancy in effect (ZoneRedundant by default). |
| `backupVmPolicyName` | `string` | Name of the Enhanced (V2) VM backup policy, when backup is enabled. |
| `dataCollectionRuleResourceId` | `string` | Resource ID of the AVD Insights data collection rule, when deployed. |
| `deploymentMode` | `string` | Effective deployment integration mode (alzIntegrated \| standalone). |
| `diskEncryptionIdentityResourceId` | `string` | Resource ID of the disk encryption (Disk Encryption Set) identity, when deployed. |
| `diskEncryptionSetResourceId` | `string` | Resource ID of the disk encryption set, when deployed. |
| `fslogixProfilesShareUncPath` | `string` | UNC path of the FSLogix profiles share, when deployed. |
| `fslogixStorageAccountResourceId` | `string` | Resource ID of the FSLogix storage account, when deployed. |
| `fslogixStorageCmkEnabled` | `bool` | Whether the FSLogix storage account is encrypted with a customer-managed key. |
| `hostPoolResourceId` | `string` | Resource ID of the AVD host pool. |
| `isAlzIntegrated` | `bool` | True when the deployment integration mode is alzIntegrated. |
| `keyVaultPrivateDnsZoneResourceId` | `string` | Resource ID of the Key Vault (privatelink.vaultcore.azure.net) private DNS zone, when used. |
| `keyVaultResourceId` | `string` | Key Vault ID: workload-owned or explicitly referenced; empty when no CMK purpose is active. |
| `logAnalyticsWorkspaceResourceId` | `string` | Resource ID of the Log Analytics workspace (deployed or centralized/ALZ). |
| `personalVmBackupPolicyResourceId` | `string` | Full Enhanced VM backup policy ID when available. Pass to Personal Compute batches requiring protection; not evidence of enrollment. |
| `personalVmBackupRequired` | `bool` | Required Personal VM protection intent for Compute. Does not report VM enrollment; always false for Pooled pools. |
| `privateLinkEnabled` | `bool` | Whether AVD control-plane Private Link is enabled with an available endpoint subnet. Excludes the independent Key Vault endpoint. |
| `recoveryServicesVaultResourceId` | `string` | Resource ID of the Recovery Services Vault, when deployed. |
| `referencedDependencies` | `array` | Dependencies explicitly marked as referenced (consume existing) via dependencyOverrides. |
| `resourceGroupAvdMetadataResourceId` | `string` | Effective AVD metadata resource group ID; the Control group when regions match. |
| `resourceGroupAvdResourceId` | `string` | AVD control resource group ID. |
| `resourceGroupComputeResourceId` | `string` | Core-owned Compute resource group ID; reference this from each independent Compute stack. |
| `resourceGroupNetworkResourceId` | `string` | Network resource group ID, or empty when all network resources are external. |
| `resourceGroupStorageResourceId` | `string` | Storage resource group ID, or empty when not needed. |
| `sessionHostSubnetResourceId` | `string` | Resource ID of the session host subnet (greenfield or brownfield). |
| `storageEncryptionIdentityResourceId` | `string` | Resource ID of the FSLogix storage encryption identity, when deployed. |
| `workspaceResourceId` | `string` | Resource ID of the AVD workspace. |

## Cross-referenced Modules

| Symbolic Name | Path | Description |
| :-- | :-- | :-- |
| `autoscaleRbacDeployment` | `modules/avd-autoscale-rbac.bicep` | Assigns the subscription-scoped Power On Off Contributor role required by AVD power-management autoscale. |
| `avdPowerRbacDeployment` | `modules/avd-power-rbac.bicep` | Grants Compute-group Power On Contributor for Start VM on Connect without autoscale. |
| `backupDeployment` | `modules/backup.bicep` | Deploys a Recovery Services Vault (AVM recovery-services/vault) with a Trusted-Launch-compatible Enhanced (V2) VM backup policy and an Azure File Share backup policy, then protects the FSLogix profiles share. Personal session-host VMs are enrolled from the session-hosts module via the VM module''s native backup parameters - Pooled hosts are never backed up (they are replaceable; user state lives in FSLogix). |
| `computeIdentity` | `modules/identity.bicep` | Assigns VM login at the Compute resource group scope using the AVM Authorization module. |
| `dataCollectionRuleDeployment` | `modules/monitoring-agent.bicep` | Deploys the AVD Insights Data Collection Rule (performance counters + Windows event logs recommended for Azure Virtual Desktop Insights). The session hosts install the Azure Monitor Agent and associate with this DCR so AVD Insights workbooks light up. |
| `diskEncryptionDeployment` | `modules/disk-encryption.bicep` | Deploys a Disk Encryption Set using a supplied Key Vault key and pre-authorized disk encryption identity. Key and identity ownership are selected by the caller. |
| `diskEncryptionIdentityDeployment` | `br/public:avm/res/managed-identity/user-assigned-identity:0.6.0` | This module deploys a User Assigned Identity. |
| `keyVault` | `br/public:avm/res/key-vault/vault:0.15.0` | This module deploys a Key Vault. |
| `managementPlaneDeployment` | `modules/management-plane.bicep` | Deploys the AVD workspace, host pool and desktop application group using AVM resource modules from the public registry. |
| `monitoringDeployment` | `modules/monitoring.bicep` | Deploys the Log Analytics workspace used by AVD Insights and diagnostic settings. |
| `networking` | `modules/networking.bicep` | Workload virtual network, subnets and NSGs in the Network group, using pinned AVM resource modules. |
| `privateDnsDeployment` | `modules/private-dns.bicep` | Creates workload-owned private DNS zones and links to the selected workload VNet without owning that VNet. Used only in managed DNS mode. |
| `scalingPlanDeployment` | `modules/scaling-plan.bicep` | Deploys the optional shared scaling plan. Activation requires an authorized Core update after independent Compute acceptance. |
| `storageDeployment` | `modules/storage.bicep` | Deploys the FSLogix Azure Files storage account and profiles share with identity-based authentication driven by the chosen identity provider. Uses the AVM storage-account resource module. |
| `storageEncryptionIdentityDeployment` | `br/public:avm/res/managed-identity/user-assigned-identity:0.6.0` | This module deploys a User Assigned Identity. |
