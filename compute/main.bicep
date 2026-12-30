metadata name = 'AVD Modern - Independent Compute'
metadata description = 'One subscription-scoped Deployment Stack per session-host batch. References shared Core resources without adopting or modifying them. Standard host pool management only.'

targetScope = 'subscription'

import { environmentType, identityServiceProvider, tagsType } from '../infra/types.bicep'
import { sessionHostConfig } from './types.bicep'
import { mergeTags } from '../infra/modules/tags.bicep'

@description('Required. Environment; must match unambiguous reserved Core tags on both existing pool and Compute group, case-insensitively.')
param environment environmentType

@minLength(1)
@description('Required. Workload region, matching the existing Compute group, subnet, DES, DCR and backup vault.')
param location string

@minLength(1)
@description('Required. Full ID of the existing Core-owned Compute resource group in this subscription. Never declared, adopted or retagged here.')
param resourceGroupComputeResourceId string

@minLength(1)
@maxLength(256)
@description('Required. Full existing Standard host pool ID in this subscription. Also stored without truncation in the reserved VM inventory tag (Azure values allow 256 characters).')
param hostPoolResourceId string

@minLength(1)
@description('Required. Full existing session-host subnet ID. May be in another subscription with delegated network access; must be in the workload region.')
param sessionHostSubnetResourceId string

@description('Required. VM population, image and security configuration for this batch.')
param sessionHosts sessionHostConfig

@description('Required. Join provider; must match unambiguous reserved Core tags on both existing pool and Compute group.')
param identityProvider identityServiceProvider

@description('Required explicit choice. Managed FSLogix share UNC from Core; empty only when FSLogix bootstrap is deliberately not applicable.')
param profilesShareUncPath string

@description('Required explicit choice. Existing DES ID in this subscription/region for CMK. Empty deliberately selects platform-managed disks; never omit a Core-required DES.')
param diskEncryptionSetResourceId string

@description('Required explicit choice. Existing DCR ID in this subscription/region for AMA. Empty deliberately selects external/no VM monitoring; never omit a Core-required DCR.')
param dataCollectionRuleResourceId string

@description('Required. Copy Core personalVmBackupRequired intent. True requires a Personal pool and a VM backup policy ID. False is an explicit protection decision, not a missing-input fallback.')
param personalVmBackupRequired bool

@description('Optional. Full Enhanced/V2 Personal VM backup policy ID in this subscription/region. Required when personalVmBackupRequired; forbidden for Pooled pools.')
param personalVmBackupPolicyResourceId string = ''

@secure()
@description('Required. Short-lived operator-issued token for this exact host pool. In-memory secure handoff only; never persist in a parameter file.')
param hostPoolRegistrationToken string = ''

@secure()
@description('Required. Local administrator password supplied securely in memory.')
param localAdminPassword string = ''

@secure()
@description('Optional. Domain join password; required for ADDS, EntraIDKerberos and EntraDS. Supply securely in memory.')
param domainJoinPassword string = ''

@description('Optional. Additional tags. avdHostPoolResourceId is reserved and cannot be supplied or overridden, in any casing.')
param tags tagsType = {}

var subscriptionPrefix = '/subscriptions/${toLower(subscription().subscriptionId)}/resourcegroups/'
var computeGroupParts = split(resourceGroupComputeResourceId, '/')
var hostPoolParts = split(hostPoolResourceId, '/')
var subnetParts = split(sessionHostSubnetResourceId, '/')
var desParts = split(diskEncryptionSetResourceId, '/')
var dcrParts = split(dataCollectionRuleResourceId, '/')
var policyParts = split(personalVmBackupPolicyResourceId, '/')
var hasDes = !empty(diskEncryptionSetResourceId)
var hasDcr = !empty(dataCollectionRuleResourceId)
var hasBackup = !empty(personalVmBackupPolicyResourceId)
var isDomainJoin = identityProvider != 'EntraID'
var imageId = sessionHosts.image.?resourceId ?? ''
var imageParts = split(imageId, '/')
var lastHostIndex = (sessionHosts.?vmStartIndex ?? 0) + sessionHosts.count - 1
var commonTags = union(mergeTags('avd', environment, identityProvider, tags), {
  avdHostPoolResourceId: hostPoolResourceId
})

resource computeGroup 'Microsoft.Resources/resourceGroups@2025-04-01' existing = {
  name: last(computeGroupParts)
}

#disable-next-line use-recent-api-versions // Match the pinned host-pool AVM's published managementType read contract.
resource hostPool 'Microsoft.DesktopVirtualization/hostPools@2025-03-01-preview' existing = {
  scope: resourceGroup(hostPoolParts[2], hostPoolParts[4])
  name: last(hostPoolParts)
}

resource virtualNetwork 'Microsoft.Network/virtualNetworks@2025-01-01' existing = {
  scope: resourceGroup(subnetParts[2], subnetParts[4])
  name: subnetParts[8]
}

resource subnet 'Microsoft.Network/virtualNetworks/subnets@2025-01-01' existing = {
  parent: virtualNetwork
  name: last(subnetParts)
}

resource des 'Microsoft.Compute/diskEncryptionSets@2025-01-02' existing = if (hasDes) {
  scope: resourceGroup(desParts[2], desParts[4])
  name: last(desParts)
}

resource dcr 'Microsoft.Insights/dataCollectionRules@2024-03-11' existing = if (hasDcr) {
  scope: resourceGroup(dcrParts[2], dcrParts[4])
  name: last(dcrParts)
}

resource backupVault 'Microsoft.RecoveryServices/vaults@2025-02-01' existing = if (hasBackup) {
  scope: resourceGroup(policyParts[2], policyParts[4])
  name: policyParts[8]
}

resource backupPolicy 'Microsoft.RecoveryServices/vaults/backupPolicies@2025-02-01' existing = if (hasBackup) {
  parent: backupVault
  name: last(policyParts)
}

var computeIdentityTags = filter(items(computeGroup.tags ?? {}), tag => toLower(tag.key) == 'identityprovider')
var computeEnvironmentTags = filter(items(computeGroup.tags ?? {}), tag => toLower(tag.key) == 'environment')
var poolIdentityTags = filter(items(hostPool.tags ?? {}), tag => toLower(tag.key) == 'identityprovider')
var poolEnvironmentTags = filter(items(hostPool.tags ?? {}), tag => toLower(tag.key) == 'environment')
var coreBindingGuard = length(computeIdentityTags) != 1 || length(computeEnvironmentTags) != 1 || length(poolIdentityTags) != 1 || length(poolEnvironmentTags) != 1
  ? 'Core_pool_and_Compute_group_require_unambiguous_identityProvider_and_environment_tags'
  : toLower(computeIdentityTags[0].value) != toLower(identityProvider) || toLower(poolIdentityTags[0].value) != toLower(identityProvider) || toLower(computeEnvironmentTags[0].value) != toLower(environment) || toLower(poolEnvironmentTags[0].value) != toLower(environment)
      ? 'identityProvider_and_environment_must_match_both_reserved_Core_resource_tags'
      : 'resolved'

// Missing keys fail closed, matching Core guards; no shared resource is declared to anchor validation.
var referenceGuard = !startsWith(toLower(resourceGroupComputeResourceId), subscriptionPrefix) || length(computeGroupParts) != 5 || empty(last(computeGroupParts))
  ? 'resourceGroupComputeResourceId_requires_full_group_ID_in_this_subscription'
  : !startsWith(toLower(hostPoolResourceId), subscriptionPrefix) || length(hostPoolParts) != 9 || !contains(
        toLower(hostPoolResourceId),
        '/providers/microsoft.desktopvirtualization/hostpools/'
      ) || empty(hostPoolParts[?4] ?? '') || empty(last(hostPoolParts))
      ? 'hostPoolResourceId_requires_full_host_pool_ID_in_this_subscription'
      : !startsWith(toLower(sessionHostSubnetResourceId), '/subscriptions/') || length(subnetParts) != 11 || !contains(
            toLower(sessionHostSubnetResourceId),
            '/providers/microsoft.network/virtualnetworks/'
          ) || empty(subnetParts[?2] ?? '') || toLower(subnetParts[?3] ?? '') != 'resourcegroups' || empty(subnetParts[?4] ?? '') || empty(subnetParts[?8] ?? '') || toLower(subnetParts[?9] ?? '') != 'subnets' || empty(last(subnetParts))
          ? 'sessionHostSubnetResourceId_requires_full_subnet_ID'
          : hasDes && (!startsWith(toLower(diskEncryptionSetResourceId), subscriptionPrefix) || length(desParts) != 9 || !contains(
                toLower(diskEncryptionSetResourceId),
                '/providers/microsoft.compute/diskencryptionsets/'
              ) || empty(desParts[?4] ?? '') || empty(last(desParts)))
              ? 'diskEncryptionSetResourceId_requires_full_DES_ID_in_this_subscription'
              : hasDcr && (!startsWith(toLower(dataCollectionRuleResourceId), subscriptionPrefix) || length(dcrParts) != 9 || !contains(
                    toLower(dataCollectionRuleResourceId),
                    '/providers/microsoft.insights/datacollectionrules/'
                  ) || empty(dcrParts[?4] ?? '') || empty(last(dcrParts)))
                  ? 'dataCollectionRuleResourceId_requires_full_DCR_ID_in_this_subscription'
                  : hasBackup && (!startsWith(toLower(personalVmBackupPolicyResourceId), subscriptionPrefix) || length(policyParts) != 11 || !contains(
                        toLower(personalVmBackupPolicyResourceId),
                        '/providers/microsoft.recoveryservices/vaults/'
                      ) || empty(policyParts[?4] ?? '') || empty(policyParts[?8] ?? '') || toLower(policyParts[?9] ?? '') != 'backuppolicies' || empty(last(policyParts)))
                      ? 'personalVmBackupPolicyResourceId_requires_full_policy_ID_in_this_subscription'
                      : 'resolved'

var configurationGuard = referenceGuard != 'resolved'
  ? referenceGuard
  : coreBindingGuard != 'resolved'
      ? coreBindingGuard
      : empty(hostPoolRegistrationToken) || empty(localAdminPassword)
          ? 'secure_hostPoolRegistrationToken_and_localAdminPassword_are_required_at_deployment'
          : hostPool.properties.managementType != 'Standard'
              ? 'only_Standard_host_pool_management_is_supported'
              : toLower(computeGroup.location) != toLower(location) || toLower(virtualNetwork.location) != toLower(location)
                  ? 'Compute_group_and_subnet_must_match_workload_location'
                  : hasDes && toLower(des!.location) != toLower(location)
                      ? 'DES_must_match_workload_location'
                      : hasDcr && toLower(dcr!.location) != toLower(location)
                          ? 'DCR_must_match_workload_location'
                          : hasBackup && (hostPool.properties.hostPoolType != 'Personal' || toLower(backupVault!.location) != toLower(location) || backupPolicy!.properties.backupManagementType != 'AzureIaasVM' || backupPolicy!.properties.?policyType != 'V2')
                              ? 'VM_backup_requires_Personal_pool_and_same_region_Enhanced_V2_policy'
                              : personalVmBackupRequired && (hostPool.properties.hostPoolType != 'Personal' || !hasBackup)
                                  ? 'required_Personal_VM_protection_needs_backup_policy_ID_and_Personal_pool'
                                  : isDomainJoin && (empty(sessionHosts.?domain.?domainName ?? '') || empty(sessionHosts.?domain.?domainJoinUsername ?? '') || empty(domainJoinPassword))
                                      ? 'domain_join_requires_domain_settings_and_secure_password'
                                      : !empty(profilesShareUncPath) && (length(split(profilesShareUncPath, '\\')) != 4 || !startsWith(
                                            profilesShareUncPath,
                                            '\\\\'
                                          ) || empty(split(profilesShareUncPath, '\\')[?2] ?? '') || empty(last(split(
                                            profilesShareUncPath,
                                            '\\'
                                          ))))
                                          ? 'profilesShareUncPath_requires_managed_share_UNC'
                                          : length('${sessionHosts.namePrefix}-${padLeft(string(lastHostIndex), 2, '0')}') > 15
                                              ? 'sessionHosts_computerName_exceeds_15_characters'
                                              : empty(imageId) && (empty(sessionHosts.image.?publisher ?? '') || empty(sessionHosts.image.?offer ?? '') || empty(sessionHosts.image.?sku ?? ''))
                                                  ? 'sessionHosts_requires_Marketplace_reference_or_approved_gallery_version_ID'
                                                  : !empty(imageId) && (!startsWith(toLower(imageId), '/subscriptions/') || length(imageParts) != 13 || !contains(
                                                        toLower(imageId),
                                                        '/providers/microsoft.compute/galleries/'
                                                      ) || empty(imageParts[?2] ?? '') || toLower(imageParts[?3] ?? '') != 'resourcegroups' || empty(imageParts[?4] ?? '') || empty(imageParts[?8] ?? '') || toLower(imageParts[?9] ?? '') != 'images' || empty(imageParts[?10] ?? '') || toLower(imageParts[?11] ?? '') != 'versions' || empty(last(imageParts)) || toLower(last(imageParts)) == 'latest' || startsWith(
                                                        toLower(imageId),
                                                        '/subscriptions/00000000-0000-0000-0000-000000000000/'
                                                      ))
                                                      ? 'sessionHosts_image_requires_explicit_approved_gallery_version_ID'
                                                      : !empty(filter(
                                                            items(tags),
                                                            tag => toLower(tag.key) == 'avdhostpoolresourceid'
                                                          )) || length(items(commonTags)) > 50 || !empty(filter(
                                                            items(commonTags),
                                                            tag => length(tag.key) > 512 || length(tag.value) > 256
                                                          ))
                                                          ? 'tags_must_respect_Azure_limits_and_reserved_avdHostPoolResourceId_binding'
                                                          : 'resolved'

module sessionHostsDeployment 'modules/session-hosts.bicep' = {
  scope: computeGroup
  name: 'avd-compute-${uniqueString(toLower(hostPoolResourceId), toLower(sessionHosts.namePrefix), string(sessionHosts.?vmStartIndex ?? 0))}'
  params: {
    config: { resolved: sessionHosts }[configurationGuard]
    identityProvider: identityProvider
    profilesShareUncPath: profilesShareUncPath
    subnetResourceId: subnet.id
    hostPoolName: hostPool.name
    hostPoolRegistrationToken: hostPoolRegistrationToken
    localAdminPassword: localAdminPassword
    domainJoinPassword: domainJoinPassword
    diskEncryptionSetResourceId: hasDes ? des!.id : ''
    dataCollectionRuleResourceId: hasDcr ? dcr!.id : ''
    backupVaultName: hasBackup ? backupVault!.name : ''
    backupVaultResourceGroup: hasBackup ? policyParts[4] : computeGroup.name
    backupPolicyName: hasBackup ? backupPolicy!.name : ''
    location: location
    tags: commonTags
  }
}

@description('Explicit host pool binding for inventory reconciliation.')
output hostPoolResourceId string = hostPool.id

@description('Names requested and deployed by this Compute stack; use stack inventory too after partial failure.')
output sessionHostNames array = sessionHostsDeployment.outputs.sessionHostNames

@description('Resource IDs of this batch VM population.')
output sessionHostResourceIds array = sessionHostsDeployment.outputs.sessionHostResourceIds
