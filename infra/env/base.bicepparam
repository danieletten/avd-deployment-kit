using none

// Keep objects used with ...base.<parameter> literal (Bicep 0.49.2).
param identityProvider = 'EntraID'
param platformReferences = {}

param managementPlane = {
  hostPoolType: 'Pooled'
  loadBalancerType: 'BreadthFirst'
  personalDesktopAssignmentType: 'Automatic'
  startVmOnConnect: true
  validationEnvironment: false
  deployScalingPlan: true
  scalingPlanEnabled: false // Enable through Core only after independent Compute acceptance.
  scalingPlanTimeZone: 'W. Europe Standard Time'
}

param storage = {
  shareName: 'profiles'
  deployFslogix: true
  defaultSharePermission: 'None'
  allowPublicNetworkAccess: false
}

param rbac = {
  avdUsersGroupObjectId: ''
  requireUsersGroup: false
  principalType: 'Group'
  assignVmUserLogin: true
  avdServicePrincipalObjectId: readEnvironmentVariable('AVD_SERVICE_PRINCIPAL_OBJECT_ID', '')
}

param encryption = {
  diskKeyName: 'avd-disk-cmk'
  fslogixKeyName: 'avd-storage-cmk'
  enabled: true
  diskEncryptionType: 'EncryptionAtRestWithPlatformAndCustomerKeys'
  encryptFslogixStorage: true
  keySize: 4096
  autoRotationEnabled: true
  keyExpiry: 'P2Y'
  rotateBeforeExpiry: 'P90D'
  notifyBeforeExpiry: 'P30D'
}

param privateLink = {
  enabled: true
  keyVault: true
  hostPoolConnection: true
  workspaceFeed: false
  hostPoolPublicNetworkAccess: 'EnabledForClientsOnly'
  workspacePublicNetworkAccess: 'Enabled'
  keyVaultPublicNetworkAccess: 'Disabled' // Core uses Enabled instead when no workload vault endpoint exists.
}

param backup = {
  vmPolicyName: 'avd-vm-daily'
  fileSharePolicyName: 'avd-fileshare-daily'
  redundancy: 'ZoneRedundant'
  crossRegionRestore: false
  softDeleteRetentionDays: 14
  protectFslogix: true
  vm: {
    time: '23:00'
    timeZone: 'W. Europe Standard Time'
    dailyRetentionDays: 30
    weeklyRetentionWeeks: 0
  }
  fileShare: {
    time: '23:30'
    timeZone: 'W. Europe Standard Time'
    dailyRetentionDays: 30
    weeklyRetentionWeeks: 0
  }
}

param tags = {
  owner: 'platform-team'
  costCenter: 'it'
  managedBy: 'bicep'
  deploymentSource: 'bicep'
}
