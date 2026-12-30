using '../main.bicep'
extends 'base.bicepparam'

// Deployment Stack: avd-dev-swe-001-compute
var subscriptionId = '<workload-subscription-id>'
param environment = 'dev'
param location = 'swedencentral'
param resourceGroupComputeResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-avd-compute-dev-swe-001'
param hostPoolResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-avd-metadata-dev-neu-001/providers/Microsoft.DesktopVirtualization/hostPools/vdpool-avd-dev-swe-001'
param sessionHostSubnetResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-avd-network-dev-swe-001/providers/Microsoft.Network/virtualNetworks/vnet-avd-dev-swe-001/subnets/snet-avd-hosts'
param profilesShareUncPath = '\\\\<core-fslogix-account>.file.core.windows.net\\profiles'
param diskEncryptionSetResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-avd-compute-dev-swe-001/providers/Microsoft.Compute/diskEncryptionSets/des-avd-dev-swe-001'
param dataCollectionRuleResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-avd-control-dev-swe-001/providers/Microsoft.Insights/dataCollectionRules/dcr-avd-dev-swe-001'
param sessionHosts = {
  ...base.sessionHosts
  count: 1
  availabilityZones: [1]
  namePrefix: 'avddev001'
  image: {
    publisher: 'microsoftwindowsdesktop'
    offer: 'windows-11'
    sku: 'win11-26h2-avd'
    version: 'latest'
    // resourceId: '<approved-gallery-image-version-resource-id>'
  }
}
