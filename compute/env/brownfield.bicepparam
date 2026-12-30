using '../main.bicep'
extends 'base.bicepparam'

// Deployment Stack: avd-prod-swe-001-compute
var subscriptionId = '<workload-subscription-id>'
param environment = 'prod'
param location = 'swedencentral'
param resourceGroupComputeResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-avd-compute-prod-swe-001'
param hostPoolResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-avd-metadata-prod-neu-001/providers/Microsoft.DesktopVirtualization/hostPools/vdpool-avd-prod-swe-001'
param sessionHostSubnetResourceId = '/subscriptions/<network-subscription-id>/resourceGroups/<network-resource-group>/providers/Microsoft.Network/virtualNetworks/<workload-vnet-name>/subnets/<session-host-subnet-name>'
param profilesShareUncPath = '\\\\<core-fslogix-account>.file.core.windows.net\\profiles'
param diskEncryptionSetResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-avd-compute-prod-swe-001/providers/Microsoft.Compute/diskEncryptionSets/des-avd-prod-swe-001'
param dataCollectionRuleResourceId = '/subscriptions/${subscriptionId}/resourceGroups/rg-avd-control-prod-swe-001/providers/Microsoft.Insights/dataCollectionRules/dcr-avd-prod-swe-001'
param sessionHosts = {
  ...base.sessionHosts
  namePrefix: 'avdprod001'
  intuneEnrollment: true
  image: {
    publisher: 'microsoftwindowsdesktop'
    offer: 'windows-11'
    sku: 'win11-26h2-avd'
    version: 'latest'
    // resourceId: '<approved-gallery-image-version-resource-id>'
  }
}
param tags = {
  ...base.tags
  scenario: 'brownfield'
}
