using '../main.bicep'

// Replace placeholder IDs with existing platform resources; destination groups remain workload-owned.

var workload = 'avd'
var env = 'prod'
var region = 'swe'
var metadataRegion = 'neu'
var instance = '001'
// Set a stable customer/subscription seed; changing it changes names and resource IDs.
var namingSeed = '<subscription-id-or-stable-customer-id>'
var globalNameToken = take(uniqueString(namingSeed, workload, env, region, instance), 8)

param resourceGroupAvd = 'rg-${workload}-control-${env}-${region}-${instance}'
param resourceGroupAvdMetadata = 'rg-${workload}-metadata-${env}-${metadataRegion}-${instance}'
param resourceGroupCompute = 'rg-${workload}-compute-${env}-${region}-${instance}'
param resourceGroupStorage = 'rg-${workload}-storage-${env}-${region}-${instance}'
param resourceGroupNetwork = 'rg-${workload}-network-${env}-${region}-${instance}'

param location = 'swedencentral'
param avdMetadataLocation = 'northeurope'

param identityProvider = 'EntraID'

param deploymentMode = {
  mode: 'standalone'
  // standaloneAutoscaleRbacOwnership: 'stackManaged' // Default when omitted.
}

param privateDns = {
  mode: 'existing'
  zoneResourceIds: {
    file: '/subscriptions/<subscription-id>/resourceGroups/<dns-resource-group>/providers/Microsoft.Network/privateDnsZones/privatelink.file.core.windows.net'
    vault: '/subscriptions/<subscription-id>/resourceGroups/<dns-resource-group>/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net'
    wvd: '/subscriptions/<subscription-id>/resourceGroups/<dns-resource-group>/providers/Microsoft.Network/privateDnsZones/privatelink.wvd.microsoft.com'
  }
}

param managementPlane = {
  workspaceName: 'vdws-${workload}-${env}-${region}-${instance}'
  hostPoolName: 'vdpool-${workload}-${env}-${region}-${instance}'
  desktopApplicationGroupName: 'vdag-${workload}-${env}-${region}-${instance}'
  scalingPlanName: 'vdscaling-${workload}-${env}-${region}-${instance}' // Required for enabled Pooled autoscale.
  workspaceFriendlyName: 'AVD Workspace (Prod)'
  hostPoolType: 'Pooled'
  loadBalancerType: 'BreadthFirst'
  maxSessionLimit: 8
  personalDesktopAssignmentType: 'Automatic'
  startVmOnConnect: true
  validationEnvironment: false
  customRdpProperty: identityProvider == 'EntraID' ? 'enablerdsaadauth:i:1' : ''
  // Standalone manages Desktop Virtualization Power On Off Contributor at subscription scope.
  deployScalingPlan: true
  scalingPlanEnabled: false // Enable through Core only after independent Compute acceptance.
  scalingPlanTimeZone: 'W. Europe Standard Time'
  // scalingPlanExclusionTag: 'AVDMaintenance' // Optional; tagged VMs are ignored by Autoscale. The kit never applies the tag.
  // Weekday-only example without a dedicated Sunday Maintenance schedule. Autoscale carries the Friday off-peak
  // configuration over unscheduled days until Monday ramp-up, so Sunday is not a zero-minimum day by design,
  // but it has no 100% target and hosts may be off. Omitting agentUpdate keeps the host pool AVM default
  // (Scheduled, Sunday 12:00 in session host local time). To opt in to Sunday maintenance, uncomment agentUpdate
  // and the Maintenance schedule below; keep both time zones equal.
  // agentUpdate: {
  //   type: 'Scheduled'
  //   useSessionHostLocalTime: false
  //   maintenanceWindowTimeZone: 'W. Europe Standard Time'
  //   maintenanceWindows: [{ dayOfWeek: 'Sunday', hour: 12 }]
  // }
  // Explicit override; omit to retain the built-in weekday/weekend schedules.
  scalingPlanSchedules: [
    {
      name: 'Weekdays'
      daysOfWeek: ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday']
      rampUpStartTime: { hour: 7, minute: 30 }
      rampUpLoadBalancingAlgorithm: 'BreadthFirst'
      rampUpMinimumHostsPct: 20
      rampUpCapacityThresholdPct: 60
      peakStartTime: { hour: 9, minute: 0 }
      peakLoadBalancingAlgorithm: 'BreadthFirst'
      rampDownStartTime: { hour: 18, minute: 0 }
      rampDownLoadBalancingAlgorithm: 'DepthFirst'
      rampDownMinimumHostsPct: 10
      rampDownCapacityThresholdPct: 90
      rampDownForceLogoffUsers: false
      rampDownWaitTimeMinutes: 30
      rampDownNotificationMessage: 'You will be signed out in 30 minutes. Please save your work.'
      rampDownStopHostsWhen: 'ZeroSessions'
      offPeakStartTime: { hour: 19, minute: 0 }
      offPeakLoadBalancingAlgorithm: 'DepthFirst'
    }
    // {
    //   name: 'Maintenance'
    //   daysOfWeek: ['Sunday']
    //   rampUpStartTime: { hour: 11, minute: 0 }
    //   rampUpLoadBalancingAlgorithm: 'DepthFirst'
    //   rampUpMinimumHostsPct: 100
    //   rampUpCapacityThresholdPct: 90
    //   peakStartTime: { hour: 12, minute: 0 }
    //   peakLoadBalancingAlgorithm: 'DepthFirst'
    //   rampDownStartTime: { hour: 15, minute: 0 }
    //   rampDownLoadBalancingAlgorithm: 'DepthFirst'
    //   rampDownMinimumHostsPct: 10
    //   rampDownCapacityThresholdPct: 90
    //   rampDownForceLogoffUsers: false
    //   rampDownWaitTimeMinutes: 30
    //   rampDownNotificationMessage: 'You will be signed out in 30 minutes. Please save your work.'
    //   rampDownStopHostsWhen: 'ZeroSessions'
    //   offPeakStartTime: { hour: 16, minute: 0 }
    //   offPeakLoadBalancingAlgorithm: 'DepthFirst'
    // }
  ]
}

param monitoring = {
  dataCollectionRuleName: 'dcr-${workload}-${env}-${region}-${instance}'
  deployLogAnalytics: false
  existingLogAnalyticsWorkspaceResourceId: '<existing-log-analytics-workspace-resource-id>'
  deployDiagnosticSettings: true
  retentionInDays: 30
  dailyQuotaGb: '-1' // Retention and quota apply only to a newly deployed workspace.
  deployDataCollectionRule: true
}

param network = {
  deployVirtualNetwork: false
  existingSessionHostSubnetResourceId: '<existing-session-host-subnet-resource-id>'
}

param storage = {
  accountName: 'st${workload}${env}${region}${instance}${globalNameToken}f'
  shareName: 'profiles'
  privateEndpointName: 'pep-st${workload}${env}${region}${instance}${globalNameToken}f-file-0'
  encryptionIdentityName: 'id-${workload}-fslogix-${env}-${region}-${instance}'
  deployFslogix: true
  skuName: 'Premium_ZRS'
  defaultSharePermission: 'None'
  shareSoftDeleteRetentionDays: 7
  fileShareQuotaGb: 200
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
  keyVaultName: 'kv-${workload}-${env}-${region}-${globalNameToken}'
  privateEndpointName: 'pep-kv-${workload}-${env}-${region}-${globalNameToken}-vault-0'
  diskKeyName: 'avd-disk-cmk'
  fslogixKeyName: 'avd-storage-cmk'
  diskEncryptionSetName: 'des-${workload}-${env}-${region}-${instance}'
  diskEncryptionIdentityName: 'id-${workload}-disk-${env}-${region}-${instance}'
  enabled: true
  diskEncryptionType: 'EncryptionAtRestWithPlatformAndCustomerKeys'
  encryptFslogixStorage: true
  keySize: 4096
  softDeleteRetentionInDays: 7
  autoRotationEnabled: true
  keyExpiry: 'P2Y'
  rotateBeforeExpiry: 'P90D'
  notifyBeforeExpiry: 'P30D'
}

param privateLink = {
  enabled: true
  privateEndpointSubnetResourceId: '<existing-private-endpoint-subnet-resource-id>'
  keyVault: true
  hostPoolConnection: true
  hostPoolConnectionPrivateEndpointName: 'pep-vdpool-${workload}-${env}-${region}-${instance}-connection-0'
  workspaceFeed: false
  workspaceFeedPrivateEndpointName: 'pep-vdws-${workload}-${env}-${region}-${instance}-feed-0'
  hostPoolPublicNetworkAccess: 'EnabledForClientsOnly'
  workspacePublicNetworkAccess: 'Enabled'
  keyVaultPublicNetworkAccess: 'Disabled' // Core uses Enabled instead when no workload vault endpoint exists.
}

param backup = {
  vaultName: 'rsv-${workload}-${env}-${region}-${instance}'
  vmPolicyName: 'avd-vm-daily'
  fileSharePolicyName: 'avd-fileshare-daily'
  enabled: false
  redundancy: 'ZoneRedundant'
  crossRegionRestore: false
  softDeleteRetentionDays: 14
  protectSessionHosts: true // Personal pools only; Pooled VMs are never protected.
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
  environment: env
  owner: 'platform-team'
  costCenter: 'it'
  managedBy: 'bicep'
  deploymentSource: 'bicep'
  scenario: 'brownfield'
}
