metadata name = 'AVD Modern - FSLogix Storage'
metadata description = 'Deploys the FSLogix Azure Files storage account and profiles share with identity-based authentication driven by the chosen identity provider. Uses the AVM storage-account resource module.'

import { storageConfig, identityConfig, identityServiceProvider, tagsType } from '../types.bicep'

@description('Required. Globally unique storage account name.')
param storageAccountName string

@description('Required. FSLogix storage configuration.')
param config storageConfig

@description('Required. Identity provider, used to configure Azure Files identity-based authentication.')
param identityProvider identityServiceProvider

@description('Optional. Users principal granted Contributor on the profiles share; identity synchronization and NTFS ACLs remain prerequisites.')
param rbac identityConfig = { assignVmUserLogin: false }

@description('Optional. Location. Defaults to the resource group location.')
param location string = resourceGroup().location

@description('Optional. Log Analytics destination for diagnostic settings. Empty omits all diagnostic settings.')
param logAnalyticsWorkspaceResourceId string = ''

@description('Optional. Subnet resource ID for the Azure Files private endpoint. Empty disables the private endpoint.')
param privateEndpointSubnetResourceId string = ''

@description('Optional. Private DNS zone resource ID for privatelink.file. Empty disables DNS integration.')
param fileStoragePrivateDnsZoneResourceId string = ''

@description('Required. Resolved FSLogix share name, shared with backup protection by the entrypoint.')
param profilesShareName string

@description('Optional. Resource ID of the Key Vault holding the customer-managed key. Empty disables CMK encryption (platform-managed keys).')
param customerManagedKeyVaultResourceId string = ''

@description('Optional. Name of the customer-managed key used to encrypt the storage account.')
param customerManagedKeyName string = ''

@description('Optional. Resource ID of the user-assigned identity (already granted key access) used to access the customer-managed key.')
param customerManagedKeyIdentityResourceId string = ''

@description('Optional. Tags applied to the storage account.')
param tags tagsType = {}

var directoryServiceOptions = identityProvider == 'EntraDS' ? 'AADDS' : (identityProvider == 'ADDS' ? 'AD' : 'AADKERB')

var azureFilesIdentityBasedAuthentication = {
  directoryServiceOptions: directoryServiceOptions
  defaultSharePermission: directoryServiceOptions == 'AADKERB' ? 'None' : (config.?defaultSharePermission ?? 'None')
  ...(config.?adProperties != null ? { activeDirectoryProperties: config.adProperties! } : {})
}

var isPremium = startsWith(config.skuName, 'Premium')
var deployPrivateEndpoint = !empty(privateEndpointSubnetResourceId)
var useCmk = !empty(customerManagedKeyVaultResourceId) && !empty(customerManagedKeyName) && !empty(customerManagedKeyIdentityResourceId)

module storageAccount 'br/public:avm/res/storage/storage-account:0.33.4' = {
  name: take('avd-st-${uniqueString(storageAccountName)}', 64)
  params: {
    name: storageAccountName
    location: location
    kind: isPremium ? 'FileStorage' : 'StorageV2'
    skuName: config.skuName
    allowBlobPublicAccess: false
    publicNetworkAccess: config.allowPublicNetworkAccess ? 'Enabled' : 'Disabled'
    largeFileSharesState: 'Enabled'
    azureFilesIdentityBasedAuthentication: azureFilesIdentityBasedAuthentication
    customerManagedKey: useCmk
      ? {
          keyVaultResourceId: customerManagedKeyVaultResourceId
          keyName: customerManagedKeyName
          userAssignedIdentityResourceId: customerManagedKeyIdentityResourceId
          autoRotationEnabled: true
        }
      : null
    fileServices: {
      shareDeleteRetentionPolicy: {
        enabled: true
        days: config.?shareSoftDeleteRetentionDays ?? 7
      }
      shares: [
        {
          name: profilesShareName
          shareQuota: config.fileShareQuotaGb
          roleAssignments: !empty(rbac.?avdUsersGroupObjectId ?? '')
            ? [
                {
                  roleDefinitionIdOrName: '0c867c2a-1d8c-454a-a3db-ab2ea1bdc8bb'
                  principalId: rbac.avdUsersGroupObjectId!
                  principalType: rbac.?principalType ?? 'Group'
                }
              ]
            : []
        }
      ]
      diagnosticSettings: empty(logAnalyticsWorkspaceResourceId)
        ? null
        : [
            {
              name: 'avd-files-diag'
              workspaceResourceId: logAnalyticsWorkspaceResourceId
            }
          ]
    }
    privateEndpoints: deployPrivateEndpoint
      ? [
          {
            name: config.?privateEndpointName
            service: 'file'
            subnetResourceId: privateEndpointSubnetResourceId
            privateDnsZoneGroup: empty(fileStoragePrivateDnsZoneResourceId)
              ? null
              : {
                  privateDnsZoneGroupConfigs: [
                    {
                      privateDnsZoneResourceId: fileStoragePrivateDnsZoneResourceId
                    }
                  ]
                }
          }
        ]
      : null
    tags: tags
  }
}

@description('Resource ID of the FSLogix storage account.')
output storageAccountResourceId string = storageAccount.outputs.resourceId

@description('Name of the FSLogix storage account.')
output storageAccountName string = storageAccount.outputs.name

@description('Name of the FSLogix profiles file share.')
output profilesShareName string = profilesShareName

@description('UNC path of the FSLogix profiles share.')
output profilesShareUncPath string = '\\\\${storageAccount.outputs.name}.file.${environment().suffixes.storage}\\${profilesShareName}'

@description('Roles assigned to the configured users principal, at profiles-share scope only.')
output assignedUserRoles array = !empty(rbac.?avdUsersGroupObjectId ?? '')
  ? ['Storage File Data SMB Share Contributor']
  : []
