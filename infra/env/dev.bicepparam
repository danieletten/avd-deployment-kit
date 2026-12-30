using '../main.bicep'
extends 'dev-base.bicepparam'

var workload = 'avd'
var env = 'dev'
var region = 'swe'
var metadataRegion = 'neu'
var instance = '001'
// Set a stable customer/subscription seed; changing it changes names and resource IDs.
var namingSeed = '<subscription-id-or-stable-customer-id>'
var globalNameToken = take(uniqueString(namingSeed, workload, env, region, instance), 8)
var workspaceName = 'vdws-${workload}-${env}-${region}-${instance}'
var hostPoolName = 'vdpool-${workload}-${env}-${region}-${instance}'
var storageAccountName = 'st${workload}${env}${region}${instance}${globalNameToken}f'
var keyVaultName = 'kv-${workload}-${env}-${region}-${globalNameToken}'

param resourceGroupAvd = 'rg-${workload}-control-${env}-${region}-${instance}'
param resourceGroupAvdMetadata = 'rg-${workload}-metadata-${env}-${metadataRegion}-${instance}'
param resourceGroupCompute = 'rg-${workload}-compute-${env}-${region}-${instance}'
param resourceGroupStorage = 'rg-${workload}-storage-${env}-${region}-${instance}'
param resourceGroupNetwork = 'rg-${workload}-network-${env}-${region}-${instance}'

param deploymentMode = {
  // Standalone manages the subscription autoscale role in a dedicated/delegated subscription.
  mode: 'standalone'
  // standaloneAutoscaleRbacOwnership: 'stackManaged' // Default when omitted.
  dependencyOverrides: []
}

param managementPlane = {
  ...base.managementPlane
  // Keep the legacy Marketplace example on its original weekday-only schedule. It has no dedicated Sunday Maintenance
  // schedule; the Friday off-peak configuration carries over Saturday and Sunday until Monday ramp-up, with no 100% target.
  // To opt in, use the Maintenance schedule and agentUpdate from dev-base.bicepparam.
  agentUpdate: null // Host pool AVM default: Scheduled, Sunday 12:00 in session host local time.
  scalingPlanSchedules: filter(base.managementPlane.scalingPlanSchedules, schedule => schedule.name == 'Weekdays')
  workspaceName: workspaceName
  hostPoolName: hostPoolName
  desktopApplicationGroupName: 'vdag-${workload}-${env}-${region}-${instance}'
  scalingPlanName: 'vdscaling-${workload}-${env}-${region}-${instance}'
  workspaceFriendlyName: 'AVD Workspace (Dev)'
  customRdpProperty: base.identityProvider == 'EntraID' ? 'enablerdsaadauth:i:1' : ''
}

param monitoring = {
  ...base.monitoring
  workspaceName: 'log-${workload}-${env}-${region}-${instance}'
  dataCollectionRuleName: 'dcr-${workload}-${env}-${region}-${instance}'
}

param network = {
  ...base.network
  vnetName: 'vnet-${workload}-${env}-${region}-${instance}'
  networkSecurityGroupName: 'nsg-${workload}-${env}-${region}-${instance}'
  privateEndpointNetworkSecurityGroupName: 'nsg-${workload}-${env}-${region}-${instance}-pe'
  addressPrefixes: ['10.10.0.0/23']
  sessionHostSubnet: { name: 'snet-avd-hosts', addressPrefix: '10.10.0.0/24' }
  privateEndpointSubnet: { name: 'snet-avd-pe', addressPrefix: '10.10.1.0/26' }
}

param storage = {
  ...base.storage
  accountName: storageAccountName
  privateEndpointName: 'pep-${storageAccountName}-file-0'
  encryptionIdentityName: 'id-${workload}-fslogix-${env}-${region}-${instance}'
}

param encryption = {
  ...base.encryption
  keyVaultName: keyVaultName
  privateEndpointName: 'pep-${keyVaultName}-vault-0'
  diskEncryptionSetName: 'des-${workload}-${env}-${region}-${instance}'
  diskEncryptionIdentityName: 'id-${workload}-disk-${env}-${region}-${instance}'
}

param privateLink = {
  ...base.privateLink
  hostPoolConnectionPrivateEndpointName: 'pep-${hostPoolName}-connection-0'
  workspaceFeedPrivateEndpointName: 'pep-${workspaceName}-feed-0'
}

param backup = {
  ...base.backup
  vaultName: 'rsv-${workload}-${env}-${region}-${instance}'
}

param tags = {
  ...base.tags
  environment: env
}
