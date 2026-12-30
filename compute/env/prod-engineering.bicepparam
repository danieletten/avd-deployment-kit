using '../main.bicep'
extends 'base.bicepparam'

// Deployment Stack: avd-eng-prod-swe-compute
var subscriptionId = '<workload-subscription-id>'
var nameStem = 'avd-eng-prod-swe'
param environment = 'prod'
param location = 'swedencentral'
param resourceGroupComputeResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-${nameStem}-compute'
param hostPoolResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-${nameStem}-metadata/providers/Microsoft.DesktopVirtualization/hostPools/vdpool-${nameStem}'
param sessionHostSubnetResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-${nameStem}-network/providers/Microsoft.Network/virtualNetworks/vnet-${nameStem}/subnets/snet-avd-hosts'
param profilesShareUncPath = '\\\\<core-fslogix-account>.file.core.windows.net\\profiles'
param diskEncryptionSetResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-${nameStem}-compute/providers/Microsoft.Compute/diskEncryptionSets/des-${nameStem}'
param dataCollectionRuleResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-${nameStem}-control/providers/Microsoft.Insights/dataCollectionRules/dcr-${nameStem}'
param sessionHosts = {
  ...base.sessionHosts
  namePrefix: 'avd-engpswe'
  image: {
    resourceId: readEnvironmentVariable('AVD_ENGINEERING_PRODUCTION_IMAGE_VERSION_RESOURCE_ID', '')
  }
}
