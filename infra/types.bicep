metadata name = 'AVD Modern - Shared Types'
metadata description = 'Exported user-defined types shared across the modern AVD deployment.'

@export()
@description('Identity provider used for AVD session hosts and Azure Files.')
type identityServiceProvider = 'EntraID' | 'EntraIDKerberos' | 'EntraDS' | 'ADDS'

@export()
@description('Host pool type. Pooled is the default working model; Personal is the exception.')
type hostPoolType = 'Pooled' | 'Personal'

@export()
@description('Supported geographical AVD metadata regions, independent of the workload region. Does not enable Regional Host Pools.')
type avdMetadataRegion =
  | 'centralindia'
  | 'uksouth'
  | 'ukwest'
  | 'eastasia'
  | 'southeastasia'
  | 'japaneast'
  | 'japanwest'
  | 'australiaeast'
  | 'canadaeast'
  | 'canadacentral'
  | 'northeurope'
  | 'westeurope'
  | 'koreacentral'
  | 'southafricanorth'
  | 'eastus'
  | 'westus'
  | 'westus2'
  | 'westus3'
  | 'northcentralus'
  | 'southcentralus'
  | 'westcentralus'
  | 'eastus2'
  | 'centralus'

@export()
@description('Load balancing algorithm for the host pool.')
type loadBalancerType = 'BreadthFirst' | 'DepthFirst' | 'Persistent'

@export()
@description('Assignment type for Personal host pools.')
type personalDesktopAssignmentType = 'Automatic' | 'Direct'

@export()
@description('Day of the week for a scaling plan schedule.')
type weekday = 'Monday' | 'Tuesday' | 'Wednesday' | 'Thursday' | 'Friday' | 'Saturday' | 'Sunday'

@export()
@description('A time of day (local to the scaling plan time zone) for a scaling plan phase.')
type scalingPlanTime = {
  @minValue(0)
  @maxValue(23)
  @description('Hour (0-23).')
  hour: int

  @minValue(0)
  @maxValue(59)
  @description('Minute (0-59).')
  minute: int
}

@export()
@description('A Pooled host pool autoscale schedule (ramp-up, peak, ramp-down, off-peak). Applies to Pooled host pools only.')
type scalingSchedule = {
  @description('Name of the schedule.')
  name: string

  @minLength(1)
  @description('Days of the week this schedule applies to.')
  daysOfWeek: weekday[]

  @description('Ramp-up phase start time.')
  rampUpStartTime: scalingPlanTime

  @description('Load balancing during ramp-up. BreadthFirst spreads users across hosts (faster logon).')
  rampUpLoadBalancingAlgorithm: loadBalancerType

  @minValue(0)
  @maxValue(100)
  @description('Minimum percentage of hosts to keep powered on during ramp-up.')
  rampUpMinimumHostsPct: int

  @minValue(1)
  @maxValue(100)
  @description('Capacity threshold (%) that triggers powering on more hosts during ramp-up.')
  rampUpCapacityThresholdPct: int

  @description('Peak phase start time.')
  peakStartTime: scalingPlanTime

  @description('Load balancing during peak hours.')
  peakLoadBalancingAlgorithm: loadBalancerType

  @description('Ramp-down phase start time.')
  rampDownStartTime: scalingPlanTime

  @description('Load balancing during ramp-down. DepthFirst packs users onto fewer hosts so others can be deallocated.')
  rampDownLoadBalancingAlgorithm: loadBalancerType

  @minValue(0)
  @maxValue(100)
  @description('Minimum percentage of hosts to keep powered on during ramp-down.')
  rampDownMinimumHostsPct: int

  @minValue(1)
  @maxValue(100)
  @description('Capacity threshold (%) below which hosts are deallocated during ramp-down.')
  rampDownCapacityThresholdPct: int

  @description('Force users to log off when ramping down.')
  rampDownForceLogoffUsers: bool

  @minValue(0)
  @description('Minutes to wait before forcing log off during ramp-down.')
  rampDownWaitTimeMinutes: int

  @description('Notification message shown to users before forced log off.')
  rampDownNotificationMessage: string

  @description('When to stop hosts during ramp-down: ZeroSessions (no sessions) or ZeroActiveSessions (only disconnected sessions remain).')
  rampDownStopHostsWhen: 'ZeroSessions' | 'ZeroActiveSessions'

  @description('Off-peak phase start time.')
  offPeakStartTime: scalingPlanTime

  @description('Load balancing during off-peak hours.')
  offPeakLoadBalancingAlgorithm: loadBalancerType
}

@export()
@description('A Scheduled Agent Updates maintenance window. Each window lasts two hours, starting at the given hour in the configured time zone.')
type agentUpdateMaintenanceWindow = {
  @description('Day of the week the maintenance window starts.')
  dayOfWeek: weekday

  @minValue(0)
  @maxValue(23)
  @description('Start hour (0-23). The window covers this hour and the next.')
  hour: int
}

@export()
@description('Native host pool Scheduled Agent Updates configuration (agent, side-by-side stack and Geneva Monitoring agent). Applies to Pooled and Personal host pools.')
type agentUpdateConfig = {
  @description('Default lets the AVD agent update service update components at any time. Scheduled restricts non-critical updates to the maintenance windows.')
  type: 'Default' | 'Scheduled'

  @description('Use the local time zone of each session host (VM images default to UTC). When false, set maintenanceWindowTimeZone so all hosts share one time zone.')
  useSessionHostLocalTime: bool?

  @description('Windows time-zone ID for the maintenance windows, required when useSessionHostLocalTime is false. Use the scaling plan time zone to align both schedules.')
  maintenanceWindowTimeZone: string?

  @minLength(1)
  @maxLength(2)
  @description('One or two maintenance windows, required for Scheduled. Session hosts must be running during a window; the broker retries up to four times, then forces the update.')
  maintenanceWindows: agentUpdateMaintenanceWindow[]?
}

@export()
@description('Deployment environment ring.')
type environmentType = 'dev' | 'test' | 'acc' | 'prod'

@export()
@description('Tag map applied to deployed resources.')
type tagsType = {
  *: string
}

@export()
@description('Monitoring configuration. Optionally deploy or reference one Log Analytics workspace for independently controlled diagnostic settings and DCR/AMA collection.')
type monitoringConfig = {
  @description('Explicit workspace name, required when deployLogAnalytics is true.')
  workspaceName: string?

  @description('Explicit Insights DCR name, required when a DCR is deployed.')
  dataCollectionRuleName: string?

  @description('Deploy a new Log Analytics workspace in the AVD Control resource group. Set false to reference an existing workspace or disable workload monitoring.')
  deployLogAnalytics: bool

  @description('Single existing workspace reference when deployLogAnalytics is false. Required only when diagnostic settings or DCR collection are enabled. A DCR destination must be in the workload region; external destinations require appropriate permissions.')
  existingLogAnalyticsWorkspaceResourceId: string?

  @description('Deploy resource diagnostic settings. Defaults to true in standalone and false in alzIntegrated, independently of Private Endpoint DNS ownership and DCR/AMA. Requires a deployed or referenced workspace.')
  deployDiagnosticSettings: bool?

  @minValue(30)
  @maxValue(730)
  @description('Retention in days for a newly deployed workspace. Ignored when reusing an existing workspace.')
  retentionInDays: int?

  @description('Daily ingestion cap in GB as a string for a newly deployed workspace. "-1" disables the cap.')
  dailyQuotaGb: string?

  @description('Deploy the shared AVD Insights Data Collection Rule independently of diagnostic settings. Compute installs AMA using its explicit DCR ID. Defaults to true when a workspace is available. Explicit true requires a workspace in the workload region.')
  deployDataCollectionRule: bool?
}

@export()
@description('Management plane configuration (workspace, host pool, app groups, scaling plan).')
type managementPlaneConfig = {
  @minLength(1)
  @description('Required. AVD workspace name.')
  workspaceName: string

  @minLength(1)
  @description('Required. Host pool name.')
  hostPoolName: string

  @minLength(1)
  @description('Required. Desktop application group name.')
  desktopApplicationGroupName: string

  @description('Explicit scaling plan name, required for enabled Pooled autoscale.')
  scalingPlanName: string?

  @description('Friendly name shown to users in the AVD client.')
  workspaceFriendlyName: string

  @description('Host pool type.')
  hostPoolType: hostPoolType

  @description('Load balancing algorithm. Ignored for Personal host pools.')
  loadBalancerType: loadBalancerType

  @minValue(1)
  @maxValue(999999)
  @description('Maximum sessions per session host (Pooled only).')
  maxSessionLimit: int

  @description('Assignment type for Personal host pools.')
  personalDesktopAssignmentType: personalDesktopAssignmentType?

  @description('Allow users to start a deallocated session host on connect.')
  startVmOnConnect: bool

  @description('Place the host pool in the validation ring (preview features).')
  validationEnvironment: bool

  @description('Custom RDP properties string. Leave null for AVM defaults.')
  customRdpProperty: string?

  @description('Deploy an autoscale scaling plan for the host pool. Keep true to retain stack ownership when pausing autoscale.')
  deployScalingPlan: bool

  @description('Enable the deployed scaling plan association. Defaults to false for greenfield pilot acceptance. An authorized Core update enables it after independent Compute acceptance. False retains the plan and RBAC; keep deployScalingPlan true.')
  scalingPlanEnabled: bool?

  @description('Windows time-zone ID for scaling schedules. Defaults to "W. Europe Standard Time".')
  scalingPlanTimeZone: string?

  @description('Pooled autoscale schedules (ramp-up, peak, ramp-down, off-peak). Omitted schedules default to weekday and weekend business hours for Pooled pools.')
  scalingPlanSchedules: scalingSchedule[]?

  @minLength(1)
  @description('Optional. Tag key that excludes tagged session host VMs from the scaling plan, for example "AVDMaintenance". Not applied to VMs by the kit; the tag value is ignored. Excluded hosts are neither started nor stopped by Autoscale, can affect minimum-capacity calculations and need an operational owner to remove the tag. Omit for no exclusions.')
  scalingPlanExclusionTag: string?

  @description('Optional. Scheduled Agent Updates for the host pool. Omit to keep the host pool AVM default (Scheduled, Sunday 12:00 in session host local time). Align maintenanceWindowTimeZone with scalingPlanTimeZone when using a Maintenance scaling schedule.')
  agentUpdate: agentUpdateConfig?
}

@export()
@description('A subnet definition.')
type subnetConfig = {
  @description('Name of the subnet.')
  name: string

  @description('CIDR address prefix of the subnet.')
  addressPrefix: string
}

@export()
@sealed()
@description('Networking configuration. Greenfield creates a VNet; brownfield reuses an existing subnet.')
type networkConfig = {
  @description('Create a new virtual network and per-subnet NSGs (greenfield). When false, set existingSessionHostSubnetResourceId.')
  deployVirtualNetwork: bool

  @description('Explicit NSG name, required when deployVirtualNetwork is true.')
  networkSecurityGroupName: string?

  @description('Distinct workload NSG name required when Core creates a private endpoint subnet.')
  privateEndpointNetworkSecurityGroupName: string?

  @description('Name of the virtual network (greenfield).')
  vnetName: string?

  @description('Address space of the virtual network (greenfield).')
  addressPrefixes: array?

  @description('Session host subnet (greenfield).')
  sessionHostSubnet: subnetConfig?

  @description('Optional private endpoint subnet (greenfield).')
  privateEndpointSubnet: subnetConfig?

  @description('Existing session host subnet resource ID (brownfield).')
  existingSessionHostSubnetResourceId: string?
}

@export()
@description('Storage SKU options suitable for FSLogix Azure Files.')
type storageSkuName = 'Premium_LRS' | 'Premium_ZRS' | 'Standard_LRS' | 'Standard_ZRS' | 'Standard_GRS'
@export()
@description('FSLogix Azure Files storage configuration.')
type storageConfig = {
  @minLength(3)
  @maxLength(24)
  @description('Explicit globally unique account name, lowercase letters/numbers; required when FSLogix is deployed.')
  accountName: string?

  @description('Explicit dedicated identity name, required for workload-provisioned FSLogix CMK encryption.')
  encryptionIdentityName: string?

  @minLength(3)
  @maxLength(63)
  @description('FSLogix Azure Files share name. Defaults to "profiles"; also used for share RBAC, UNC outputs and backup protection.')
  shareName: string?

  @minLength(2)
  @maxLength(64)
  @description('FSLogix private endpoint name. Omit to retain the pinned AVM parent/service/index-derived name.')
  privateEndpointName: string?

  @description('Deploy the FSLogix Azure Files storage account and profiles share.')
  deployFslogix: bool

  @description('Storage SKU. Premium_ZRS provides zonal resilience where supported; Premium_LRS is a lower-cost non-zonal option.')
  skuName: storageSkuName

  @description('Default permission for all authenticated identities. Defaults to None for explicit group RBAC. Reader/Contributor are deliberate AD DS/Entra Domain Services exceptions for unsynced or computer-account access; restrictive NTFS ACLs remain required.')
  defaultSharePermission: ('None' | 'StorageFileDataSmbShareReader' | 'StorageFileDataSmbShareContributor')?

  @minValue(1)
  @maxValue(365)
  @description('Azure Files deleted-share retention in days. Defaults to 7; independent of snapshot backup, vault and Key Vault retention.')
  shareSoftDeleteRetentionDays: int?

  @description('Profiles file share quota in GB.')
  @minValue(100)
  fileShareQuotaGb: int

  @description('Allow public network access. Disable to require private endpoints.')
  allowPublicNetworkAccess: bool

  @description('Active Directory properties. Required only when identityProvider is ADDS.')
  adProperties: object?
}

@export()
@description('Identity / RBAC configuration. Grants AVD access and login rights to an Entra ID principal.')
type identityConfig = {
  @description('Object ID of the Entra ID group (or user) granted AVD desktop access. Use pilot-only entitlement for greenfield acceptance. Leave null/empty to skip users grants unless requireUsersGroup is enabled.')
  avdUsersGroupObjectId: string?

  @description('Require a nonempty users principal in Core. Production enables this; use a pilot group before production admission. Defaults to false for other scenarios.')
  requireUsersGroup: bool?

  @description('Principal type of the users principal. Defaults to Group.')
  principalType: ('Group' | 'User' | 'ServicePrincipal')?

  @description('Assign "Virtual Machine User Login" to the users principal. Only applied for Entra ID-joined hosts (identityProvider EntraID).')
  assignVmUserLogin: bool

  @description('Tenant object ID of the Azure Virtual Desktop service principal. Required for autoscale/Start VM. Standalone manages subscription autoscale RBAC; ALZ requires a platform-owned assignment.')
  avdServicePrincipalObjectId: string?
}

@export()
@description('OS image reference. Provide either a marketplace image (publisher/offer/sku) or a custom/gallery image resourceId.')
type imageReferenceConfig = {
  @description('Marketplace image publisher, e.g. "microsoftwindowsdesktop".')
  publisher: string?

  @description('Marketplace image offer, e.g. "windows-11".')
  offer: string?

  @description('Marketplace image SKU, e.g. "win11-26h2-avd".')
  sku: string?

  @description('Marketplace image version. Defaults to "latest".')
  version: string?

  @description('Resource ID of a custom or Azure Compute Gallery image. Takes precedence over marketplace fields.')
  resourceId: string?
}

@export()
@description('Host pool public access. EnabledForClientsOnly makes the session host path private; Disabled also requires private client connectivity through VPN/ExpressRoute and DNS.')
type hostPoolPublicNetworkAccessMode = 'Enabled' | 'Disabled' | 'EnabledForClientsOnly' | 'EnabledForSessionHostsOnly'

@export()
@description('Public network access mode for resources that only support a simple on/off (workspace, Key Vault).')
type publicNetworkAccessMode = 'Enabled' | 'Disabled'

@export()
@sealed()
@description('Private endpoints for AVD and the workload Key Vault. Requires a new or existing private endpoint subnet. Private client paths need VPN/ExpressRoute and DNS; in-VNet service paths do not.')
type privateLinkConfig = {
  @description('Enable AVD control-plane private endpoints. Does not control the independently enabled workload Key Vault endpoint.')
  enabled: bool

  @description('Brownfield: resource ID of an existing private endpoint subnet. Used when network.deployVirtualNetwork is false. Greenfield uses network.privateEndpointSubnet instead.')
  privateEndpointSubnetResourceId: string?

  @description('Create the workload Key Vault endpoint. Defaults to true when the vault is provisioned, independently of enabled. Requires a subnet and the selected DNS integration; false explicitly opts out of private-by-default.')
  keyVault: bool?

  @description('Create the host pool connection endpoint for the in-VNet session host reverse-connect path. Defaults to true when AVD Private Link is enabled.')
  hostPoolConnection: bool?

  @minLength(2)
  @maxLength(64)
  @description('Host pool connection private endpoint name. Omit to retain the pinned AVM parent/service/index-derived name.')
  hostPoolConnectionPrivateEndpointName: string?

  @description('Create the client-facing workspace feed endpoint. Requires client VPN/ExpressRoute and DNS. Defaults to false.')
  workspaceFeed: bool?

  @minLength(2)
  @maxLength(64)
  @description('Workspace feed private endpoint name. Omit to retain the pinned AVM parent/service/index-derived name.')
  workspaceFeedPrivateEndpointName: string?

  @description('Host pool public access. Defaults to Enabled. EnabledForClientsOnly makes only the session host path private; Disabled also requires private client connectivity.')
  hostPoolPublicNetworkAccess: hostPoolPublicNetworkAccessMode?

  @description('Public network access for the workspace. Default Enabled. Private clients need access to the feed and platform-owned global discovery endpoints.')
  workspacePublicNetworkAccess: publicNetworkAccessMode?

  @description('Workload Key Vault public access. Defaults to Disabled with a vault endpoint, Enabled without one. Explicit Enabled reopens public access when an endpoint is present.')
  keyVaultPublicNetworkAccess: publicNetworkAccessMode?
}

@export()
@description('Encryption type for the disk encryption set. Double encryption (platform + customer key) is recommended for Zero Trust.')
type diskEncryptionType = 'EncryptionAtRestWithCustomerKey' | 'EncryptionAtRestWithPlatformAndCustomerKeys'

@export()
@description('Zero Trust customer-managed key (CMK) encryption: RSA keys in Key Vault driving a Disk Encryption Set for the session host OS disks and (by default) CMK encryption of the FSLogix storage account. Secure-by-default.')
type encryptionConfig = {
  @minLength(3)
  @maxLength(24)
  @description('Explicit globally unique Key Vault name; required when this workload provisions the vault.')
  keyVaultName: string?

  @minLength(2)
  @maxLength(64)
  @description('Workload-owned Key Vault private endpoint name. Omit to retain the pinned AVM parent/service/index-derived name. Ignored for an external vault.')
  privateEndpointName: string?

  @minLength(1)
  @maxLength(127)
  @description('Owned disk CMK key name. Defaults to "avd-disk-cmk"; ignored for external key references.')
  diskKeyName: string?

  @minLength(1)
  @maxLength(127)
  @description('Owned FSLogix CMK key name. Defaults to "avd-storage-cmk"; ignored for external key references.')
  fslogixKeyName: string?

  @minValue(7)
  @maxValue(90)
  @description('Soft-delete and purge-protection retention for a workload-provisioned Key Vault. Defaults to 7 days; production uses 90. Immutable after vault creation; ignored for external vault references.')
  softDeleteRetentionInDays: int?

  @description('Explicit DES name, required when encryption is enabled.')
  diskEncryptionSetName: string?

  @description('Explicit dedicated disk CMK identity name, required when this workload provisions keys.')
  diskEncryptionIdentityName: string?

  @description('Enable customer-managed key encryption with per-purpose identities and keys, a Disk Encryption Set for OS disks and (by default) CMK encryption of FSLogix storage. Externally managed keys/identities are referenced when selected.')
  enabled: bool

  @description('Disk Encryption Set encryption type. Defaults to EncryptionAtRestWithPlatformAndCustomerKeys (double encryption).')
  diskEncryptionType: diskEncryptionType?

  @description('Also encrypt the FSLogix storage account with a customer-managed key. Defaults to true when encryption is enabled and FSLogix is deployed.')
  encryptFslogixStorage: bool?

  @description('RSA key size in bits for the customer-managed keys. Defaults to 4096.')
  keySize: (2048 | 3072 | 4096)?

  @description('Enable automatic rotation to the latest key version. Defaults to true.')
  autoRotationEnabled: bool?

  @description('Expiry for each key version as an ISO 8601 duration. Drives expiry-based auto-rotation. Defaults to P2Y (2 years).')
  keyExpiry: string?

  @description('Rotate the key this long before expiry (ISO 8601 duration). Defaults to P90D (90 days).')
  rotateBeforeExpiry: string?

  @description('Notify this long before expiry (ISO 8601 duration). Defaults to P30D (30 days).')
  notifyBeforeExpiry: string?
}

@export()
@description('Vault redundancy: ZoneRedundant stays in-region, LocallyRedundant has no zone resilience, GeoRedundant uses the paired region and permits Cross Region Restore. Fixed after the first protected item; does not relocate Azure Files snapshots.')
type backupRedundancy = 'ZoneRedundant' | 'GeoRedundant' | 'LocallyRedundant'

@export()
@description('A daily Azure Backup schedule + retention. All fields optional; sensible defaults are applied per policy.')
type backupSchedule = {
  @description('Local time the daily backup runs, "HH:mm" (minutes must be 00 or 30). VM default "23:00", file share default "23:30".')
  time: string?

  @description('Time zone the schedule runs in (Windows time-zone id). Defaults to "W. Europe Standard Time".')
  timeZone: string?

  @description('Number of days daily recovery points are retained. Defaults to 30.')
  @minValue(7)
  @maxValue(9999)
  dailyRetentionDays: int?

  @description('Optional weekly (Sunday) recovery-point retention in weeks for longer-term keeps. 0 (default) disables the weekly tier.')
  @minValue(0)
  @maxValue(5163)
  weeklyRetentionWeeks: int?
}

@export()
@description('Optional Azure Backup for Personal session hosts and FSLogix; Pooled hosts are excluded. Creates Enhanced V2 VM and Azure Files policies. Files snapshots remain in the source account.')
type backupConfig = {
  @description('Explicit Recovery Services Vault name, required when enabled.')
  vaultName: string?

  @minLength(1)
  @description('Enhanced VM backup policy name. Defaults to "avd-vm-daily"; used for Personal VM protection.')
  vmPolicyName: string?

  @minLength(1)
  @description('Azure Files backup policy name. Defaults to "avd-fileshare-daily"; used for FSLogix protection.')
  fileSharePolicyName: string?

  @description('Deploy the Recovery Services Vault and protect the in-scope resources.')
  enabled: bool

  @description('Vault redundancy. Defaults to ZoneRedundant. GeoRedundant enables paired-region vault replication, not off-site replication of Azure Files snapshots.')
  redundancy: backupRedundancy?

  @description('Enable Cross Region Restore (restore in the Azure paired region). Only valid with GeoRedundant. Defaults to false.')
  crossRegionRestore: bool?

  @description('Soft-delete retention for deleted backup data, in days (14-180). Defaults to 14.')
  @minValue(14)
  @maxValue(180)
  softDeleteRetentionDays: int?

  @description('Require Personal VM protection in independent Compute batches. Core publishes this intent and owns the policy, not VM enrollment. Pooled hosts are never backed up. Defaults to true.')
  protectSessionHosts: bool?

  @description('Back up the FSLogix profiles Azure Files share. Applies when FSLogix storage is deployed. Defaults to true.')
  protectFslogix: bool?

  @description('Schedule + retention for the VM (Personal host) backup policy. Defaults: 23:00 W. Europe, 30 days daily.')
  vm: backupSchedule?

  @description('Schedule + retention for the Azure File Share backup policy. Defaults: 23:30 W. Europe, 30 days daily.')
  fileShare: backupSchedule?
}

@export()
@description('Deployment integration mode. alzIntegrated (the documented default) consumes platform-owned resources by reference and deploys none of them; standalone may provision workload-level supporting resources while preserving identical security defaults.')
type deploymentMode = 'alzIntegrated' | 'standalone'

@export()
@description('Per-dependency reference or provision intent. Core uses keyVault references to select external CMK dependencies.')
type dependencyOverride = {
  @description('Which dependency this override applies to.')
  dependency: 'keyVault' | 'identity'

  @description('reference consumes existing resources; provision requests workload ownership. Platform-owned infrastructure is never created.')
  action: 'reference' | 'provision'

  @description('Optional resource ID recording dependency intent. Concrete resource selection uses network and platformReferences; this field does not wire a resource by itself.')
  resourceId: string?
}

@export()
@description('App Attach endpoint DNS registration owner. acceleratorManaged creates zone-group associations into referenced zones. platformPolicyManaged leaves associations to platform governance.')
type privateEndpointDnsRegistrationOwnership = 'acceleratorManaged' | 'platformPolicyManaged'

@export()
@sealed()
@description('Top-level deployment-mode control. mode sets secure defaults; dependencyOverrides refine individual dependencies for partial landing zones.')
type deploymentConfig = {
  @description('Primary deployment mode. When applied as a parameter in orchestration it defaults to alzIntegrated; the existing standalone baseline sets standalone explicitly.')
  mode: deploymentMode

  @description('Dependency intent overrides. keyVault reference selects external CMK dependencies.')
  dependencyOverrides: dependencyOverride[]?

  @description('Standalone only. Defaults to stackManaged. Choose externallyManaged when the subscription-scope Desktop Virtualization Power On Off Contributor assignment is provisioned before pooled autoscale and owned outside the Core stacks. ALZ always requires external ownership.')
  standaloneAutoscaleRbacOwnership: ('stackManaged' | 'externallyManaged')?
}

@export()
@sealed()
@description('References to platform-team-owned resources consumed in alzIntegrated mode. Every field is an optional full Azure resource ID supplied by the customer/platform; none are deployed by the accelerator and none are hardcoded.')
type platformReferences = {
  @description('Hub VNet reference metadata. Core does not create peering or otherwise consume this field.')
  hubVirtualNetworkResourceId: string?

  @description('Existing Key Vault ID for active CMK purposes with a keyVault reference override. Otherwise a workload-owned vault is provisioned in either mode.')
  existingKeyVaultResourceId: string?

  @description('Backward-compatible single customer-managed key resource ID. Used only as a fallback when exactly one CMK purpose is active; when multiple purposes are enabled each MUST be addressed distinctly via existingKeyResourceIds (no shared key).')
  existingKeyResourceId: string?

  @description('Existing CMK key IDs keyed by disk or fslogix. Required per active purpose with a keyVault reference override; takes precedence over existingKeyResourceId.')
  existingKeyResourceIds: { *: string }?

  @description('Existing encryption identity IDs keyed by disk or fslogix. Each must already hold Key Vault Crypto Service Encryption User on its corresponding key. No external key RBAC is created.')
  existingEncryptionIdentityResourceIds: { *: string }?

  @description('User-assigned identity reference metadata. Core does not consume this list; CMK identities use existingEncryptionIdentityResourceIds.')
  existingUserAssignedIdentityResourceIds: string[]?
}

@export()
@discriminator('mode')
@description('Private DNS ownership and endpoint registration, independent of deployment mode and VNet ownership.')
type privateDnsConfig = managedPrivateDns | existingPrivateDns | policyPrivateDns

@sealed()
type managedPrivateDns = {
  mode: 'managed'
}

@sealed()
type existingPrivateDns = {
  mode: 'existing'

  @description('Full resource IDs of the existing private DNS zones. Only services with a private endpoint need an ID.')
  zoneResourceIds: existingPrivateDnsZones
}

@sealed()
type policyPrivateDns = {
  mode: 'policy'
}

@sealed()
type existingPrivateDnsZones = {
  @minLength(1)
  @description('Azure Files private DNS zone: privatelink.file.<Azure environment storage suffix>.')
  file: string?

  @minLength(1)
  @description('Key Vault private DNS zone: privatelink.vaultcore.azure.net.')
  vault: string?

  @minLength(1)
  @description('Shared host pool connection and workspace feed zone: privatelink.wvd.microsoft.com.')
  wvd: string?
}
