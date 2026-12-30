using none
extends 'base.bicepparam'

param location = 'westeurope'
param avdMetadataLocation = 'northeurope'

param deploymentMode = {
  mode: 'alzIntegrated'
}

param privateDns = {
  mode: 'policy'
}

param managementPlane = {
  ...base.managementPlane
  maxSessionLimit: 8
  // Autoscale is independent of DNS registration; the platform preassigns its subscription grant.
  // Weekday-only example without a dedicated Sunday Maintenance schedule. Autoscale carries the Friday off-peak
  // configuration over unscheduled days until Monday ramp-up, so Sunday is not a zero-minimum day by design,
  // but it has no 100% target and hosts may be off. Omitting agentUpdate keeps the host pool AVM default
  // (Scheduled, Sunday 12:00 in session host local time). To opt in to Sunday maintenance, uncomment:
  // scalingPlanExclusionTag: 'AVDMaintenance' // Optional; tagged VMs are ignored by Autoscale.
  // agentUpdate: {
  //   type: 'Scheduled'
  //   useSessionHostLocalTime: false
  //   maintenanceWindowTimeZone: 'W. Europe Standard Time' // Equal to scalingPlanTimeZone
  //   maintenanceWindows: [{ dayOfWeek: 'Sunday', hour: 12 }]
  // }
  scalingPlanSchedules: [
    {
      name: 'Weekdays'
      daysOfWeek: ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday']
      rampUpStartTime: { hour: 8, minute: 0 }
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
    // Opt-in Sunday maintenance (adds a 100% Sunday ramp-up target and its compute cost): uncomment this schedule and agentUpdate above.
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

// This example assumes external monitoring, independently of DNS ownership.
param monitoring = {
  deployLogAnalytics: false
  deployDiagnosticSettings: false
  deployDataCollectionRule: false
}

param network = {
  deployVirtualNetwork: false
}

param storage = {
  ...base.storage
  skuName: 'Premium_ZRS'
  shareSoftDeleteRetentionDays: 7
  fileShareQuotaGb: 200
}

param encryption = {
  ...base.encryption
  softDeleteRetentionInDays: 7
}

param backup = {
  ...base.backup
  enabled: false
  protectSessionHosts: true // Personal pools only; Pooled VMs are never protected.
}

param tags = {
  ...base.tags
  scenario: 'alz-integrated'
}
