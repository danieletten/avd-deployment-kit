using '../main.bicep'
extends 'dev-base.bicepparam'

var workload = 'avd'
var profile = 'pdt'
var env = 'dev'
var region = 'swe'
var nameStem = '${workload}-${profile}-${env}-${region}'
// Set a stable customer/subscription seed; changing it changes names and resource IDs.
var namingSeed = '<subscription-id-or-stable-customer-id>'
var globalNameToken = take(uniqueString(namingSeed, workload, profile, env, region), 8)
var workspaceName = 'vdws-${nameStem}'
var hostPoolName = 'vdpool-${nameStem}'
var storageAccountName = 'st${workload}${profile}${env}${region}${globalNameToken}f'
var keyVaultName = 'kv${workload}${profile}${env}${region}-${globalNameToken}'

param resourceGroupAvd = 'rg-${nameStem}-control'
param resourceGroupAvdMetadata = 'rg-${nameStem}-metadata'
param resourceGroupCompute = 'rg-${nameStem}-compute'
param resourceGroupStorage = 'rg-${nameStem}-storage'
param resourceGroupNetwork = 'rg-${nameStem}-network'

param deploymentMode = {
  // Platform owns the shared subscription autoscale grant; Core still owns its DNS zones.
  mode: 'alzIntegrated'
}

param managementPlane = {
  ...base.managementPlane
  workspaceName: workspaceName
  hostPoolName: hostPoolName
  desktopApplicationGroupName: 'vdag-${nameStem}'
  scalingPlanName: 'vdscaling-${nameStem}'
  workspaceFriendlyName: 'AVD Productivity Workspace (Dev)'
  customRdpProperty: base.identityProvider == 'EntraID' ? 'enablerdsaadauth:i:1' : ''
}

param monitoring = {
  ...base.monitoring
  workspaceName: 'log-${nameStem}'
  dataCollectionRuleName: 'dcr-${nameStem}'
}

param network = {
  ...base.network
  vnetName: 'vnet-${nameStem}'
  networkSecurityGroupName: 'nsg-${nameStem}'
  privateEndpointNetworkSecurityGroupName: 'nsg-${nameStem}-pe'
  addressPrefixes: ['10.12.0.0/23']
  sessionHostSubnet: { name: 'snet-avd-hosts', addressPrefix: '10.12.0.0/24' }
  privateEndpointSubnet: { name: 'snet-avd-pe', addressPrefix: '10.12.1.0/26' }
}

param storage = {
  ...base.storage
  accountName: storageAccountName
  privateEndpointName: 'pep-${storageAccountName}-file-0'
  encryptionIdentityName: 'id-${nameStem}-fslogix'
}

param encryption = {
  ...base.encryption
  keyVaultName: keyVaultName
  privateEndpointName: 'pep-${keyVaultName}-vault-0'
  diskEncryptionSetName: 'des-${nameStem}'
  diskEncryptionIdentityName: 'id-${nameStem}-disk'
}

param privateLink = {
  ...base.privateLink
  hostPoolConnectionPrivateEndpointName: 'pep-${hostPoolName}-connection-0'
  workspaceFeedPrivateEndpointName: 'pep-${workspaceName}-feed-0'
}

param backup = {
  ...base.backup
  vaultName: 'rsv-${nameStem}'
}

param tags = {
  ...base.tags
  environment: env
}
