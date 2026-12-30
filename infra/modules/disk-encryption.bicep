metadata name = 'AVD Modern - Zero Trust Disk Encryption'
metadata description = 'Deploys a Disk Encryption Set using a supplied Key Vault key and pre-authorized disk encryption identity. Key and identity ownership are selected by the caller.'

import { diskEncryptionType } from '../types.bicep'

@description('Required. Name of the disk encryption set.')
param diskEncryptionSetName string

@description('Required. Resource ID of the dedicated disk encryption identity, already granted key-scoped access.')
param userAssignedIdentityResourceId string

@description('Required. Resource ID of the Key Vault holding the customer-managed key.')
param keyVaultResourceId string

@description('Required. Name of the customer-managed key in the Key Vault.')
param keyName string

@description('Optional. Encryption type. Defaults to double encryption (platform + customer key).')
param encryptionType diskEncryptionType = 'EncryptionAtRestWithPlatformAndCustomerKeys'

@description('Optional. Enable automatic rotation to the latest key version.')
param autoRotationEnabled bool = true

@description('Optional. Location. Defaults to the resource group location.')
param location string = resourceGroup().location

@description('Optional. Tags applied to the resources.')
param tags object = {}

module diskEncryptionSet 'br/public:avm/res/compute/disk-encryption-set:0.6.2' = {
  name: take('avd-des-${uniqueString(diskEncryptionSetName, location)}', 64)
  params: {
    name: diskEncryptionSetName
    location: location
    encryptionType: encryptionType
    managedIdentities: {
      userAssignedResourceIds: [
        userAssignedIdentityResourceId
      ]
    }
    customerManagedKey: {
      keyVaultResourceId: keyVaultResourceId
      keyName: keyName
      autoRotationEnabled: autoRotationEnabled
    }
    // The supplied identity already has key-scoped access; do not mutate external key RBAC.
    enableKeyPermissions: false
    tags: tags
  }
}

@description('Resource ID of the disk encryption set.')
output diskEncryptionSetResourceId string = diskEncryptionSet.outputs.resourceId

@description('Name of the disk encryption set.')
output diskEncryptionSetName string = diskEncryptionSet.outputs.name
