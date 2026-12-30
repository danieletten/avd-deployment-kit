metadata name = 'AVD Modern - Baseline'
metadata description = 'Modern, lean Azure Virtual Desktop baseline deployed at subscription scope and intended to be deployed as a deployment stack. Composes Azure Verified Modules from the public registry.'

targetScope = 'subscription'

import {
  monitoringConfig
  managementPlaneConfig
  networkConfig
  storageConfig
  identityConfig
  encryptionConfig
  privateLinkConfig
  privateDnsConfig
  backupConfig
  identityServiceProvider
  avdMetadataRegion
  tagsType
  deploymentConfig
  platformReferences as platformReferencesType
} from './types.bicep'

import { mergeTags } from 'modules/tags.bicep'

@description('Required. Primary Azure region for the AVD workload (session hosts, storage, networking).')
param location string

@description('Required. Geographical AVD metadata region. When different from location, metadata uses resourceGroupAvdMetadata. Does not enable Regional Host Pools.')
param avdMetadataLocation avdMetadataRegion

@description('Optional. Identity provider for session hosts and Azure Files. Defaults to EntraID.')
param identityProvider identityServiceProvider = 'EntraID'

@description('Optional. Integration mode; defaults to alzIntegrated. Active CMK purposes use a workload-owned Key Vault in either mode unless a keyVault reference override is selected.')
param deploymentMode deploymentConfig = {
  mode: 'alzIntegrated'
}

@description('Optional. Full IDs of externally owned dependencies. Key Vault, key and encryption-identity references are consumed only with an active CMK purpose and a keyVault reference override. Diagnostics select their workspace through monitoring.')
param platformReferences platformReferencesType = {}

@minLength(1)
@description('Required. Workload-owned AVD control group. Existing workload groups may be redeclared and stack-managed.')
param resourceGroupAvd string

@description('Optional when regions match. Required, distinct workload-owned AVD metadata group when avdMetadataLocation differs from location. Declared in avdMetadataLocation only in that case.')
param resourceGroupAvdMetadata string = ''

@minLength(1)
@description('Required. Workload-owned Compute group, always retained by Core for independent Compute stacks.')
param resourceGroupCompute string

@minLength(1)
@description('Required. Workload-owned Storage group; declared only when needed.')
param resourceGroupStorage string

@minLength(1)
@description('Required. Workload-owned Network group; not declared when network resources are all external. Never supply a platform group.')
param resourceGroupNetwork string

@description('Required. Management plane configuration (workspace, host pool, application groups, scaling plan).')
param managementPlane managementPlaneConfig

@description('Required. Networking configuration (greenfield VNet or brownfield existing subnet).')
param network networkConfig

@description('Required. Select managed workload zones, existing zones by full ID, or Azure Policy endpoint registration.')
param privateDns privateDnsConfig

@description('Required. FSLogix Azure Files storage configuration.')
param storage storageConfig

@description('Optional. User access and AVD service-principal RBAC configuration. An empty avdUsersGroupObjectId skips user grants unless requireUsersGroup applies.')
param rbac identityConfig = {
  assignVmUserLogin: false
}

@description('Optional. Customer-managed key encryption for session host OS disks and, by default, FSLogix storage. Enabled by default; set enabled to false for platform-managed keys.')
param encryption encryptionConfig = {
  enabled: true
}

@description('Required. Explicit monitoring configuration. Choose whether to deploy or reference a Log Analytics workspace. Diagnostic settings, including audit logs for a Core-owned Key Vault, default to enabled in standalone and disabled in alzIntegrated. Disable all three features for platform-managed monitoring without a workspace reference.')
param monitoring monitoringConfig

@description('Optional. AVD control-plane Private Link, disabled by default. Workload Key Vault private endpoints are independent and enabled by default; FSLogix private connectivity uses network and storage. Private client paths require VPN/ExpressRoute and DNS.')
param privateLink privateLinkConfig = {
  enabled: false
}

@description('Optional. Tags applied to all deployed resources.')
param tags tagsType = {}

@description('Optional. Azure Backup for Personal session hosts and the FSLogix share; Pooled hosts are excluded. Disabled by default. Vault redundancy defaults to ZoneRedundant; Files snapshots remain in the source account.')
param backup backupConfig = {
  enabled: false
}

var deployAvdMetadataGroup = avdMetadataLocation != location

var isAlzIntegrated = deploymentMode.mode == 'alzIntegrated'
var dependencyOverrides = deploymentMode.?dependencyOverrides ?? []

var referencedDependencies = map(
  filter(dependencyOverrides, override => override.action == 'reference'),
  override => override.dependency
)
var cmkEnabled = encryption.enabled
var encryptStorageCmk = cmkEnabled && (encryption.?encryptFslogixStorage ?? true) && storage.deployFslogix
var anyActiveCmkPurpose = cmkEnabled || encryptStorageCmk
var diskCmkKeyName = encryption.?diskKeyName ?? 'avd-disk-cmk'
var storageCmkKeyName = encryption.?fslogixKeyName ?? 'avd-storage-cmk'
var cmkKeySize = encryption.?keySize ?? 4096

var referenceKeyVault = contains(referencedDependencies, 'keyVault')
var deployKeyVault = anyActiveCmkPurpose && !referenceKeyVault

var platformKeyVaultResourceId = platformReferences.?existingKeyVaultResourceId ?? ''

var activeCmkPurposeCount = (cmkEnabled ? 1 : 0) + (encryptStorageCmk ? 1 : 0)
var singularKeyFallback = (activeCmkPurposeCount == 1) ? (platformReferences.?existingKeyResourceId ?? '') : ''
var platformDiskKeyResourceId = platformReferences.?existingKeyResourceIds.?disk ?? singularKeyFallback
var platformFslogixKeyResourceId = platformReferences.?existingKeyResourceIds.?fslogix ?? singularKeyFallback
var platformDiskKeyName = empty(platformDiskKeyResourceId) ? '' : last(split(platformDiskKeyResourceId, '/'))
var platformFslogixKeyName = empty(platformFslogixKeyResourceId) ? '' : last(split(platformFslogixKeyResourceId, '/'))

var platformDiskIdentityResourceId = platformReferences.?existingEncryptionIdentityResourceIds.?disk ?? ''
var platformFslogixIdentityResourceId = platformReferences.?existingEncryptionIdentityResourceIds.?fslogix ?? ''

// Guard reasons become missing object keys at deployment time, failing closed without Azure discovery.
var cmkMissingReason = !deployKeyVault && cmkEnabled && empty(platformKeyVaultResourceId)
  ? 'keyVaultReference_requires_platformReferences_existingKeyVaultResourceId'
  : (!deployKeyVault && cmkEnabled && (empty(platformDiskKeyResourceId) || empty(platformDiskIdentityResourceId))
      ? 'keyVaultReference_disk_CMK_requires_existingKeyResourceIds_disk_and_existingEncryptionIdentityResourceIds_disk'
      : (!deployKeyVault && encryptStorageCmk && (empty(platformFslogixKeyResourceId) || empty(platformFslogixIdentityResourceId))
          ? 'keyVaultReference_fslogix_CMK_requires_existingKeyResourceIds_fslogix_and_existingEncryptionIdentityResourceIds_fslogix'
          : 'resolved'))
var cmkReferenceGuardKey = cmkMissingReason

var cmkRotationPolicy = {
  attributes: {
    expiryTime: encryption.?keyExpiry ?? 'P2Y'
  }
  lifetimeActions: [
    {
      action: { type: 'rotate' }
      trigger: { timeBeforeExpiry: encryption.?rotateBeforeExpiry ?? 'P90D' }
    }
    {
      action: { type: 'notify' }
      trigger: { timeBeforeExpiry: encryption.?notifyBeforeExpiry ?? 'P30D' }
    }
  ]
}

var cmkKeys = concat(
  cmkEnabled
    ? [
        {
          name: diskCmkKeyName
          kty: 'RSA'
          keySize: cmkKeySize
          rotationPolicy: cmkRotationPolicy
          roleAssignments: [
            {
              principalId: diskEncryptionIdentityPrincipalId
              roleDefinitionIdOrName: 'Key Vault Crypto Service Encryption User'
              principalType: 'ServicePrincipal'
            }
          ]
        }
      ]
    : [],
  encryptStorageCmk
    ? [
        {
          name: storageCmkKeyName
          kty: 'RSA'
          keySize: cmkKeySize
          rotationPolicy: cmkRotationPolicy
          roleAssignments: [
            {
              principalId: storageEncryptionIdentityPrincipalId
              roleDefinitionIdOrName: 'Key Vault Crypto Service Encryption User'
              principalType: 'ServicePrincipal'
            }
          ]
        }
      ]
    : []
)

// Resource-group tags must be start-time-known; a nested module output would cause BCP120.
var commonTags = mergeTags('avd', tags.environment, identityProvider, tags)

var hasGreenfieldPeSubnet = network.deployVirtualNetwork && (network.?privateEndpointSubnet != null)
var existingPeSubnet = network.deployVirtualNetwork ? '' : (privateLink.?privateEndpointSubnetResourceId ?? '')
var hasPeSubnet = hasGreenfieldPeSubnet || !empty(existingPeSubnet)

// The workload vault stays private-by-default independently of AVD control-plane Private Link.
var peKeyVault = deployKeyVault && (privateLink.?keyVault ?? true)
var peHostPool = privateLink.enabled && (privateLink.?hostPoolConnection ?? true)
var peFeed = privateLink.enabled && (privateLink.?workspaceFeed ?? false)
var anyAvdPe = peHostPool || peFeed
var peFiles = storage.deployFslogix && hasPeSubnet
var requiresPeSubnet = peKeyVault || anyAvdPe || (storage.deployFslogix && !storage.allowPublicNetworkAccess)

var peSubnetResourceId = hasGreenfieldPeSubnet
  ? networking!.outputs.privateEndpointSubnetResourceId
  : existingPeSubnet

var manageDns = privateDns.mode == 'managed'
var useExistingDns = privateDns.mode == 'existing'
var createFileDnsZone = manageDns && peFiles
var createKvDnsZone = manageDns && peKeyVault
var createAvdDnsZone = manageDns && anyAvdPe
var deployPrivateDns = createFileDnsZone || createKvDnsZone || createAvdDnsZone

var existingZones = privateDns.?zoneResourceIds
var existingFileZoneId = existingZones.?file ?? ''
var existingVaultZoneId = existingZones.?vault ?? ''
var existingWvdZoneId = existingZones.?wvd ?? ''

var fileDnsZoneId = createFileDnsZone
  ? privateDnsDeployment!.outputs.fileStoragePrivateDnsZoneResourceId
  : (useExistingDns && peFiles ? existingFileZoneId : '')
var kvDnsZoneId = createKvDnsZone
  ? privateDnsDeployment!.outputs.keyVaultPrivateDnsZoneResourceId
  : (useExistingDns && peKeyVault ? existingVaultZoneId : '')
var avdDnsZoneId = createAvdDnsZone
  ? privateDnsDeployment!.outputs.avdPrivateDnsZoneResourceId
  : (useExistingDns && anyAvdPe ? existingWvdZoneId : '')

func hasPlaceholder(id string) bool => contains(id, '<') || contains(id, '>')

func isServiceDnsZoneId(zoneId string, zoneName string) bool => !contains([
  length(split(zoneId, '/')) == 9
  startsWith(toLower(zoneId), '/subscriptions/')
  toLower(split(zoneId, '/')[?3] ?? '') == 'resourcegroups'
  !empty(split(zoneId, '/')[?2] ?? '')
  !empty(split(zoneId, '/')[?4] ?? '')
  endsWith(toLower(zoneId), '/providers/microsoft.network/privatednszones/${zoneName}')
], false)

var existingPeSubnetParts = split(existingPeSubnet, '/')
var existingPeSubnetValid = !contains([
  length(existingPeSubnetParts) == 11
  startsWith(toLower(existingPeSubnet), '/subscriptions/')
  toLower(existingPeSubnetParts[?3] ?? '') == 'resourcegroups'
  toLower(existingPeSubnetParts[?5] ?? '') == 'providers'
  toLower(existingPeSubnetParts[?6] ?? '') == 'microsoft.network'
  toLower(existingPeSubnetParts[?7] ?? '') == 'virtualnetworks'
  toLower(existingPeSubnetParts[?9] ?? '') == 'subnets'
  !empty(existingPeSubnetParts[?2] ?? '')
  !empty(existingPeSubnetParts[?4] ?? '')
  !empty(existingPeSubnetParts[?8] ?? '')
  !empty(last(existingPeSubnetParts))
], false)

var hostPoolPublicNetworkAccess = privateLink.?hostPoolPublicNetworkAccess ?? 'Enabled'
var workspacePublicNetworkAccess = privateLink.?workspacePublicNetworkAccess ?? (privateLink.enabled ? 'Enabled' : null)

var privateEndpointGuardReason = !peHostPool && hostPoolPublicNetworkAccess != 'Enabled'
  ? 'restricted_hostPoolPublicNetworkAccess_requires_privateLink_enabled_and_hostPoolConnection'
  : !peFeed && workspacePublicNetworkAccess == 'Disabled'
    ? 'disabled_workspacePublicNetworkAccess_requires_privateLink_enabled_and_workspaceFeed'
    : hasPlaceholder(privateLink.?privateEndpointSubnetResourceId ?? '')
      ? 'replace_placeholders_in_privateLink_privateEndpointSubnetResourceId'
      : endpointSubnetGuardReason

var endpointSubnetGuardReason = requiresPeSubnet && !hasPeSubnet
  ? 'private_endpoints_require_network_privateEndpointSubnet_or_privateLink_privateEndpointSubnetResourceId'
  : hasGreenfieldPeSubnet && (empty(trim(network.?privateEndpointSubnet.?name ?? '')) || empty(trim(network.?privateEndpointSubnet.?addressPrefix ?? '')))
    ? 'network_privateEndpointSubnet_requires_name_and_addressPrefix'
    : !network.deployVirtualNetwork && (requiresPeSubnet || peFiles) && !existingPeSubnetValid
      ? 'privateLink_privateEndpointSubnetResourceId_requires_full_virtual_network_subnet_ID'
      : 'resolved'

var dnsRegistrationGuardReason = hasPlaceholder(existingFileZoneId) || hasPlaceholder(existingVaultZoneId) || hasPlaceholder(existingWvdZoneId)
  ? 'replace_placeholders_in_privateDns_zoneResourceIds'
  : !useExistingDns
    ? 'resolved'
    : peFiles && !isServiceDnsZoneId(existingFileZoneId, 'privatelink.file.${environment().suffixes.storage}')
      ? 'privateDns_zoneResourceIds_file_requires_full_privatelink_file_zone_ID_for_FSLogix'
      : peKeyVault && !isServiceDnsZoneId(existingVaultZoneId, 'privatelink.vaultcore.azure.net')
        ? 'privateDns_zoneResourceIds_vault_requires_full_privatelink_vaultcore_azure_net_zone_ID'
        : anyAvdPe && !isServiceDnsZoneId(existingWvdZoneId, 'privatelink.wvd.microsoft.com')
          ? 'privateDns_zoneResourceIds_wvd_requires_full_privatelink_wvd_microsoft_com_zone_ID'
          : 'resolved'

func dnsZoneGroup(zoneId string) object => {
  privateDnsZoneGroupConfigs: [
    {
      privateDnsZoneResourceId: zoneId
    }
  ]
}

var hostPoolPrivateEndpoints = peHostPool
  ? [
      {
        name: privateLink.?hostPoolConnectionPrivateEndpointName
        service: 'connection'
        subnetResourceId: peSubnetResourceId
        resourceGroupResourceId: avdResourceGroup.id
        privateDnsZoneGroup: empty(avdDnsZoneId) ? null : dnsZoneGroup(avdDnsZoneId)
      }
    ]
  : []

var workspacePrivateEndpoints = peFeed
  ? [
      {
        name: privateLink.?workspaceFeedPrivateEndpointName
        service: 'feed'
        subnetResourceId: peSubnetResourceId
        resourceGroupResourceId: avdResourceGroup.id
        privateDnsZoneGroup: empty(avdDnsZoneId) ? null : dnsZoneGroup(avdDnsZoneId)
      }
    ]
  : []

var keyVaultPrivateEndpoints = peKeyVault
  ? [
      {
        name: encryption.?privateEndpointName
        service: 'vault'
        subnetResourceId: peSubnetResourceId
        privateDnsZoneGroup: empty(kvDnsZoneId) ? null : dnsZoneGroup(kvDnsZoneId)
      }
    ]
  : []

var keyVaultPublicNetworkAccess = peKeyVault ? (privateLink.?keyVaultPublicNetworkAccess ?? 'Disabled') : 'Enabled'

var agentUpdate = managementPlane.?agentUpdate
var agentUpdateGuardReason = agentUpdate.?type == 'Scheduled' && (empty(agentUpdate.?maintenanceWindows ?? []) || (!(agentUpdate.?useSessionHostLocalTime ?? false) && empty(agentUpdate.?maintenanceWindowTimeZone ?? '')))
  ? 'managementPlane_agentUpdate_scheduled_requires_maintenanceWindows_and_maintenanceWindowTimeZone_unless_useSessionHostLocalTime'
  : 'resolved'
var scalingPlanSchedules = managementPlane.?scalingPlanSchedules
var hasEmptyScalingPlanSchedules = scalingPlanSchedules != null && empty(scalingPlanSchedules ?? [])
var scalingPlanGuardReason = !managementPlane.deployScalingPlan
  ? 'resolved'
  : managementPlane.hostPoolType != 'Pooled'
      ? 'managementPlane_deployScalingPlan_requires_Pooled__set_deployScalingPlan_false_for_Personal'
      : hasEmptyScalingPlanSchedules
          ? 'managementPlane_scalingPlanSchedules_must_be_omitted_or_nonempty_when_deployScalingPlan_is_true'
          : empty(managementPlane.?scalingPlanName ?? '')
              ? 'managementPlane_requires_scalingPlanName'
              : 'resolved'
var deployComputeRbac = identityProvider == 'EntraID' && rbac.assignVmUserLogin && !empty(rbac.?avdUsersGroupObjectId ?? '')
var deployStorageGroup = storage.deployFslogix
var deployNetworkGroup = network.deployVirtualNetwork || deployPrivateDns
var peNsgName = trim(network.?privateEndpointNetworkSecurityGroupName ?? '')
var invalidPeNsg = hasGreenfieldPeSubnet && (empty(peNsgName) || toLower(peNsgName) == toLower(trim(network.?networkSecurityGroupName ?? '')))

var configurationGuardReason = deployAvdMetadataGroup && (empty(resourceGroupAvdMetadata) || contains(
    map([resourceGroupAvd, resourceGroupCompute, resourceGroupStorage, resourceGroupNetwork], name => toLower(name)),
    toLower(resourceGroupAvdMetadata)
  ))
  ? 'avdMetadataLocation_requires_a_distinct_resourceGroupAvdMetadata'
  : !hasLogAnalyticsWorkspace && (deployDiagnosticSettings || deployDataCollectionRule)
      ? 'monitoring_diagnosticSettings_or_dataCollectionRule_requires_deployLogAnalytics_or_existingLogAnalyticsWorkspaceResourceId'
      : (rbac.?requireUsersGroup ?? false) && empty(rbac.?avdUsersGroupObjectId ?? '')
          ? 'rbac_requires_avdUsersGroupObjectId__use_pilot_entitlement_for_greenfield'
          : monitoring.deployLogAnalytics && empty(monitoring.?workspaceName ?? '')
              ? 'monitoring_requires_workspaceName'
              : deployDataCollectionRule && empty(monitoring.?dataCollectionRuleName ?? '')
                  ? 'monitoring_requires_dataCollectionRuleName'
                  : scalingPlanGuardReason != 'resolved'
                      ? scalingPlanGuardReason
                      : network.deployVirtualNetwork && (empty(network.?vnetName ?? '') || empty(network.?networkSecurityGroupName ?? '') || empty(network.?addressPrefixes ?? []) || network.?sessionHostSubnet == null)
                          ? 'network_requires_vnetName_networkSecurityGroupName_addressPrefixes_sessionHostSubnet'
                          : storage.deployFslogix && empty(storage.?accountName ?? '')
                              ? 'storage_requires_accountName'
                              : encryptStorageCmk && deployKeyVault && empty(storage.?encryptionIdentityName ?? '')
                                  ? 'storage_requires_encryptionIdentityName'
                                  : deployKeyVault && empty(encryption.?keyVaultName ?? '')
                                      ? 'encryption_requires_keyVaultName'
                                      : cmkEnabled && empty(encryption.?diskEncryptionSetName ?? '')
                                          ? 'encryption_requires_diskEncryptionSetName'
                                          : cmkEnabled && deployKeyVault && empty(encryption.?diskEncryptionIdentityName ?? '')
                                              ? 'encryption_requires_diskEncryptionIdentityName'
                                              : backup.enabled && empty(backup.?vaultName ?? '')
                                                  ? 'backup_requires_vaultName'
                                                  : invalidPeNsg
                                                      ? 'privateEndpointSubnet_requires_distinct_privateEndpointNetworkSecurityGroupName'
                                                      : agentUpdateGuardReason

var foundationGuardKey = configurationGuardReason != 'resolved'
  ? configurationGuardReason
  : (managementPlane.startVmOnConnect || scalingPlanWillDeploy) && empty(avdServicePrincipalObjectId)
      ? 'power_management_requires_avdServicePrincipalObjectId'
      : (dnsRegistrationGuardReason != 'resolved'
          ? dnsRegistrationGuardReason
          : (privateEndpointGuardReason != 'resolved' ? privateEndpointGuardReason : cmkReferenceGuardKey))

// Anchor guards on the always-evaluated group name so conditional resources cannot bypass them.
var resolvedAvdResourceGroupName = {
  resolved: resourceGroupAvd
}[foundationGuardKey]

resource avdResourceGroup 'Microsoft.Resources/resourceGroups@2025-04-01' = {
  name: resolvedAvdResourceGroupName
  location: location
  tags: commonTags
}

resource avdMetadataResourceGroup 'Microsoft.Resources/resourceGroups@2025-04-01' = if (deployAvdMetadataGroup) {
  name: resourceGroupAvdMetadata
  location: avdMetadataLocation
  tags: commonTags
}

var avdMetadataResourceGroupName = deployAvdMetadataGroup ? avdMetadataResourceGroup.name : avdResourceGroup.name

resource computeResourceGroup 'Microsoft.Resources/resourceGroups@2025-04-01' = {
  name: resourceGroupCompute
  location: location
  tags: commonTags
}

resource storageResourceGroup 'Microsoft.Resources/resourceGroups@2025-04-01' = if (deployStorageGroup) {
  name: resourceGroupStorage
  location: location
  tags: commonTags
  dependsOn: [avdResourceGroup]
}

resource networkResourceGroup 'Microsoft.Resources/resourceGroups@2025-04-01' = if (deployNetworkGroup) {
  name: resourceGroupNetwork
  location: location
  tags: commonTags
  dependsOn: [avdResourceGroup]
}

module monitoringDeployment 'modules/monitoring.bicep' = if (monitoring.deployLogAnalytics) {
  scope: avdResourceGroup
  name: 'avd-monitoring'
  params: {
    workspaceName: monitoring.?workspaceName ?? ''
    location: location
    retentionInDays: monitoring.?retentionInDays ?? 90
    dailyQuotaGb: monitoring.?dailyQuotaGb ?? '-1'
    tags: commonTags
  }
}

var logAnalyticsWorkspaceResourceId = monitoring.deployLogAnalytics
  ? monitoringDeployment!.outputs.workspaceResourceId
  : (monitoring.?existingLogAnalyticsWorkspaceResourceId ?? '')

var hasLogAnalyticsWorkspace = monitoring.deployLogAnalytics || !empty(monitoring.?existingLogAnalyticsWorkspaceResourceId ?? '')
var deployDiagnosticSettings = monitoring.?deployDiagnosticSettings ?? !isAlzIntegrated
var deployDataCollectionRule = monitoring.?deployDataCollectionRule ?? hasLogAnalyticsWorkspace
var diagnosticWorkspaceResourceId = deployDiagnosticSettings ? logAnalyticsWorkspaceResourceId : ''

module dataCollectionRuleDeployment 'modules/monitoring-agent.bicep' = if (deployDataCollectionRule) {
  scope: avdResourceGroup
  name: 'avd-monitoring-agent'
  params: {
    dataCollectionRuleName: monitoring.?dataCollectionRuleName ?? ''
    logAnalyticsWorkspaceResourceId: logAnalyticsWorkspaceResourceId
    location: location
    tags: commonTags
  }
  dependsOn: [
    managementPlaneDeployment
  ]
}

var dataCollectionRuleResourceId = deployDataCollectionRule
  ? dataCollectionRuleDeployment!.outputs.dataCollectionRuleResourceId
  : ''

module diskEncryptionIdentityDeployment 'br/public:avm/res/managed-identity/user-assigned-identity:0.6.0' = if (cmkEnabled && deployKeyVault) {
  scope: computeResourceGroup
  name: 'avd-disk-encryption-identity'
  params: {
    name: encryption.?diskEncryptionIdentityName ?? ''
    location: location
    tags: commonTags
  }
}

module storageEncryptionIdentityDeployment 'br/public:avm/res/managed-identity/user-assigned-identity:0.6.0' = if (encryptStorageCmk && deployKeyVault) {
  scope: storageResourceGroup
  name: 'avd-storage-encryption-identity'
  params: {
    name: storage.?encryptionIdentityName ?? ''
    location: location
    tags: commonTags
  }
}

var diskEncryptionIdentityResourceId = !cmkEnabled
  ? ''
  : (deployKeyVault ? diskEncryptionIdentityDeployment!.outputs.resourceId : platformDiskIdentityResourceId)
var diskEncryptionIdentityPrincipalId = (cmkEnabled && deployKeyVault)
  ? diskEncryptionIdentityDeployment!.outputs.principalId
  : ''
var storageEncryptionIdentityResourceId = !encryptStorageCmk
  ? ''
  : (deployKeyVault ? storageEncryptionIdentityDeployment!.outputs.resourceId : platformFslogixIdentityResourceId)
var storageEncryptionIdentityPrincipalId = (encryptStorageCmk && deployKeyVault)
  ? storageEncryptionIdentityDeployment!.outputs.principalId
  : ''

module keyVault 'br/public:avm/res/key-vault/vault:0.15.0' = if (deployKeyVault) {
  scope: avdResourceGroup
  name: 'avd-keyvault'
  params: {
    name: encryption.?keyVaultName ?? ''
    location: location
    sku: 'standard'
    enableRbacAuthorization: true
    enablePurgeProtection: true
    enableSoftDelete: true
    softDeleteRetentionInDays: encryption.?softDeleteRetentionInDays ?? 7
    keys: cmkKeys
    publicNetworkAccess: keyVaultPublicNetworkAccess
    privateEndpoints: empty(keyVaultPrivateEndpoints) ? null : keyVaultPrivateEndpoints
    diagnosticSettings: deployDiagnosticSettings
      ? [
          {
            name: 'avd-keyvault-audit'
            workspaceResourceId: diagnosticWorkspaceResourceId
            logAnalyticsDestinationType: 'Dedicated'
            logCategoriesAndGroups: [
              {
                category: 'AuditEvent'
              }
            ]
          }
        ]
      : null
    tags: commonTags
  }
}

var effectiveKeyVaultResourceId = !anyActiveCmkPurpose
  ? ''
  : (deployKeyVault ? keyVault!.outputs.resourceId : platformKeyVaultResourceId)

module diskEncryptionDeployment 'modules/disk-encryption.bicep' = if (cmkEnabled) {
  scope: computeResourceGroup
  name: 'avd-disk-encryption'
  params: {
    diskEncryptionSetName: encryption.?diskEncryptionSetName ?? ''
    userAssignedIdentityResourceId: diskEncryptionIdentityResourceId
    keyVaultResourceId: effectiveKeyVaultResourceId
    keyName: deployKeyVault ? diskCmkKeyName : platformDiskKeyName
    encryptionType: encryption.?diskEncryptionType ?? 'EncryptionAtRestWithPlatformAndCustomerKeys'
    autoRotationEnabled: encryption.?autoRotationEnabled ?? true
    location: location
    tags: commonTags
  }
}

var diskEncryptionSetResourceId = cmkEnabled ? diskEncryptionDeployment!.outputs.diskEncryptionSetResourceId : ''

// AVD validates power-management access when creating a scaling plan, so RBAC must deploy first.
var avdServicePrincipalObjectId = rbac.?avdServicePrincipalObjectId ?? ''
var scalingPlanWillDeploy = managementPlane.deployScalingPlan && scalingPlanGuardReason == 'resolved'
var assignAvdPowerRbac = scalingPlanGuardReason == 'resolved' && !empty(avdServicePrincipalObjectId) && (managementPlane.startVmOnConnect || scalingPlanWillDeploy)
var stackManagesAutoscaleRbac = !isAlzIntegrated && (deploymentMode.?standaloneAutoscaleRbacOwnership ?? 'stackManaged') == 'stackManaged'

module avdPowerRbacDeployment 'modules/avd-power-rbac.bicep' = if (assignAvdPowerRbac && !scalingPlanWillDeploy) {
  scope: computeResourceGroup
  name: 'avd-power-rbac'
  params: {
    avdServicePrincipalObjectId: avdServicePrincipalObjectId
  }
}

module autoscaleRbacDeployment 'modules/avd-autoscale-rbac.bicep' = if (assignAvdPowerRbac && scalingPlanWillDeploy && stackManagesAutoscaleRbac) {
  name: 'avd-autoscale-rbac'
  params: {
    avdServicePrincipalObjectId: avdServicePrincipalObjectId
  }
}

module managementPlaneDeployment 'modules/management-plane.bicep' = {
  scope: resourceGroup(avdMetadataResourceGroupName)
  name: 'avd-management-plane'
  params: {
    workspaceName: managementPlane.workspaceName
    hostPoolName: managementPlane.hostPoolName
    desktopApplicationGroupName: managementPlane.desktopApplicationGroupName
    config: managementPlane
    rbac: rbac
    location: avdMetadataLocation
    identityProvider: identityProvider
    logAnalyticsWorkspaceResourceId: diagnosticWorkspaceResourceId
    hostPoolPrivateEndpoints: hostPoolPrivateEndpoints
    workspacePrivateEndpoints: workspacePrivateEndpoints
    hostPoolPublicNetworkAccess: hostPoolPublicNetworkAccess
    workspacePublicNetworkAccess: workspacePublicNetworkAccess
    tags: commonTags
  }
  dependsOn: [
    avdPowerRbacDeployment
    autoscaleRbacDeployment
  ]
}

module networking 'modules/networking.bicep' = if (network.deployVirtualNetwork) {
  scope: networkResourceGroup
  name: 'avd-networking'
  params: {
    config: network
    location: location
    networkSecurityGroupName: network.?networkSecurityGroupName ?? ''
    logAnalyticsWorkspaceResourceId: diagnosticWorkspaceResourceId
    tags: commonTags
  }
}

module privateDnsDeployment 'modules/private-dns.bicep' = if (deployPrivateDns) {
  scope: networkResourceGroup
  name: 'avd-private-dns'
  params: {
    workloadVirtualNetworkResourceId: network.deployVirtualNetwork
      ? networking!.outputs.virtualNetworkResourceId
      : join(take(existingPeSubnetParts, 9), '/')
    deployFileStorageZone: createFileDnsZone
    deployAvdZone: createAvdDnsZone
    deployKeyVaultZone: createKvDnsZone
    tags: commonTags
  }
}

var fslogixShareName = storage.?shareName ?? 'profiles'

module storageDeployment 'modules/storage.bicep' = if (storage.deployFslogix) {
  scope: storageResourceGroup
  name: 'avd-storage'
  params: {
    storageAccountName: storage.?accountName ?? ''
    profilesShareName: fslogixShareName
    config: storage
    identityProvider: identityProvider
    rbac: rbac
    location: location
    logAnalyticsWorkspaceResourceId: diagnosticWorkspaceResourceId
    privateEndpointSubnetResourceId: peSubnetResourceId
    fileStoragePrivateDnsZoneResourceId: fileDnsZoneId
    customerManagedKeyVaultResourceId: encryptStorageCmk ? effectiveKeyVaultResourceId : ''
    customerManagedKeyName: encryptStorageCmk ? (deployKeyVault ? storageCmkKeyName : platformFslogixKeyName) : ''
    customerManagedKeyIdentityResourceId: encryptStorageCmk ? storageEncryptionIdentityResourceId : ''
    tags: commonTags
  }
}

var vmBackupPolicyName = backup.?vmPolicyName ?? 'avd-vm-daily'
var fileShareBackupPolicyName = backup.?fileSharePolicyName ?? 'avd-fileshare-daily'

var backupEnabled = backup.enabled
var personalVmBackupRequired = backupEnabled && (backup.?protectSessionHosts ?? true) && managementPlane.hostPoolType == 'Personal'
var backupFslogix = backupEnabled && (backup.?protectFslogix ?? true) && storage.deployFslogix
module backupDeployment 'modules/backup.bicep' = if (backupEnabled) {
  scope: avdResourceGroup
  name: 'avd-backup'
  params: {
    vaultName: backup.?vaultName ?? ''
    location: location
    redundancy: backup.?redundancy ?? 'ZoneRedundant'
    crossRegionRestore: backup.?crossRegionRestore ?? false
    softDeleteRetentionDays: backup.?softDeleteRetentionDays ?? 14
    vmPolicyName: vmBackupPolicyName
    fileSharePolicyName: fileShareBackupPolicyName
    vmBackupTime: backup.?vm.?time ?? '23:00'
    vmBackupTimeZone: backup.?vm.?timeZone ?? 'W. Europe Standard Time'
    vmDailyRetentionDays: backup.?vm.?dailyRetentionDays ?? 30
    vmWeeklyRetentionWeeks: backup.?vm.?weeklyRetentionWeeks ?? 0
    fileShareBackupTime: backup.?fileShare.?time ?? '23:30'
    fileShareBackupTimeZone: backup.?fileShare.?timeZone ?? 'W. Europe Standard Time'
    fileShareDailyRetentionDays: backup.?fileShare.?dailyRetentionDays ?? 30
    fileShareWeeklyRetentionWeeks: backup.?fileShare.?weeklyRetentionWeeks ?? 0
    protectFslogix: backupFslogix
    fslogixStorageAccountName: storage.?accountName ?? ''
    fslogixStorageResourceGroup: resourceGroupStorage
    fslogixShareName: fslogixShareName
    logAnalyticsWorkspaceResourceId: diagnosticWorkspaceResourceId
    tags: commonTags
  }
  dependsOn: [
    storageDeployment
  ]
}

module computeIdentity 'modules/identity.bicep' = if (deployComputeRbac) {
  scope: computeResourceGroup
  name: 'avd-compute-identity'
  params: {
    config: rbac
    identityProvider: identityProvider
  }
}

module scalingPlanDeployment 'modules/scaling-plan.bicep' = if (scalingPlanWillDeploy) {
  scope: resourceGroup(avdMetadataResourceGroupName)
  name: 'avd-scaling-plan'
  params: {
    scalingPlanName: managementPlane.?scalingPlanName ?? ''
    hostPoolResourceId: managementPlaneDeployment.outputs.hostPoolResourceId
    config: managementPlane
    location: avdMetadataLocation
    logAnalyticsWorkspaceResourceId: diagnosticWorkspaceResourceId
    tags: commonTags
  }
}

@description('AVD control resource group ID.')
output resourceGroupAvdResourceId string = avdResourceGroup.id

@description('Effective AVD metadata resource group ID; the Control group when regions match.')
output resourceGroupAvdMetadataResourceId string = deployAvdMetadataGroup
  ? avdMetadataResourceGroup.id
  : avdResourceGroup.id

@description('Core-owned Compute resource group ID; reference this from each independent Compute stack.')
output resourceGroupComputeResourceId string = computeResourceGroup.id

@description('Storage resource group ID, or empty when not needed.')
output resourceGroupStorageResourceId string = deployStorageGroup ? storageResourceGroup.id : ''

@description('Network resource group ID, or empty when all network resources are external.')
output resourceGroupNetworkResourceId string = deployNetworkGroup ? networkResourceGroup.id : ''

@description('Resource ID of the Log Analytics workspace (deployed or centralized/ALZ).')
output logAnalyticsWorkspaceResourceId string = logAnalyticsWorkspaceResourceId

@description('Resource ID of the AVD Insights data collection rule, when deployed.')
output dataCollectionRuleResourceId string = dataCollectionRuleResourceId

@description('Resource ID of the AVD host pool.')
output hostPoolResourceId string = managementPlaneDeployment.outputs.hostPoolResourceId

@description('Resource ID of the AVD workspace.')
output workspaceResourceId string = managementPlaneDeployment.outputs.workspaceResourceId

@description('Key Vault ID: workload-owned or explicitly referenced; empty when no CMK purpose is active.')
output keyVaultResourceId string = effectiveKeyVaultResourceId

@description('Resource ID of the session host subnet (greenfield or brownfield).')
output sessionHostSubnetResourceId string = network.deployVirtualNetwork
  ? networking!.outputs.sessionHostSubnetResourceId
  : (network.?existingSessionHostSubnetResourceId ?? '')

@description('Resource ID of the FSLogix storage account, when deployed.')
output fslogixStorageAccountResourceId string = storage.deployFslogix
  ? storageDeployment!.outputs.storageAccountResourceId
  : ''

@description('UNC path of the FSLogix profiles share, when deployed.')
output fslogixProfilesShareUncPath string = storage.deployFslogix ? storageDeployment!.outputs.profilesShareUncPath : ''

@description('Roles assigned to the AVD users principal.')
output assignedUserRoles array = union(
  managementPlaneDeployment.outputs.assignedUserRoles,
  deployComputeRbac ? computeIdentity!.outputs.assignedUserRoles : [],
  storage.deployFslogix ? storageDeployment!.outputs.assignedUserRoles : []
)

@description('Resource ID of the disk encryption set, when deployed.')
output diskEncryptionSetResourceId string = diskEncryptionSetResourceId

@description('Resource ID of the disk encryption (Disk Encryption Set) identity, when deployed.')
output diskEncryptionIdentityResourceId string = diskEncryptionIdentityResourceId

@description('Resource ID of the FSLogix storage encryption identity, when deployed.')
output storageEncryptionIdentityResourceId string = storageEncryptionIdentityResourceId

@description('Whether the FSLogix storage account is encrypted with a customer-managed key.')
output fslogixStorageCmkEnabled bool = encryptStorageCmk

@description('Whether AVD control-plane Private Link is enabled with an available endpoint subnet. Excludes the independent Key Vault endpoint.')
output privateLinkEnabled bool = privateLink.enabled && hasPeSubnet

@description('Resource ID of the AVD control plane (privatelink.wvd.microsoft.com) private DNS zone, when used.')
output avdPrivateDnsZoneResourceId string = avdDnsZoneId

@description('Resource ID of the Key Vault (privatelink.vaultcore.azure.net) private DNS zone, when used.')
output keyVaultPrivateDnsZoneResourceId string = kvDnsZoneId

@description('Whether Azure Backup (Recovery Services Vault) is enabled.')
output backupEnabled bool = backupEnabled

@description('Resource ID of the Recovery Services Vault, when deployed.')
output recoveryServicesVaultResourceId string = backupEnabled ? backupDeployment!.outputs.vaultResourceId : ''

@description('Vault storage redundancy in effect (ZoneRedundant by default).')
output backupRedundancy string = backupEnabled ? (backup.?redundancy ?? 'ZoneRedundant') : ''

@description('Required Personal VM protection intent for Compute. Does not report VM enrollment; always false for Pooled pools.')
output personalVmBackupRequired bool = personalVmBackupRequired

@description('Whether the FSLogix profiles file share is protected by Azure Backup.')
output backupProtectsFslogix bool = backupFslogix

@description('Name of the Enhanced (V2) VM backup policy, when backup is enabled.')
output backupVmPolicyName string = backupEnabled ? vmBackupPolicyName : ''

@description('Full Enhanced VM backup policy ID when available. Pass to Personal Compute batches requiring protection; not evidence of enrollment.')
output personalVmBackupPolicyResourceId string = backupEnabled ? backupDeployment!.outputs.vmPolicyResourceId : ''

@description('Effective deployment integration mode (alzIntegrated | standalone).')
output deploymentMode string = deploymentMode.mode

@description('True when the deployment integration mode is alzIntegrated.')
output isAlzIntegrated bool = isAlzIntegrated

@description('Dependencies explicitly marked as referenced (consume existing) via dependencyOverrides.')
output referencedDependencies array = referencedDependencies
