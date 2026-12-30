using none

param identityProvider = 'EntraID'
param personalVmBackupRequired = false
param personalVmBackupPolicyResourceId = ''

// Keep spread objects literal; child variables do not rebind inherited expressions.
param sessionHosts = {
  count: 2
  vmStartIndex: 0
  vmSize: 'Standard_D4as_v5'
  localAdminUsername: 'avdadmin'
  osDiskType: 'Premium_LRS'
  osDiskSizeGb: 128
  // diskControllerType: 'SCSI' // Advanced override only; omit for Azure-native selection.
  availabilityZones: [1, 2, 3]
  encryptionAtHost: false
  securityType: 'TrustedLaunch'
  intuneEnrollment: false
  agent: {
    // Advanced supply-chain override; executes privileged code.
    modulesUrl: 'https://wvdportalstorageblob.blob.core.windows.net/galleryartifacts/Configuration_1.0.03419.1309.zip'
    useAgentDownloadEndpoint: true
  }
  // For ADDS, EntraIDKerberos or EntraDS only (also supply the secure password in memory):
  // domain: {
  //   domainName: 'corp.contoso.com'
  //   domainJoinUsername: 'svc-domainjoin@corp.contoso.com'
  //   organizationalUnitPath: ''
  // }
}

// Credentials are intentionally absent. Supply secure overrides in memory; empty defaults fail deployment.
param tags = {
  owner: 'platform-team'
  costCenter: 'it'
  managedBy: 'bicep'
  deploymentSource: 'bicep'
}
