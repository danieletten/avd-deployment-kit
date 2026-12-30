using none
extends 'base.bicepparam'

param location = 'swedencentral'
param avdMetadataLocation = 'northeurope'

param privateDns = {
  mode: 'managed'
}

param managementPlane = {
  ...base.managementPlane
  maxSessionLimit: 8
  // scalingPlanExclusionTag: 'AVDMaintenance' // Opt-in: tagged VMs are ignored by Autoscale; the kit never applies the tag.
  // Sunday maintenance pairs the Maintenance schedule below with these Scheduled Agent Updates. Keep both time zones
  // equal and the two-hour window inside the 100% capacity period. Omitting the Maintenance schedule removes the 100%
  // Sunday target; add Sunday back to Weekend if Sunday should keep its regular weekend behavior, otherwise Sunday
  // carries over the Saturday off-peak configuration. Omitting agentUpdate keeps the host pool AVM default
  // (Scheduled, Sunday 12:00 in session host local time).
  agentUpdate: {
    type: 'Scheduled'
    useSessionHostLocalTime: false
    maintenanceWindowTimeZone: 'W. Europe Standard Time' // Equal to scalingPlanTimeZone
    maintenanceWindows: [{ dayOfWeek: 'Sunday', hour: 12 }]
  }
  // Explicit override; omit to retain the built-in Weekdays and Weekend (Saturday and Sunday) schedules, which have no Maintenance schedule.
  scalingPlanSchedules: [
    {
      name: 'Weekdays'
      daysOfWeek: ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday']
      rampUpStartTime: { hour: 8, minute: 0 }
      rampUpLoadBalancingAlgorithm: 'BreadthFirst'
      rampUpMinimumHostsPct: 10
      rampUpCapacityThresholdPct: 60
      peakStartTime: { hour: 9, minute: 0 }
      peakLoadBalancingAlgorithm: 'BreadthFirst'
      rampDownStartTime: { hour: 18, minute: 0 }
      rampDownLoadBalancingAlgorithm: 'DepthFirst'
      rampDownMinimumHostsPct: 0
      rampDownCapacityThresholdPct: 90
      rampDownForceLogoffUsers: false
      rampDownWaitTimeMinutes: 30
      rampDownNotificationMessage: 'You will be signed out in 30 minutes. Please save your work.'
      rampDownStopHostsWhen: 'ZeroSessions'
      offPeakStartTime: { hour: 19, minute: 0 }
      offPeakLoadBalancingAlgorithm: 'DepthFirst'
    }
    {
      name: 'Weekend'
      daysOfWeek: ['Saturday'] // Sunday belongs to Maintenance; a day may appear in only one schedule.
      rampUpStartTime: { hour: 9, minute: 0 }
      rampUpLoadBalancingAlgorithm: 'DepthFirst'
      rampUpMinimumHostsPct: 0
      rampUpCapacityThresholdPct: 90
      peakStartTime: { hour: 10, minute: 0 }
      peakLoadBalancingAlgorithm: 'DepthFirst'
      rampDownStartTime: { hour: 17, minute: 0 }
      rampDownLoadBalancingAlgorithm: 'DepthFirst'
      rampDownMinimumHostsPct: 0
      rampDownCapacityThresholdPct: 90
      rampDownForceLogoffUsers: false
      rampDownWaitTimeMinutes: 30
      rampDownNotificationMessage: 'You will be signed out in 30 minutes. Please save your work.'
      rampDownStopHostsWhen: 'ZeroSessions'
      offPeakStartTime: { hour: 18, minute: 0 }
      offPeakLoadBalancingAlgorithm: 'DepthFirst'
    }
    {
      // All hosts are started at 11:00 so the 12:00-14:00 agent update window finds them running.
      name: 'Maintenance'
      daysOfWeek: ['Sunday']
      rampUpStartTime: { hour: 11, minute: 0 }
      rampUpLoadBalancingAlgorithm: 'DepthFirst'
      rampUpMinimumHostsPct: 100
      rampUpCapacityThresholdPct: 90
      peakStartTime: { hour: 12, minute: 0 }
      peakLoadBalancingAlgorithm: 'DepthFirst'
      rampDownStartTime: { hour: 15, minute: 0 }
      rampDownLoadBalancingAlgorithm: 'DepthFirst'
      rampDownMinimumHostsPct: 0
      rampDownCapacityThresholdPct: 90
      rampDownForceLogoffUsers: false
      rampDownWaitTimeMinutes: 30
      rampDownNotificationMessage: 'You will be signed out in 30 minutes. Please save your work.'
      rampDownStopHostsWhen: 'ZeroSessions'
      offPeakStartTime: { hour: 16, minute: 0 }
      offPeakLoadBalancingAlgorithm: 'DepthFirst'
    }
  ]
}

param monitoring = {
  deployLogAnalytics: true
  deployDiagnosticSettings: true
  retentionInDays: 30
  dailyQuotaGb: '-1'
  deployDataCollectionRule: true
}

param network = {
  deployVirtualNetwork: true
}

param storage = {
  ...base.storage
  skuName: 'Premium_LRS'
  shareSoftDeleteRetentionDays: 7
  fileShareQuotaGb: 100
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
