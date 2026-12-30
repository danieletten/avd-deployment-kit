using '../main.bicep'
extends 'base.bicepparam'

// Deployment Stack: avd-eng-prod-weu-compute
var subscriptionId = '<workload-subscription-id>'
var nameStem = 'avd-eng-prod-weu'
param environment = 'prod'
param location = 'westeurope'
param resourceGroupComputeResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-${nameStem}-compute'
param hostPoolResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-${nameStem}-metadata/providers/Microsoft.DesktopVirtualization/hostPools/vdpool-${nameStem}'
param sessionHostSubnetResourceId = '/subscriptions/<network-subscription-id>/resourceGroups/<network-resource-group>/providers/Microsoft.Network/virtualNetworks/<engineering-spoke-vnet-name>/subnets/<session-host-subnet-name>'
param profilesShareUncPath = '\\\\<core-fslogix-account>.file.core.windows.net\\profiles'
param diskEncryptionSetResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-${nameStem}-compute/providers/Microsoft.Compute/diskEncryptionSets/des-${nameStem}'
param dataCollectionRuleResourceId = '' // Matches Core external monitoring; explicitly choose a DCR ID if required by the platform.
param sessionHosts = {
  ...base.sessionHosts
  namePrefix: 'avd-engpweu'
  image: {
    publisher: 'microsoftwindowsdesktop'
    offer: 'windows-11'
    sku: 'win11-26h2-avd'
    version: 'latest'
    // resourceId: '<approved-engineering-gallery-image-version-resource-id>'
  }
}

param tags = {
  ...base.tags
  scenario: 'alz-integrated'
}
