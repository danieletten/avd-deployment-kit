using '../main.bicep'
extends 'alz-base.bicepparam'

var workload = 'avd'
var profile = 'pdt'
var env = 'prod'
var region = 'weu'
// Deploy with the explicit stack name avd-pdt-prod-weu.
var nameStem = '${workload}-${profile}-${env}-${region}'
// Set a stable customer/subscription seed; changing it changes names and resource IDs.
var namingSeed = '<subscription-id-or-stable-customer-id>'
var globalNameToken = take(uniqueString(namingSeed, workload, profile, env, region), 8)
var workspaceName = 'vdws-${nameStem}'
var hostPoolName = 'vdpool-${nameStem}'
var storageAccountName = 'st${workload}${profile}${env}${region}${globalNameToken}f'
var keyVaultName = 'kv${workload}${profile}${env}${region}-${globalNameToken}'
var spokeVnetResourceId = '/subscriptions/<network-subscription-id>/resourceGroups/<network-resource-group>/providers/Microsoft.Network/virtualNetworks/<productivity-spoke-vnet-name>'

param resourceGroupAvd = 'rg-${nameStem}-control'
param resourceGroupAvdMetadata = 'rg-${nameStem}-metadata'
param resourceGroupCompute = 'rg-${nameStem}-compute'
param resourceGroupStorage = 'rg-${nameStem}-storage'
param resourceGroupNetwork = 'rg-${nameStem}-network'

param managementPlane = {
  ...base.managementPlane
  workspaceName: workspaceName
  hostPoolName: hostPoolName
  desktopApplicationGroupName: 'vdag-${nameStem}'
  scalingPlanName: 'vdscaling-${nameStem}'
  workspaceFriendlyName: 'AVD Productivity Workspace (ALZ)'
  customRdpProperty: base.identityProvider == 'EntraID' ? 'enablerdsaadauth:i:1' : ''
}

param network = {
  ...base.network
  existingSessionHostSubnetResourceId: '${spokeVnetResourceId}/subnets/<session-host-subnet-name>'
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
  privateEndpointSubnetResourceId: '${spokeVnetResourceId}/subnets/<private-endpoint-subnet-name>'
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
