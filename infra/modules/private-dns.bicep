metadata description = 'Creates workload-owned private DNS zones and links to the selected workload VNet without owning that VNet. Used only in managed DNS mode.'

import { tagsType } from '../types.bicep'

@description('Required. ID of the workload VNet to link, new or existing. The VNet remains owned by its original deployment.')
param workloadVirtualNetworkResourceId string

@description('Optional. Create the privatelink.file storage zone.')
param deployFileStorageZone bool = false

@description('Optional. Create the privatelink.wvd.microsoft.com AVD control-plane zone.')
param deployAvdZone bool = false

@description('Optional. Create the privatelink.vaultcore.azure.net Key Vault zone.')
param deployKeyVaultZone bool = false

@description('Optional. Tags applied to created zones.')
param tags tagsType = {}

// Azure Private Link requires these fixed DNS namespaces.
var fileStorageDnsZoneName = 'privatelink.file.${environment().suffixes.storage}'
var avdDnsZoneName = 'privatelink.wvd.microsoft.com'
var keyVaultDnsZoneName = 'privatelink.vaultcore.azure.net'

module fileStorageDnsZone 'br/public:avm/res/network/private-dns-zone:0.8.1' = if (deployFileStorageZone) {
  name: 'avd-pdns-file'
  params: {
    name: fileStorageDnsZoneName
    location: 'global'
    virtualNetworkLinks: [
      {
        virtualNetworkResourceId: workloadVirtualNetworkResourceId
        registrationEnabled: false
      }
    ]
    tags: tags
  }
}

module avdDnsZone 'br/public:avm/res/network/private-dns-zone:0.8.1' = if (deployAvdZone) {
  name: 'avd-pdns-wvd'
  params: {
    name: avdDnsZoneName
    location: 'global'
    virtualNetworkLinks: [
      {
        virtualNetworkResourceId: workloadVirtualNetworkResourceId
        registrationEnabled: false
      }
    ]
    tags: tags
  }
}

module keyVaultDnsZone 'br/public:avm/res/network/private-dns-zone:0.8.1' = if (deployKeyVaultZone) {
  name: 'avd-pdns-kv'
  params: {
    name: keyVaultDnsZoneName
    location: 'global'
    virtualNetworkLinks: [
      {
        virtualNetworkResourceId: workloadVirtualNetworkResourceId
        registrationEnabled: false
      }
    ]
    tags: tags
  }
}

@description('Resource ID of the privatelink.file storage private DNS zone, or empty when not provisioned.')
output fileStoragePrivateDnsZoneResourceId string = deployFileStorageZone ? fileStorageDnsZone!.outputs.resourceId : ''

@description('Resource ID of the privatelink.wvd.microsoft.com private DNS zone, or empty when not provisioned.')
output avdPrivateDnsZoneResourceId string = deployAvdZone ? avdDnsZone!.outputs.resourceId : ''

@description('Resource ID of the privatelink.vaultcore.azure.net private DNS zone, or empty when not provisioned.')
output keyVaultPrivateDnsZoneResourceId string = deployKeyVaultZone ? keyVaultDnsZone!.outputs.resourceId : ''
